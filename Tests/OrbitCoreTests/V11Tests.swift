import Foundation
import Testing
import OrbitCore

@Test(arguments: [Mode.hold, .click])
func mouseAlwaysEndsSession(mode: Mode) throws {
    let center = Point(x: 500, y: 500)
    let screen = Bounds(x: 0, y: 0, width: 1000, height: 1000)
    let placement = try #require(Placement(cursor: center, visible: screen))
    let north = Geometry.position(0, center: center)
    let empty = Geometry.position(1, center: center, count: 3)
    let outside = Geometry.position(0, center: center, distance: Geometry.radius + 1)
    let stayOpenOnEmptyOrCenter = (mode == .click)
    let cases: [(Set<Int>, Point, Outcome, Bool)] = [
        ([0], north, .perform(0), false),
        ([0], empty, stayOpenOnEmptyOrCenter ? .none : .cancel, stayOpenOnEmptyOrCenter),
        ([0], center, stayOpenOnEmptyOrCenter ? .none : .cancel, stayOpenOnEmptyOrCenter),
        ([0], outside, .cancel, false),
        ([], north, stayOpenOnEmptyOrCenter ? .none : .cancel, stayOpenOnEmptyOrCenter),
        ([], center, .configure, false),
        ([7], center, .configure, false)
    ]
    for (occupied, point, expected, expectedOpen) in cases {
        for right in [false, true] {
            var session = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: 3)
            session.move(empty)
            let isOutside = point == outside
            let result = session.click(at: point, secondary: right)
            if right {
                if mode == .click && !isOutside {
                    #expect(result == .none)
                    #expect(session.open)
                } else {
                    #expect(result == .cancel)
                    #expect(!session.open)
                }
            } else {
                #expect(result == expected)
                #expect(session.open == expectedOpen)
                if !expectedOpen {
                    #expect(session.finish(at: north, mouse: false) == .none)
                    #expect(session.click(at: north, secondary: false) == .none)
                }
            }
        }
    }
    let start = Point(x: 400, y: 500)
    let shifted = try #require(Placement(cursor: start, visible: screen))
    var guarded = RingSession(placement: shifted, mode: mode, occupied: [6])
    if mode == .click {
        // Click 模式下直接点击圆盘内有效扇区立刻触发
        #expect(guarded.click(at: start, secondary: false) == .perform(6))
    } else {
        #expect(guarded.click(at: start, secondary: false) == .cancel)
    }
    var moved = RingSession(placement: shifted, mode: mode, occupied: [6])
    #expect(moved.click(at: Point(x: 389, y: 500), secondary: false) == .perform(6))
}

@Test(arguments: 3...8)
func variableGeometry(count: Int) throws {
    let zero = Point(x: 0, y: 0)
    #expect(Geometry.position(0, center: zero, count: count) == Point(x: 0, y: Geometry.orbit))
    #expect(Geometry.sector(dx: 0, dy: Geometry.dead, count: count) == nil)
    for i in 0..<count {
        let p = Geometry.position(i, center: zero, count: count)
        #expect(Geometry.sector(dx: p.x, dy: p.y, count: count) == i)
        let angle = (Double(i) + 0.5) * 2 * Double.pi / Double(count)
        for epsilon in [-1e-9, 0, 1e-9] {
            let sector = Geometry.sector(dx: Geometry.orbit * sin(angle + epsilon), dy: Geometry.orbit * cos(angle + epsilon), count: count)
            #expect(sector == (epsilon < 0 ? i : (i + 1) % count))
        }
    }
}

@Test func hiddenSlotsSurviveStorageButCannotExecute() throws {
    var config = Config()
    let item = Slot(name: "Example", target: .url("https://example.org"))
    for i in [2, 3, 7] { config.set(item, at: i) }
    let original = config
    let ticket = SlotTicket(index: 7, item: item, revision: 1)
    config.preferences.slotCount = 3
    let data = try config.encoded()
    config = try Config.decode(data)
    #expect(config.visibleSlots.count == 3)
    #expect(config.hiddenConfiguredCount == 2)
    #expect(config.slots.count == 8)
    #expect(!ticket.matches(config, revision: 1))
    #expect(SlotTicket(index: 2, item: item, revision: 1).matches(config, revision: 1))
    config.preferences.slotCount = 8
    #expect(config == original)
    #expect(ticket.matches(config, revision: 1))
}

