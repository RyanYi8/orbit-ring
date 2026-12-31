import Foundation
import Testing
import OrbitCore

private let frame = Bounds(x: 0, y: 0, width: 1440, height: 900)
private let origin = Point(x: 720, y: 450)
private let north = Point(x: 720, y: 450 + Geometry.orbit)
private let far = Point(x: 720, y: 1100)
private func session(_ mode: Mode, occupied: Set<Int> = [0]) throws -> RingSession {
    let placement = try #require(Placement(cursor: origin, visible: frame))
    return RingSession(placement: placement, mode: mode, occupied: occupied)
}

@Test func anglesAndBoundaries() {
    for index in 0..<8 {
        let center = Geometry.position(index, center: Point(x: 0, y: 0))
        #expect(Geometry.sector(dx: center.x, dy: center.y) == index)
        for delta in [-0.000001, 0, 0.000001] {
            let angle = (Double(index) * 45 + 22.5 + delta) * .pi / 180
            let expected = delta < 0 ? index : (index + 1) % 8
            #expect(Geometry.sector(dx: sin(angle) * 600, dy: cos(angle) * 600) == expected)
        }
    }
    #expect(Geometry.sector(dx: -0.001, dy: Geometry.dead + 0.001) == 0)
    #expect(Geometry.sector(dx: 0, dy: 0) == nil)
}

@Test func displaysAndClamping() throws {
    let point = Geometry.appPoint(Point(x: -320, y: -210), main: frame)
    #expect(point.x == -320 && point.y == 1110)
    let second = Bounds(x: -1440, y: 900, width: 1440, height: 864)
    for x in [-1440.0, -1.0] {
        for y in [900.0, 1799.0] {
            let p = try #require(Placement(cursor: Point(x: x, y: y), visible: second))
            #expect(p.center == Point(x: -720, y: 1332))
        }
    }
    let seam = try #require(Placement(cursor: Point(x: 0, y: 444.5), visible: frame))
    #expect(seam.center == Point(x: 720, y: 450))
    let small = Bounds(x: 0, y: 0, width: Geometry.canvas + 10, height: Geometry.canvas)
    #expect(Placement(cursor: origin, visible: small)?.center.x == (Geometry.canvas + 10) / 2)
    #expect(Placement(cursor: origin, visible: Bounds(x: 0, y: 0, width: Geometry.canvas - 1, height: Geometry.canvas)) == nil)
}

@Test func edgeGuardLatches() throws {
    let start = Point(x: 5, y: 5)
    let p = try #require(Placement(cursor: start, visible: frame))
    var s = RingSession(placement: p, mode: .hold, occupied: [5])
    for _ in 0..<5 { s.move(Point(x: 11, y: 13)); s.move(start) }
    #expect(s.selection == .guarded)
    var still = s
    #expect(still.finish(at: Point(x: 11, y: 13), mouse: false) == .cancel)
    s.move(Point(x: 15.01, y: 5))
    #expect(s.selection == .sector(5))
    s.move(start)
    #expect(s.selection == .sector(5))
    s.move(p.center)
    #expect(s.selection == .center)
    #expect(s.finish(at: start, mouse: false) == .perform(5))
}

@Test func holdAndExactlyOnce() throws {
    var s = try session(.hold)
    var quick = s
    #expect(quick.finish(at: origin, mouse: false) == .cancel)
    s.move(north)
    s.move(origin)
    #expect(s.selection == .center)
    #expect(s.finish(at: far, mouse: false) == .perform(0))
    #expect(s.finish(at: north, mouse: false) == .none)
    #expect(s.cancel() == .none)
    var empty = try session(.hold, occupied: [2])
    #expect(empty.finish(at: north, mouse: false) == .cancel)
}

@Test func clickBoundariesAndEmpty() throws {
    var s = try session(.click)
    #expect(s.finish(at: far, mouse: false) == .none)
    s.move(far)
    #expect(s.selection == .outside)
    s.move(north)
    #expect(s.selection == .sector(0))
    for (d, result, shouldStayOpen) in [
        (Geometry.dead, Outcome.configure, false),
        (Geometry.dead + 0.01, .perform(0), false),
        (Geometry.radius, .perform(0), false),
        (Geometry.radius + 0.01, .cancel, false)
    ] {
        var copy = s
        #expect(copy.finish(at: Point(x: origin.x, y: origin.y + d), mouse: true) == result)
        #expect(copy.open == shouldStayOpen)
    }
    for mode in [Mode.hold, .click] {
        var empty = try session(mode, occupied: [])
        #expect(empty.finish(at: origin, mouse: true) == .configure)
    }
    #expect(s.cancel() == .cancel)
    #expect(s.finish(at: north, mouse: true) == .none)
}

@Test func secondaryClickAndEmptySlotCancel() throws {
    var click = try session(.click)
    click.move(north)
    // Click 模式：点击圆盘内部右键或空槽位保持打开不消失；点击外部立刻消失
    #expect(click.click(at: north, secondary: true) == .none)
    #expect(click.open)
    #expect(click.click(at: far, secondary: true) == .cancel)
    #expect(!click.open)
    var empty = try session(.click, occupied: [4])
    #expect(empty.click(at: north, secondary: false) == .none)
    #expect(empty.open)
    #expect(empty.click(at: far, secondary: false) == .cancel)
    #expect(!empty.open)
}

@Test func policyMatrix() {
    var policy = InputPolicy()
    policy.frontID = "org.editor"
    policy.fullScreen = false
    #expect(!policy.allowed)
    policy.authorized = true
    policy.excluded = ["org.edit"]
    #expect(policy.allowed)
    policy.fullScreen = true
    #expect(!policy.allowed)
    policy.fullScreen = nil
    #expect(!policy.allowed)
    policy.pauseInFullScreen = false
    #expect(policy.allowed)
    policy.excluded = ["org.editor"]
    #expect(!policy.allowed)
    policy.excluded = []
    policy.paused = true
    #expect(!policy.allowed)
    policy.paused = false
    policy.active = false
    #expect(!policy.allowed)
    policy.active = true
    policy.recording = true
    #expect(!policy.allowed)
}

@Test func passThroughAndPairedRelease() {
    var keys = KeyOwnership()
    let binding = HotKey()
    func down(_ allowed: Bool, repeatKey: Bool = false, open: Bool = false) -> KeyOwnership.Decision {
        keys.down(49, flags: [.option], repeated: repeatKey, binding: binding, allowed: allowed, isOpen: open)
    }
    #expect(down(false) == .pass)
    #expect(down(true, repeatKey: true) == .pass)
    #expect(keys.up(49) == .pass)
    #expect(down(true) == .begin)
    #expect(down(false, repeatKey: true) == .consume)
    #expect(keys.releasedModifier([]) == true)
    #expect(keys.up(49) == .consume)
    #expect(down(true) == .begin)
    #expect(keys.up(49) == .release)
    #expect(keys.releasedModifier([]) == false)
    #expect(down(true, open: true) == .cancel)
    keys.cancel()
    #expect(keys.up(49) == .consume)
    #expect(keys.down(53, flags: [], repeated: false, binding: binding, allowed: false, isOpen: true) == .cancel)
    #expect(keys.up(53) == .consume)
    #expect(down(true) == .begin)
    keys.cancel()
    #expect(keys.up(49) == .consume)
}
