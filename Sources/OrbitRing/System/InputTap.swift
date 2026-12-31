import AppKit
import OrbitCore

extension Point {
    init(_ point: CGPoint) { self.init(x: point.x, y: point.y) }
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

extension Bounds {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

extension Modifier {
    var flag: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .control: .maskControl
        case .command: .maskCommand
        case .shift: .maskShift
        }
    }
}

@MainActor final class InputTap {
    var policy = InputPolicy()
    var binding = HotKey() { didSet { doubleTap.reset() } }
    var mode = Mode.hold
    var slotCount = Geometry.maxSlots
    var occupied = Set<Int>()
    var onChange: (RingSession?, Outcome) -> Void = { _, _ in }
    var onFailure: () -> Void = {}
    var onOpen: () -> Void = {}
    private var session: RingSession?
    private var mainDisplay: (frame: Bounds, quartzOrigin: Point)?
    private var keys = KeyOwnership()
    private var doubleTap = ModifierDoubleTap()
    private var buttons = Set<Int64>()
    private var sources: [(CFMachPort, CFRunLoopSource)] = []
    private var watchdog: Task<Void, Never>?
    private var presentation = Presentation()
    private var mouseEnabled = false
    private var recovery = TapRecovery()
    private var failurePending = false
    var installed: Bool { sources.count == 2 }

    private static func route(_ kind: TapRecovery.Kind, _ type: CGEventType, _ event: CGEvent,
                              _ pointer: UnsafeMutableRawPointer?) -> Bool {
        guard let pointer else { return false }
        return Unmanaged<InputTap>.fromOpaque(pointer).takeUnretainedValue().handle(type, event, kind: kind)
    }

    func install() -> Bool {
        if installed {
            if !failurePending, CGEvent.tapIsEnabled(tap: sources[0].0), CFMachPortIsValid(sources[1].0),
               !mouseEnabled || CGEvent.tapIsEnabled(tap: sources[1].0) { return true }
            stop()
            return false
        }
        let keyboard: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mouse: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp]
        let keyboardCallback: CGEventTapCallBack = { _, type, event, pointer in
            let consumed = MainActor.assumeIsolated { InputTap.route(.keyboard, type, event, pointer) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        let mouseCallback: CGEventTapCallBack = { _, type, event, pointer in
            let consumed = MainActor.assumeIsolated { InputTap.route(.mouse, type, event, pointer) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        for (events, callback) in [(keyboard, keyboardCallback), (mouse, mouseCallback)] {
            let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                options: .defaultTap, eventsOfInterest: mask, callback: callback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()),
                let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { stop(); return false }
            sources.append((tap, source))
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            guard CGEvent.tapIsEnabled(tap: tap) else { stop(); return false }
        }
        mouseEnabled = true // Both taps were just enabled and verified.
        setMouse(false)
        return true
    }

    func stop() {
        let previous = sources
        sources.removeAll()
        mouseEnabled = false
        failurePending = false
        recovery = TapRecovery()
        buttons.removeAll()
        cancel()
        keys = KeyOwnership()
        doubleTap.reset()
        for (port, source) in previous {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            if CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: false) }
            CFMachPortInvalidate(port)
        }
    }

    func cancel() { if session != nil { finish(.cancel) } }

    func resetMouseInput() {
        buttons.removeAll()
        doubleTap.reset()
        cancel()
        setMouse(false)
    }

    private func setMouse(_ enabled: Bool) {
        guard installed, enabled != mouseEnabled else { return }
        // Publish intent before WindowServer sends the disable notification.
        mouseEnabled = enabled
        CGEvent.tapEnable(tap: sources[1].0, enable: enabled)
    }

    private func finish(_ outcome: Outcome) {
        guard outcome != .none else { return }
        session = nil
        mainDisplay = nil
        keys.cancel()
        doubleTap.reset()
        watchdog?.cancel()
        presentation.update(visible: false)
        if buttons.isEmpty { setMouse(false) }
        onChange(nil, outcome)
    }

    private func publish() {
        guard let session else { return }
        let token = presentation.update(visible: true)
        DispatchQueue.main.async { [weak self] in
            guard let self, presentation.matches(token, visible: true) else { return }
            onChange(session, .none)
        }
    }

