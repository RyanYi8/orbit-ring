public enum Modifier: String, CaseIterable, Codable, Sendable {
    case control, option, shift, command
}

public struct HotKey: Equatable, Codable, Sendable {
    public let keyCode: Int
    public let modifiers: [Modifier]
    public let doubleTap: Bool
    public init(_ code: Int = 49, _ modifiers: [Modifier] = [.option], doubleTap: Bool = false) {
        keyCode = doubleTap ? 0 : code
        self.modifiers = modifiers
        self.doubleTap = doubleTap
    }
    public static func doubleTap(_ modifier: Modifier) -> HotKey {
        HotKey(0, [modifier], doubleTap: true)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try c.decode(Int.self, forKey: .keyCode)
        modifiers = try c.decode([Modifier].self, forKey: .modifiers)
        doubleTap = try c.decodeIfPresent(Bool.self, forKey: .doubleTap) ?? false
    }

    public var valid: Bool {
        if doubleTap {
            return keyCode == 0 && modifiers.count == 1
        }
        let reserved = modifiers == [.command] && [12, 43, 48, 49].contains(keyCode)
        return (0...126).contains(keyCode) && ![53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 127].contains(keyCode)
            && !reserved && !modifiers.isEmpty && Set(modifiers).count == modifiers.count
    }
}

public struct InputPolicy: Sendable {
    public var authorized = false
    public var paused = false
    public var recording = false
    public var active = true
    public var frontID: String?
    public var excluded: [String] = []
    public var fullScreen: Bool?
    public var pauseInFullScreen = true
    public init() {}
    // nil means the window list was unavailable; an empty list is a successful observation.
    public static func fullScreenState(native: Bool?, windows: [Bounds]?, screens: [Bounds]) -> Bool? {
        if native == true { return true }
        guard let windows else { return native }
        return windows.contains { window in
            guard window.width > 1, window.height > 1 else { return false }
            return screens.contains { screen in
                abs(screen.x - window.x) <= 2 && abs(screen.y - window.y) <= 2 &&
                abs((screen.x + screen.width) - (window.x + window.width)) <= 2 &&
                abs((screen.y + screen.height) - (window.y + window.height)) <= 2
            }
        }
    }

    public var allowed: Bool {
        guard authorized, active, !paused, !recording, let frontID, !excluded.contains(frontID) else { return false }
        return !pauseInFullScreen || fullScreen == false
    }
}

public struct TapRecovery: Sendable {
    public enum Kind: Sendable { case keyboard, mouse }
    public enum Reason: Sendable { case timeout, userInput }
    public enum Action: Equatable, Sendable { case ignore, cancelMouseSession, reenableKeyboard, fail }

    private var keyboardRetries: [Double] = []
    public init() {}

    public mutating func keyboardEventReceived() {
        if !keyboardRetries.isEmpty { keyboardRetries.removeAll(keepingCapacity: true) }
    }

    // Both disable reasons share one keyboard retry budget. Mouse events never touch it.
    public mutating func disabled(kind: Kind, reason _: Reason, mouseExpectedEnabled: Bool,
                                  trusted: Bool, now: Double) -> Action {
        if kind == .mouse { return mouseExpectedEnabled ? .cancelMouseSession : .ignore }
        guard trusted else { return .fail }
        keyboardRetries.removeAll { now - $0 > 5 }
        guard keyboardRetries.count < 2 else { return .fail }
        keyboardRetries.append(now)
        return .reenableKeyboard
    }
}

// The key-up belongs to the original key-down, even after cancellation or a modifier release.
public struct KeyOwnership: Sendable {
    private var owned: Set<Int> = []
    private var chord: HotKey?
    public init() {}
    public enum Decision: Equatable { case pass, consume, begin, release, cancel }
    public mutating func down(_ code: Int, flags: Set<Modifier>, repeated: Bool, binding: HotKey,
                              allowed: Bool, isOpen: Bool) -> Decision {
        if repeated { return owned.contains(code) ? .consume : .pass }
        owned.remove(code)
        if isOpen && code == 53 {
            owned.insert(code)
            return .cancel
        }
        guard allowed, code == binding.keyCode, flags == Set(binding.modifiers) else { return .pass }
        owned.insert(code)
        chord = binding
        return isOpen ? .cancel : .begin
    }
    public mutating func up(_ code: Int) -> Decision {
        guard owned.remove(code) != nil else { return .pass }
        guard chord?.keyCode == code else { return .consume }
        chord = nil
        return .release
    }
    public mutating func releasedModifier(_ flags: Set<Modifier>) -> Bool {
        guard let chord, !flags.isSuperset(of: chord.modifiers) else { return false }
        self.chord = nil
        return true
    }
    public mutating func cancel() { chord = nil }
}

// Pure double-tap detector for a single modifier (e.g. Command + Command).
public struct ModifierDoubleTap: Sendable {
    public static let maxPressDuration = 0.35
    public static let maxInterval = 0.35
    public enum Decision: Equatable, Sendable { case none, begin, release, cancel }
    private enum Phase: Equatable, Sendable { case idle, firstDown(Double), firstUp(Double), holding }
    private var phase: Phase = .idle
    public init() {}

    public mutating func otherKeyPressed() {
        if phase != .holding { phase = .idle }
    }
    public mutating func reset() { phase = .idle }

    public mutating func flagsChanged(_ flags: Set<Modifier>, now: Double, target: Modifier,
                                      allowed: Bool, isOpen: Bool) -> Decision {
        switch phase {
        case .holding:
            guard !flags.contains(target) else { return .none }
            phase = .idle
            return isOpen ? .release : .none
        case .idle:
            if flags == [target] { phase = .firstDown(now) }
            return .none
        case .firstDown(let pressedAt):
            if flags.isEmpty {
                phase = (now - pressedAt <= Self.maxPressDuration) ? .firstUp(now) : .idle
            } else if flags != [target] {
                phase = .idle
            }
            return .none
        case .firstUp(let releasedAt):
            if flags == [target] {
                if now - releasedAt <= Self.maxInterval {
                    if isOpen {
                        phase = .idle
                        return .cancel
                    }
                    if allowed {
                        phase = .holding
                        return .begin
                    }
                    phase = .idle
                    return .none
                }
                phase = .firstDown(now)
            } else if !flags.isEmpty {
                phase = .idle
            }
            return .none
        }
    }
}