@Test func strictSlotCountMigration() throws {
    let data = try Config().encoded()
    var root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var prefs = try #require(root["preferences"] as? [String: Any])
    #expect(prefs.removeValue(forKey: "slotCount") as? Int == 8)
    root["preferences"] = prefs
    let legacy = try JSONSerialization.data(withJSONObject: root)
    #expect(try Config.decode(legacy) == Config())
    let text = String(decoding: data, as: UTF8.self)
    for value in ["true", "false", "null", "3.0", "6e0", "4.1", "2", "9", "\"5\"", "[]", "3, \"unknown\": 0"] {
        let invalid = text.replacingOccurrences(of: "\"slotCount\" : 8", with: "\"slotCount\" : \(value)")
        #expect(invalid != text)
        #expect(throws: ConfigError.self) { try Config.decode(Data(invalid.utf8)) }
    }
    for count in [2, 9] {
        var config = Config()
        config.preferences.slotCount = count
        #expect(throws: ConfigError.self) { try config.validated() }
    }
}

@Test func holdClickConsumesKeyPairWithoutSecondRelease() {
    var keys = KeyOwnership()
    let key = HotKey()
    #expect(keys.down(key.keyCode, flags: Set(key.modifiers), repeated: false, binding: key,
                      allowed: true, isOpen: false) == .begin)
    keys.cancel()
    #expect(keys.releasedModifier([]) == false)
    #expect(keys.up(key.keyCode) == .consume)
    #expect(keys.up(key.keyCode) == .pass)
}

@Test func permissionStartupAndDismissal() {
    var first = PermissionGuide()
    #expect(first.observe(trusted: false, installed: false) == true)
    #expect(first.state == .firstTimeUnauthorized)
    #expect(first.observe(trusted: false, installed: false) == false)
    first.begin()
    first.dismiss()
    #expect(!first.polling)
    #expect(first.observe(trusted: false, installed: false) == false)
    #expect(first.state == .firstTimeUnauthorized)
    first.begin()
    #expect(first.polling)
    var resigned = PermissionGuide(previouslyReady: true)
    #expect(resigned.observe(trusted: false, installed: false) == true)
    #expect(resigned.state == .stalePermission)
    var broken = PermissionGuide()
    #expect(broken.observe(trusted: true, installed: false) == true)
    #expect(broken.state == .stalePermission)
}

@Test(arguments: [false, true])
func permissionLossAfterReadyDismissal(deferFirst: Bool) {
    var flow = PermissionGuide()
    #expect(flow.observe(trusted: false, installed: false) == true)
    if deferFirst {
        flow.dismiss()
        #expect(flow.observe(trusted: false, installed: false) == false)
    }
    flow.begin()
    #expect(flow.observe(trusted: true, installed: true) == false)
    #expect(flow.state == .authorizedReady)
    flow.dismiss()
    #expect(flow.observe(trusted: false, installed: false) == true)
    #expect(flow.state == .stalePermission)
    #expect(flow.observe(trusted: false, installed: false) == false)

    #expect(flow.observe(trusted: true, installed: true) == false)
    flow.dismiss()
    #expect(flow.observe(trusted: true, installed: false) == false)
    #expect(flow.state == .stalePermission)
}

@Test func permissionDeadlineAndRecovery() {
    var flow = PermissionGuide()
    flow.begin()
    #expect(flow.state == .pollingWaiting(remainingSeconds: 120))
    flow.tick(elapsedSeconds: 119)
    flow.begin()
    #expect(flow.state == .pollingWaiting(remainingSeconds: 1))
    flow.tick(elapsedSeconds: 120)
    #expect(!flow.polling)
    #expect(flow.state == .pollingTimeout)
    flow.begin()
    #expect(flow.observe(trusted: true, installed: true) == false)
    #expect(!flow.polling)
    flow.tick(elapsedSeconds: 121)
    #expect(flow.state == .authorizedReady)
    #expect(flow.observe(trusted: true, installed: false) == true)
    #expect(flow.state == .stalePermission)
    #expect(flow.observe(trusted: true, installed: true) == false)
    #expect(flow.observe(trusted: false, installed: false) == false)
    #expect(flow.state == .stalePermission)
}