    private func begin(_ placement: Placement) {
        session = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: slotCount)
        publish()
        watchdog = Task { [weak self] in
            guard !Task.isCancelled else { return }
            self?.onOpen()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard let self, let session else { return }
                let down: Bool
                if binding.doubleTap, let modifier = binding.modifiers.first {
                    down = CGEventSource.flagsState(.hidSystemState).contains(modifier.flag)
                } else {
                    down = CGEventSource.keyState(.hidSystemState, key: CGKeyCode(binding.keyCode))
                }
                if !AXIsProcessTrusted() {
                    cancel()
                    onFailure()
                    return
                }
                if session.mode == .hold && !down {
                    cancel()
                    return
                }
            }
        }
    }

    private func interrupt(_ kind: TapRecovery.Kind, reason: TapRecovery.Reason) {
        let action = recovery.disabled(kind: kind, reason: reason, mouseExpectedEnabled: mouseEnabled,
                                       trusted: kind == .keyboard && AXIsProcessTrusted(),
                                       now: ProcessInfo.processInfo.systemUptime)
        guard action != .ignore else { return }
        resetMouseInput()
        if action == .cancelMouseSession && AXIsProcessTrusted() { return }
        keys = KeyOwnership()
        doubleTap.reset()
        if action == .reenableKeyboard, installed {
            let keyboard = sources[0].0
            CGEvent.tapEnable(tap: keyboard, enable: true)
            if CGEvent.tapIsEnabled(tap: keyboard) { return }
        }
        policy.authorized = false
        failurePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self, failurePending, installed else { return }
            onFailure()
        }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent, kind: TapRecovery.Kind) -> Bool {
        guard installed, !failurePending else { return false }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            interrupt(kind, reason: type == .tapDisabledByTimeout ? .timeout : .userInput)
            return false
        case .keyDown, .keyUp, .flagsChanged:
            recovery.keyboardEventReceived()
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            if type == .flagsChanged {
                let flags = Set(Modifier.allCases.filter { event.flags.contains($0.flag) })
                if binding.doubleTap, let target = binding.modifiers.first {
                    let decision = doubleTap.flagsChanged(flags, now: ProcessInfo.processInfo.systemUptime,
                                                          target: target, allowed: policy.allowed, isOpen: session != nil)
                    switch decision {
                    case .begin:
                        if let placement = preparePlacement() { begin(placement) }
                        else { doubleTap.reset() }
                    case .release: releaseChord()
                    case .cancel: cancel()
                    case .none: break
                    }
                } else if session != nil, keys.releasedModifier(flags) {
                    releaseChord()
                }
                return false
            }
            let decision: KeyOwnership.Decision
            var placement: Placement?
            if type == .keyUp {
                decision = keys.up(code)
            } else {
                doubleTap.otherKeyPressed()
                let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                if binding.doubleTap {
                    if code != 53 && !repeated { return false }
                    decision = keys.down(code, flags: [], repeated: repeated, binding: HotKey(-1, []),
                                         allowed: false, isOpen: session != nil)
                } else {
                    if code != binding.keyCode && code != 53 && !repeated { return false }
                    let flags = Set(Modifier.allCases.filter { event.flags.contains($0.flag) })
                    if !repeated && code == binding.keyCode && flags == Set(binding.modifiers) && session == nil && policy.allowed {
                        placement = preparePlacement()
                    }
                    decision = keys.down(code, flags: flags, repeated: repeated, binding: binding,
                                         allowed: policy.allowed && (placement != nil || session != nil), isOpen: session != nil)
                    if decision == .pass && session == nil && buttons.isEmpty && placement != nil { setMouse(false) }
                }
            }
            switch decision {
            case .begin: if let placement { begin(placement) }
            case .cancel: cancel()
            case .release: releaseChord()
            case .pass, .consume: break
            }
            return decision != .pass
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let owned = buttons.remove(event.getIntegerValueField(.mouseEventButtonNumber)) != nil
            if session == nil && buttons.isEmpty { setMouse(false) }
            return owned
        default:
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            let dragging = type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged
            let ownedDrag = dragging && buttons.contains(button)
            guard let current = session else { return ownedDrag }
            let clicking = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
            if clicking { buttons.insert(button) }
            guard let mainDisplay else { cancel(); return clicking || ownedDrag }
            let point = Geometry.appPoint(Point(event.location), main: mainDisplay.frame,
                                          quartzOrigin: mainDisplay.quartzOrigin)
            if clicking {
                if !policy.allowed { cancel() }
                else if let result = session?.click(at: point, secondary: type != .leftMouseDown) {
                    finish(result)
                    if session != nil && current.selection != session?.selection { publish() }
                }
                return true
            }
            session?.move(point)
            if current.selection != session?.selection { publish() }
            return ownedDrag
        }
    }

    private func preparePlacement() -> Placement? {
        let cursor = Point(NSEvent.mouseLocation)
        let screens = NSScreen.screens
        // Keep a single layout snapshot until DesktopContext cancels on screen changes.
        let mainID = CGMainDisplayID()
        guard let main = screens.first(where: { $0.displayID == mainID }) ?? screens.first,
              let i = Bounds.display(at: cursor, frames: screens.map({ Bounds($0.frame) })),
              let candidate = Placement(cursor: cursor, visible: Bounds(screens[i].visibleFrame)), installed else { return nil }
        setMouse(true)
        guard CGEvent.tapIsEnabled(tap: sources[1].0) else { setMouse(false); return nil }
        mainDisplay = (Bounds(main.frame), Point(CGDisplayBounds(mainID).origin))
        return candidate
    }

    private func releaseChord() {
        guard policy.allowed else { cancel(); return }
        if let result = session?.finish(at: Point(NSEvent.mouseLocation), mouse: false) { finish(result) }
    }
}
