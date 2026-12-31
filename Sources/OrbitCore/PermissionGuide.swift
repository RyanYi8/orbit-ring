public struct PermissionGuide: Sendable {
    public enum State: Equatable, Sendable {
        case firstTimeUnauthorized, stalePermission, pollingWaiting(remainingSeconds: Int)
        case pollingTimeout, authorizedReady
    }
    public static let timeout = 120
    public private(set) var state: State = .firstTimeUnauthorized
    public var polling: Bool {
        if case .pollingWaiting = state { return true }
        return false
    }
    private var checked = false
    private var previouslyReady: Bool
    private var muted = false
    private var reminded = false

    public init(previouslyReady: Bool = false) { self.previouslyReady = previouslyReady }

    // Return true only when a new automatic presentation is warranted.
    public mutating func observe(trusted: Bool, installed: Bool) -> Bool {
        let startup = !checked
        checked = true
        if trusted && installed {
            previouslyReady = true
            muted = false
            state = .authorizedReady
            return false
        }
        let lost = state == .authorizedReady
        if !polling && state != .pollingTimeout {
            state = previouslyReady || trusted ? .stalePermission : .firstTimeUnauthorized
        }
        guard !muted else { return false }
        if startup { return true }
        guard lost, !reminded else { return false }
        reminded = true
        return true
    }

    public mutating func begin() {
        guard !polling, state != .authorizedReady else { return }
        state = .pollingWaiting(remainingSeconds: Self.timeout)
    }
    public mutating func tick(elapsedSeconds: Int) {
        guard polling else { return }
        let remaining = Self.timeout - max(0, elapsedSeconds)
        state = remaining > 0 ? .pollingWaiting(remainingSeconds: remaining) : .pollingTimeout
    }
    public mutating func dismiss() {
        guard state != .authorizedReady else { return }
        muted = true
        if polling || state == .pollingTimeout {
            state = previouslyReady ? .stalePermission : .firstTimeUnauthorized
        }
    }
}
