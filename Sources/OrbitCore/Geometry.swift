import Foundation

public struct Point: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct Bounds: Equatable, Sendable {
    public let x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    // Match Quartz's left/top-inclusive convention after flipping the y axis.
    public static func display(at p: Point, frames: [Bounds]) -> Int? {
        frames.firstIndex { p.x >= $0.x && p.x < $0.x + $0.width && p.y > $0.y && p.y <= $0.y + $0.height }
            ?? frames.firstIndex { p.x >= $0.x && p.x <= $0.x + $0.width && p.y >= $0.y && p.y <= $0.y + $0.height }
    }
}

public enum Geometry {
    public static let minSlots = 3, maxSlots = 8
    static func slotCount(_ n: Int) -> Int { min(maxSlots, max(minSlots, n)) }
    public static let dead = 62.0
    public static let radius = 196.0
    public static let orbit = 130.0
    public static let canvas = 424.0

    public static func appPoint(_ point: Point, main: Bounds, quartzOrigin: Point = Point(x: 0, y: 0)) -> Point {
        Point(x: main.x + point.x - quartzOrigin.x, y: main.y + main.height - point.y + quartzOrigin.y)
    }
    public static func position(_ index: Int, center: Point, count: Int = maxSlots, distance: Double = orbit) -> Point {
        let angle = Double(index) * 2 * .pi / Double(slotCount(count))
        return Point(x: center.x + distance * sin(angle), y: center.y + distance * cos(angle))
    }
    public static func sector(dx: Double, dy: Double, count: Int = maxSlots) -> Int? {
        let n = slotCount(count)
        guard dx * dx + dy * dy > dead * dead else { return nil }
        let degrees = atan2(dx, dy) * 180 / .pi
        // Round only floating-point noise at exact half-sector boundaries.
        let bin = (degrees + 360) * Double(n) / 360 + 0.5
        return Int(floor(bin + 4 * bin.ulp)) % n
    }
}
