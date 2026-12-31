import Foundation

public struct Placement: Sendable {
    public let start: Point
    public let center: Point

    public init?(cursor: Point, visible: Bounds) {
        guard visible.width >= Geometry.canvas, visible.height >= Geometry.canvas else { return nil }
        start = cursor
        center = Point(x: visible.x + visible.width / 2,
                       y: visible.y + visible.height / 2)
    }
}

public enum Mode: String, Codable, Sendable { case hold, click }
public enum Selection: Equatable, Sendable { case guarded, center, outside, sector(Int) }
public enum Outcome: Equatable, Sendable { case none, cancel, configure, perform(Int) }

// Only a callback for the latest presentation may change a reused panel.
public struct Presentation: Sendable {
    public private(set) var generation = 0
    public private(set) var visible = false
    public init() {}
    @discardableResult public mutating func update(visible: Bool) -> Int {
        generation += 1
        self.visible = visible
        return generation
    }
    public func matches(_ token: Int, visible: Bool) -> Bool {
        token == generation && self.visible == visible
    }
}

public struct RingSession: Sendable {
    public let placement: Placement
    public let mode: Mode
    public private(set) var selection: Selection
    public private(set) var open = true
    public let slotCount: Int
    private let occupied: Set<Int>

    public init(placement: Placement, mode: Mode, occupied: Set<Int>, slotCount: Int = Geometry.maxSlots) {
        self.placement = placement
        self.mode = mode
        let count = Geometry.slotCount(slotCount)
        self.slotCount = count
        self.occupied = occupied.intersection(0..<count)
        selection = placement.start == placement.center ? .center : .guarded
    }

    public mutating func move(_ p: Point) {
        guard open else { return }
        if selection == .guarded && hypot(p.x - placement.start.x, p.y - placement.start.y) <= 10 { return }
        let c = placement.center
        let dx = p.x - c.x, dy = p.y - c.y
        if mode == .click && dx * dx + dy * dy > Geometry.radius * Geometry.radius {
            selection = .outside
            return
        }
        selection = Geometry.sector(dx: dx, dy: dy, count: slotCount).map(Selection.sector) ?? .center
    }

    public mutating func click(at point: Point, secondary: Bool) -> Outcome {
        if secondary {
            let outside = hypot(point.x - placement.center.x, point.y - placement.center.y) > Geometry.radius
            if mode == .click && !outside { return .none }
            return cancel()
        }
        return finish(at: point, mouse: true)
    }

    public mutating func finish(at p: Point, mouse: Bool) -> Outcome {
        guard open, mouse || mode == .hold else { return .none }
        let outside = hypot(p.x - placement.center.x, p.y - placement.center.y) > Geometry.radius
        if mouse && outside {
            open = false
            return .cancel
        }
        if mouse && mode == .click {
            let c = placement.center
            selection = Geometry.sector(dx: p.x - c.x, dy: p.y - c.y, count: slotCount).map(Selection.sector) ?? .center
            if selection == .center && occupied.isEmpty {
                open = false
                return .configure
            }
            if case .sector(let i) = selection, occupied.contains(i) {
                open = false
                return .perform(i)
            }
            // Keep the ring open when clicking an empty slot or non-empty center in click mode.
            return .none
        }
        move(p)
        open = false
        if mouse && selection == .center && occupied.isEmpty { return .configure }
        guard !mouse || !outside, case .sector(let i) = selection, occupied.contains(i) else { return .cancel }
        return .perform(i)
    }

    public mutating func cancel() -> Outcome {
        guard open else { return .none }
        open = false
        return .cancel
    }
}
