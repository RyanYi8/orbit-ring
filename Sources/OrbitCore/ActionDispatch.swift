import Foundation

public enum ActionError: String, Error, Sendable {
    case missing = "目标不存在或已移动"
    case wrongType = "目标类型已改变"
    case inaccessible = "无法访问目标，请检查授权或磁盘"
    case failed = "系统无法打开此目标"
    case window = "应用已启动，但无法恢复窗口"
}

public protocol TargetChecking: Sendable {
    func check(_ target: Target) async -> ActionError?
}
public protocol ActionExecuting: Sendable {
    func open(_ target: Target) async -> ActionError?
}
public struct SlotTicket: Sendable {
    public let index: Int
    public let item: Slot
    public let revision: Int
    public init(index: Int, item: Slot, revision: Int) {
        self.index = index; self.item = item; self.revision = revision
    }
    public func matches(_ config: Config, revision: Int?) -> Bool {
        self.revision == revision && config.visibleSlots.indices.contains(index) && config.slots[index] == item
    }
}

public enum ActionDispatch {
    public static func run(_ slot: Slot?, checker: some TargetChecking, executor: some ActionExecuting) async -> ActionError? {
        guard let slot else { return nil }
        if let failure = await checker.check(slot.target) { return failure }
        guard !Task.isCancelled else { return nil }
        return await executor.open(slot.target)
    }
}
