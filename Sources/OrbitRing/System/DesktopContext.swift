import AppKit
import OrbitCore

func axValue<T>(_ element: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value as? T
}

private func fullscreen(pid: pid_t, screens: [Bounds]) -> Bool? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.12)
    let focused: AXUIElement? = axValue(app, kAXFocusedWindowAttribute) ?? axValue(app, kAXMainWindowAttribute)
    let native: Bool? = focused.flatMap { axValue($0, "AXFullScreen") }
    if native == true { return true }
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]]
    let frames = windows?.compactMap { item -> Bounds? in
        guard item[kCGWindowOwnerPID as String] as? pid_t == pid,
              item[kCGWindowLayer as String] as? Int == 0,
              let bounds = item[kCGWindowBounds as String] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        return Bounds(frame)
    }
    return InputPolicy.fullScreenState(native: native, windows: frames, screens: screens)
}

@MainActor final class DesktopContext: NSObject {
    let input: InputTap
    var refreshPermission: () -> Void = {}
    var suspended: Set<String> = []
    private var observer: AXObserver?
    private var observed: AXUIElement?
    private var check: Task<Void, Never>?
    private var pid: pid_t?

    init(input: InputTap) { self.input = input }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(changed),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(changed), name: .init(name), object: nil)
        }
        refresh()
    }

    @objc private func changed(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: suspended.insert("sleep")
        case NSWorkspace.didWakeNotification: suspended.remove("sleep")
        case NSWorkspace.screensDidSleepNotification: suspended.insert("display")
        case NSWorkspace.screensDidWakeNotification: suspended.remove("display")
        case NSWorkspace.sessionDidResignActiveNotification: suspended.insert("user")
        case NSWorkspace.sessionDidBecomeActiveNotification: suspended.remove("user")
        case .init("com.apple.screenIsLocked"): suspended.insert("lock")
        case .init("com.apple.screenIsUnlocked"): suspended.remove("lock")
        default: break
        }
        input.policy.active = suspended.isEmpty
        if input.policy.active {
            input.cancel()
            refreshPermission()
        } else {
            input.resetMouseInput()
        }
        refresh()
    }

    func refresh() {
        check?.cancel()
        let front = NSWorkspace.shared.frontmostApplication
        let id = front?.bundleIdentifier
        let previousFront = input.policy.frontID
        input.policy.frontID = id == "com.apple.loginwindow" ? nil : id
        if input.policy.frontID != previousFront { input.policy.fullScreen = nil }
        guard input.policy.active, input.policy.authorized, input.policy.pauseInFullScreen,
              let front, let id, !input.policy.excluded.contains(id) else {
            if !input.policy.pauseInFullScreen { input.policy.fullScreen = false }
            detach()
            return
        }
        let current = front.processIdentifier
        if current != pid {
            input.policy.fullScreen = nil
            attach(current)
        }
        let screens = NSScreen.screens.compactMap { screen in
            screen.displayID.map { Bounds(CGDisplayBounds($0)) }
        }
        check = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
            let state = await Task.detached { fullscreen(pid: current, screens: screens) }.value
            guard !Task.isCancelled, let self, pid == current else { return }
            input.policy.fullScreen = state
            if state == true && !input.policy.allowed { input.cancel() }
        }
    }

    private let notifications = [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification,
                                 kAXWindowResizedNotification, kAXWindowMovedNotification]
    private func attach(_ current: pid_t) {
        detach()
        pid = current
        var source: AXObserver?
        guard AXObserverCreate(current, { _, _, _, pointer in
            guard let pointer else { return }
            MainActor.assumeIsolated {
                Unmanaged<DesktopContext>.fromOpaque(pointer).takeUnretainedValue().refresh()
            }
        }, &source) == .success, let source else { return }
        let app = AXUIElementCreateApplication(current)
        AXUIElementSetMessagingTimeout(app, 0.04)
        for name in notifications {
            AXObserverAddNotification(source, app, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(source), .commonModes)
        observer = source
        observed = app
    }
    private func detach() {
        if let observer, let observed {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            for name in notifications { AXObserverRemoveNotification(observer, observed, name as CFString) }
        }
        observed = nil
        observer = nil
        pid = nil
    }
    func stop() {
        check?.cancel()
        detach()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }
}