@Test func doubleTapModifierTriggerAndAntiFalsePositive() {
    var detector = ModifierDoubleTap()
    // 正常双击 Command：按下 -> 松开 -> 0.2s 内再次按下即触发 begin，松开触发 release
    #expect(detector.flagsChanged([.command], now: 1.0, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([], now: 1.12, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command], now: 1.28, target: .command, allowed: true, isOpen: false) == .begin)
    #expect(detector.flagsChanged([], now: 1.90, target: .command, allowed: true, isOpen: true) == .release)

    // Click 模式已打开后再次双击 Command 触发 cancel
    #expect(detector.flagsChanged([.command], now: 2.0, target: .command, allowed: true, isOpen: true) == .none)
    #expect(detector.flagsChanged([], now: 2.1, target: .command, allowed: true, isOpen: true) == .none)
    #expect(detector.flagsChanged([.command], now: 2.25, target: .command, allowed: true, isOpen: true) == .cancel)

    // 防 Cmd+C / Cmd+V 误触：中间有普通键按下必须打断双击
    #expect(detector.flagsChanged([.command], now: 3.0, target: .command, allowed: true, isOpen: false) == .none)
    detector.otherKeyPressed()
    #expect(detector.flagsChanged([], now: 3.1, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command], now: 3.2, target: .command, allowed: true, isOpen: false) == .none)

    // 长按超过 0.35s 不算第 1 击
    detector.reset()
    #expect(detector.flagsChanged([.command], now: 4.0, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([], now: 4.5, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command], now: 4.6, target: .command, allowed: true, isOpen: false) == .none)

    // 两次间隔超过 0.35s 不触发，并将第 2 次视为新的第 1 击
    detector.reset()
    #expect(detector.flagsChanged([.command], now: 5.0, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([], now: 5.1, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command], now: 5.6, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([], now: 5.7, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command], now: 5.85, target: .command, allowed: true, isOpen: false) == .begin)

    // 叠加其他修饰键打断双击
    detector.reset()
    #expect(detector.flagsChanged([.command], now: 6.0, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command, .shift], now: 6.05, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([], now: 6.1, target: .command, allowed: true, isOpen: false) == .none)
    #expect(detector.flagsChanged([.command], now: 6.2, target: .command, allowed: true, isOpen: false) == .none)
}

@Test func doubleTapHotKeyConfigCompatibility() throws {
    var config = Config()
    config.preferences.hotKey = .doubleTap(.command)
    #expect(config.preferences.hotKey.valid)
    let encoded = try config.encoded()
    let decoded = try Config.decode(encoded)
    #expect(decoded.preferences.hotKey == .doubleTap(.command))

    // 非法 doubleTap 组合（多修饰键或非布尔字段）被拒绝
    var invalidMulti = Config()
    invalidMulti.preferences.hotKey = HotKey(0, [.command, .option], doubleTap: true)
    #expect(throws: ConfigError.self) { try invalidMulti.validated() }

    let text = String(decoding: encoded, as: UTF8.self)
    let badBool = text.replacingOccurrences(of: "\"doubleTap\" : true", with: "\"doubleTap\" : 1")
    #expect(badBool != text)
    #expect(throws: ConfigError.self) { try Config.decode(Data(badBool.utf8)) }

    // 旧配置不含 doubleTap 字段仍可正常解码
    var root = try #require(JSONSerialization.jsonObject(with: try Config().encoded()) as? [String: Any])
    var prefs = try #require(root["preferences"] as? [String: Any])
    var hk = try #require(prefs["hotKey"] as? [String: Any])
    hk.removeValue(forKey: "doubleTap")
    prefs["hotKey"] = hk
    root["preferences"] = prefs
    let legacy = try JSONSerialization.data(withJSONObject: root)
    let legacyDecoded = try Config.decode(legacy)
    #expect(!legacyDecoded.preferences.hotKey.doubleTap)
    #expect(legacyDecoded.preferences.hotKey == HotKey())
}
