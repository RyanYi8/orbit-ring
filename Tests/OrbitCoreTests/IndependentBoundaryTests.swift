import Foundation
import Testing
import OrbitCore

private func makeTempDir(_ body: (URL) async throws -> Void) async throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("OrbitRing-IndependentTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }
    try await body(dir)
}

private func baseConfig() -> Config {
    var cfg = Config()
    cfg.set(Slot(name: "终端", target: .app("/System/Applications/Utilities/Terminal.app")), at: 0)
    cfg.set(Slot(name: "文档", target: .folder("/Users/test/Documents")), at: 2)
    cfg.set(Slot(name: "笔记", target: .file("/Users/test/notes.md")), at: 4)
    cfg.set(Slot(name: "示例站", target: .url("https://example.org/docs")), at: 6)
    cfg.preferences.excludedBundleIDs = ["com.example.RemoteDesktop"]
    return cfg
}

// MARK: - 1. 8 扇区精确边界与无限径向容错

@Test func independentEightSectorExactBoundariesAndInfiniteRadius() {
    // 四个主轴与四个斜轴中线
    let step = Geometry.dead + 1
    let cardinalSamples: [(Double, Double, Int)] = [
        (0, step, 0),       // N
        (step, step, 1),    // NE
        (step, 0, 2),       // E
        (step, -step, 3),   // SE
        (0, -step, 4),      // S
        (-step, -step, 5),  // SW
        (-step, 0, 6),      // W
        (-step, step, 7)    // NW
    ]
    for (dx, dy, expected) in cardinalSamples {
        #expect(Geometry.sector(dx: dx, dy: dy) == expected)
    }

    // 死区精确边界 Geometry.dead vs +0.0001
    for deg in stride(from: 0.0, to: 360.0, by: 45.0) {
        let rad = deg * .pi / 180
        #expect(Geometry.sector(dx: sin(rad) * (Geometry.dead - 1e-6), dy: cos(rad) * (Geometry.dead - 1e-6)) == nil)
        #expect(Geometry.sector(dx: sin(rad) * (Geometry.dead + 0.0001), dy: cos(rad) * (Geometry.dead + 0.0001)) != nil)
    }

    // 全部 8 条扇区边界（左闭右开）与远距离（10000pt）稳定性
    let boundaryDegrees = [22.5, 67.5, 112.5, 157.5, 202.5, 247.5, 292.5, 337.5]
    for (idx, deg) in boundaryDegrees.enumerated() {
        let nextIdx = (idx + 1) % 8
        for radius in [Geometry.dead + 1, Geometry.orbit, Geometry.radius, 600.0, 10000.0] {
            let below = (deg - 1e-6) * .pi / 180
            let exact = deg * .pi / 180
            let above = (deg + 1e-6) * .pi / 180
            #expect(Geometry.sector(dx: sin(below) * radius, dy: cos(below) * radius) == idx)
            #expect(Geometry.sector(dx: sin(exact) * radius, dy: cos(exact) * radius) == nextIdx)
            #expect(Geometry.sector(dx: sin(above) * radius, dy: cos(above) * radius) == nextIdx)
        }
    }

    // 0° / 360° 回绕
    let wrapNeg = 359.999999 * .pi / 180
    let wrapPos = 0.000001 * .pi / 180
    #expect(Geometry.sector(dx: sin(wrapNeg) * 500, dy: cos(wrapNeg) * 500) == 0)
    #expect(Geometry.sector(dx: sin(wrapPos) * 500, dy: cos(wrapPos) * 500) == 0)
}

// MARK: - 2. Edge-Clamp Guard 抖动与单次解锁锁存

@Test func independentEdgeClampGuardJitterDoesNotAccumulate() throws {
    let visible = Bounds(x: 0, y: 0, width: 1440, height: 900)
    let start = Point(x: 4, y: 4)
    let placement = try #require(Placement(cursor: start, visible: visible))
    #expect(placement.center == Point(x: 720, y: 450))

    var session = RingSession(placement: placement, mode: .hold, occupied: Set(0..<8))
    #expect(session.selection == .guarded)

    // 围绕起点做多圈半径 <= 10.0pt 的抖动（累计位移远超 100pt）
    for step in 0..<36 {
        let angle = Double(step) * 10.0 * .pi / 180.0
        let jitter = Point(x: start.x + cos(angle) * 9.99, y: start.y + sin(angle) * 9.99)
        session.move(jitter)
        #expect(session.selection == .guarded)
    }
    // 恰好 10.0pt 仍在保护态
    session.move(Point(x: start.x + 6.0, y: start.y + 8.0))
    #expect(session.selection == .guarded)

    // 保护态下 Hold 松手或 Click 左击均安全取消
    var holdCopy = session
    #expect(holdCopy.finish(at: Point(x: start.x + 6.0, y: start.y + 8.0), mouse: false) == .cancel)
    var clickSession = RingSession(placement: placement, mode: .click, occupied: Set(0..<8))
    #expect(clickSession.click(at: Point(x: start.x + 6.0, y: start.y + 8.0), secondary: false) == .cancel)

    // 超过 10.0pt 立即解锁，并基于新圆心 (162, 162) 计算方向（此时点在圆心左下 -> SW = 5）
    session.move(Point(x: start.x + 10.01, y: start.y))
    #expect(session.selection == .sector(5))

    // 解锁后回到起点 P0 不会重新锁回 guarded
    session.move(start)
    #expect(session.selection == .sector(5))
}

// MARK: - 3. Hold / Click 快速连续触发、配对释放与中断取消

@Test func independentHoldClickRapidCyclesAndInterruptions() throws {
    let visible = Bounds(x: 0, y: 0, width: 1440, height: 900)
    let origin = Point(x: 720, y: 450)
    let placement = try #require(Placement(cursor: origin, visible: visible))

    // Hold 模式：环内有效左击立即确认，环外左击取消，右键取消
    var hold = RingSession(placement: placement, mode: .hold, occupied: [0, 2])
    let northInside = Point(x: origin.x, y: origin.y + Geometry.orbit)
    hold.move(northInside)
    #expect(hold.click(at: northInside, secondary: false) == .perform(0))
    #expect(!hold.open)
    #expect(hold.finish(at: origin, mouse: false) == .none)
    hold = RingSession(placement: placement, mode: .hold, occupied: [0, 2])
    #expect(hold.click(at: Point(x: origin.x, y: origin.y + Geometry.radius + 10), secondary: false) == .cancel)
    #expect(!hold.open)
    #expect(hold.finish(at: northInside, mouse: false) == .none)

    // Hold 模式快速连续多轮：验证 Presentation 代次隔离
    var presentation = Presentation()
    var keys = KeyOwnership()
    let binding = HotKey(49, [.option])
    for cycle in 0..<5 {
        let openToken = presentation.update(visible: true)
        #expect(keys.down(49, flags: [.option], repeated: false, binding: binding, allowed: true, isOpen: false) == .begin)
        // 自动重复被消费
        #expect(keys.down(49, flags: [.option], repeated: true, binding: binding, allowed: true, isOpen: true) == .consume)
        var s = RingSession(placement: placement, mode: .hold, occupied: [0, 2])
        if cycle % 2 == 0 {
            // 先松修饰键
            #expect(keys.releasedModifier([]) == true)
            #expect(s.finish(at: Point(x: 860, y: 450), mouse: false) == .perform(2))
            // 随后松开主键应被消费但不再次触发 release
            #expect(keys.up(49) == .consume)
        } else {
            // Esc 中断取消
            #expect(keys.down(53, flags: [], repeated: false, binding: binding, allowed: true, isOpen: true) == .cancel)
            #expect(s.cancel() == .cancel)
            keys.cancel()
            #expect(keys.up(53) == .consume)
            #expect(keys.up(49) == .consume)
            #expect(s.finish(at: Point(x: 860, y: 450), mouse: false) == .none)
        }
        let closeToken = presentation.update(visible: false)
        #expect(!presentation.matches(openToken, visible: true))
        #expect(presentation.matches(closeToken, visible: false))
    }

    // Click 模式：热键松开不关闭，再次按下热键取消；全空点击中心打开设置
    var click = RingSession(placement: placement, mode: .click, occupied: [1])
    #expect(click.finish(at: Point(x: 780, y: 510), mouse: false) == .none)
    #expect(click.open)
    #expect(click.click(at: Point(x: origin.x, y: origin.y + Geometry.radius + 0.01), secondary: false) == .cancel)
    #expect(!click.open)

    var emptyHold = RingSession(placement: placement, mode: .hold, occupied: [])
    #expect(emptyHold.finish(at: origin, mouse: false) == .cancel)
    var emptyHoldClick = RingSession(placement: placement, mode: .hold, occupied: [])
    #expect(emptyHoldClick.click(at: origin, secondary: false) == .configure)
}

// MARK: - 4. 恶意/畸形/超大/未来版本 JSON 导入验证

@Test func independentMalformedAndFutureJSONImport() async throws {
    try await makeTempDir { dir in
        let store = ConfigStore(directory: dir)
        let initial = try await store.load()
        let saved = try await store.commit(baseConfig(), revision: initial.revision)

        let badPayloads: [String] = [
            "",
            "null",
            "[]",
            "{",
            "{\"schemaVersion\": \"1\"}",
            "{\"schemaVersion\": 1.0, \"preferences\": {}, \"slots\": []}",
            "{\"schemaVersion\": 0, \"preferences\": {}, \"slots\": []}",
            "{\"schemaVersion\": -1, \"preferences\": {}, \"slots\": []}",
            "{\"schemaVersion\": true, \"preferences\": {}, \"slots\": []}"
        ]
        for (i, payload) in badPayloads.enumerated() {
            let file = dir.appendingPathComponent("bad-\(i).json")
            try Data(payload.utf8).write(to: file)
            await #expect(throws: ConfigError.self) { try await store.validateImport(file) }
        }

        // 未来版本必须返回 .unsupported
        let futureFile = dir.appendingPathComponent("future.json")
        try Data("{\"schemaVersion\": 99, \"preferences\": {}, \"slots\": []}".utf8).write(to: futureFile)
        await #expect(throws: ConfigError.unsupported) { try await store.validateImport(futureFile) }

        // 超大文件（1 MiB + 1）必须返回 .tooLarge
        let hugeFile = dir.appendingPathComponent("huge.json")
        try Data(repeating: 0x20, count: Config.limit + 1).write(to: hugeFile)
        await #expect(throws: ConfigError.tooLarge) { try await store.validateImport(hugeFile) }

        // 验证非法导入不会破坏已有已提交配置
        let current = try await store.load()
        #expect(current == saved)
        #expect(current.config == baseConfig())
    }
}

// MARK: - 5. 配置损坏自愈与只读目录写失败保护

@Test func independentCorruptRecoveryAndReadOnlyDirectoryProtection() async throws {
    // 5a: 损坏文件恢复并保留原始字节
    try await makeTempDir { dir in
        let configURL = dir.appendingPathComponent("config.json")
        let corruptBytes = Data("{ invalid json \u{0000} payload".utf8)
        try corruptBytes.write(to: configURL)

        let store = ConfigStore(directory: dir)
        let snapshot = try await store.load()
        let backupURL = try #require(snapshot.backup)
        #expect(backupURL.lastPathComponent.hasPrefix("config.corrupt-"))
        #expect(try Data(contentsOf: backupURL) == corruptBytes)
        #expect(snapshot.config == Config())
        #expect(try Config.decode(Data(contentsOf: configURL)) == Config())
    }

    // 5b: 只读目录下写失败不破坏原配置
    try await makeTempDir { dir in
        let configURL = dir.appendingPathComponent("config.json")
        let validBytes = try baseConfig().encoded()
        try validBytes.write(to: configURL)

        let store = ConfigStore(directory: dir)
        let loaded = try await store.load()
        #expect(loaded.config == baseConfig())

        // 将目录设为只读（0500），尝试 commit 新配置
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        do {
            _ = try await store.commit(Config(), revision: loaded.revision)
            Issue.record("Expected commit in read-only directory to fail")
        } catch {
            // 预期失败
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)

        // 原文件内容与内存状态均未被破坏
        #expect(try Data(contentsOf: configURL) == validBytes)
        let after = try await store.load()
        #expect(after == loaded)
    }

    // 5c: 只读目录下存在损坏文件时，备份失败不得覆盖原损坏文件
    try await makeTempDir { dir in
        let configURL = dir.appendingPathComponent("config.json")
        let corruptBytes = Data("{broken".utf8)
        try corruptBytes.write(to: configURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)

        let store = ConfigStore(directory: dir)
        do {
            _ = try await store.load()
            Issue.record("Expected load in read-only directory with corrupt file to fail")
        } catch {
            // 预期失败
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        #expect(try Data(contentsOf: configURL) == corruptBytes)
    }
}

// MARK: - 6. URL 敏感参数、危险 Scheme 与非法主机名

@Test func independentURLSecurityAndValidationBoundaries() throws {
    // 合法 URL 与自动补全
    #expect(try Target.web("example.org") == .url("https://example.org"))
    #expect(try Target.web("  https://sub.example.org:8443/a/b?q=1#top  ") == .url("https://sub.example.org:8443/a/b?q=1#top"))
    #expect(try Target.web("http://[::1]:8080/health", complete: false) == .url("http://[::1]:8080/health"))

    // 敏感查询参数（含大小写变体）
    let sensitiveURLs = [
        "https://example.org/?token=abc",
        "https://example.org/?TOKEN=abc",
        "https://example.org/?a=1&access_token=xyz",
        "https://example.org/?api_key=123",
        "https://example.org/?Password=secret",
        "https://example.org/?secret=1"
    ]
    for url in sensitiveURLs {
        #expect(throws: ConfigError.self) { try Target.web(url, complete: false) }
        #expect(throws: ConfigError.self) { try Target.web(url, complete: true) }
    }

    // 危险或非 HTTP(S) scheme
    let badSchemes = [
        "javascript:alert(1)",
        "file:///etc/passwd",
        "ftp://example.org/file",
        "data:text/html,<script>alert(1)</script>",
        "mailto:test@example.org",
        "ssh://user@example.org",
        "applescript://com.apple.scripteditor",
        "tel:+1234567890"
    ]
    for url in badSchemes {
        #expect(throws: ConfigError.self) { try Target.web(url, complete: false) }
    }

    // 非法主机名、端口、凭据与控制符
    let longLabel = String(repeating: "a", count: 64)
    let longHost = Array(repeating: String(repeating: "a", count: 50), count: 6).joined(separator: ".") // >253
    let badHosts = [
        "https://",
        "https://user:pass@example.org/",
        "https://user@example.org/",
        "https://a..b.com/",
        "https://-leading.example.org/",
        "https://trailing-.example.org/",
        "https://\(longLabel).example.org/",
        "https://\(longHost)/",
        "https://example.org:0/",
        "https://example.org:65536/",
        "https://example.org\\path",
        "https://example.org/\u{0007}",
        "//example.org/path"
    ]
    for url in badHosts {
        #expect(throws: ConfigError.self) { try Target.web(url, complete: false) }
    }
}

// MARK: - 7. 排除名单非法 Bundle ID 校验

@Test func independentExcludedBundleIDValidation() throws {
    let validIDs = ["com.apple.Safari", "org.example.My-App2", "A1.B2.C-3"]
    var validCfg = Config()
    validCfg.preferences.excludedBundleIDs = validIDs
    #expect(try validCfg.validated().preferences.excludedBundleIDs == validIDs)

    let invalidLists: [[String]] = [
        [""],
        [" "],
        ["com.example.App Name"],
        [".com.example.app"],
        ["com.example.app."],
        ["com..example.app"],
        ["com.example/app"],
        ["com.example.app\n"],
        ["com.示例.app"],
        ["com.example.dup", "com.example.dup"]
    ]
    for list in invalidLists {
        var cfg = Config()
        cfg.preferences.excludedBundleIDs = list
        #expect(throws: ConfigError.self) { try cfg.validated() }
    }
}

// MARK: - 8. 全屏多窗口与无窗口三态矩阵

@Test func independentFullScreenMultiWindowAndWindowlessTriState() {
    let mainScreen = Bounds(x: 0, y: 0, width: 1440, height: 900)
    let leftScreen = Bounds(x: -1920, y: 0, width: 1920, height: 1080)
    let screens = [mainScreen, leftScreen]

    let normalWin = Bounds(x: 100, y: 100, width: 800, height: 600)
    let tinyHelper = Bounds(x: 0, y: 0, width: 1, height: 1)
    let leftFull = Bounds(x: -1920, y: 0, width: 1920, height: 1080)
    let withinTolerance = Bounds(x: -2, y: 2, width: 1444, height: 896)
    let beyondTolerance = Bounds(x: -2.01, y: 0, width: 1442.01, height: 900)

    // 副屏全屏 + 主屏浮窗 -> true
    #expect(InputPolicy.fullScreenState(native: false, windows: [normalWin, tinyHelper, leftFull], screens: screens) == true)
    // 仅普通窗口与 1x1 隐形窗 -> false
    #expect(InputPolicy.fullScreenState(native: nil, windows: [normalWin, tinyHelper], screens: screens) == false)
    // 容差边界
    #expect(InputPolicy.fullScreenState(native: nil, windows: [withinTolerance], screens: screens) == true)
    #expect(InputPolicy.fullScreenState(native: nil, windows: [beyondTolerance], screens: screens) == false)
    // 无窗口前台 App（窗口列表成功但为空）-> false
    #expect(InputPolicy.fullScreenState(native: nil, windows: [], screens: screens) == false)
    // 窗口列表不可用（nil）且 AX 无结论 -> nil（未知）
    #expect(InputPolicy.fullScreenState(native: nil, windows: nil, screens: screens) == nil)

    // 策略组合验证
    var policy = InputPolicy()
    policy.authorized = true
    policy.frontID = "com.example.App"
    policy.pauseInFullScreen = true

    policy.fullScreen = false
    #expect(policy.allowed == true)
    policy.fullScreen = true
    #expect(policy.allowed == false)
    policy.fullScreen = nil
    #expect(policy.allowed == false) // unknown 保守透传

    // 关闭全屏暂停开关后，fullScreen = true/nil 均允许，但排除名单仍生效
    policy.pauseInFullScreen = false
    #expect(policy.allowed == true)
    policy.fullScreen = true
    #expect(policy.allowed == true)
    policy.excluded = ["com.example.App"]
    #expect(policy.allowed == false)
}

// MARK: - 9. V1.1 AC-18：全槽位数（3–8）双模式点击防透传、138.0/138.01 边界与 Guard 对抗

@Test(arguments: 3...8)
func independentV11ClickNoPassThroughAndBoundaryAdversarial(slotCount: Int) throws {
    let screen = Bounds(x: 0, y: 0, width: 1440, height: 900)
    let center = Point(x: 720, y: 450)
    let placement = try #require(Placement(cursor: center, visible: screen))

    for mode in [Mode.hold, .click] {
        // 9a: 所有可见有效槽位在 138.0pt 内缘点击均立即确认且终止会话，后续松键/再点绝不重复触发
        for targetIdx in 0..<slotCount {
            let occupied: Set<Int> = [targetIdx]
            let onEdge = Geometry.position(targetIdx, center: center, count: slotCount, distance: targetIdx == 0 ? Geometry.radius : Geometry.radius - 1e-6)
            let justOutside = Geometry.position(targetIdx, center: center, count: slotCount, distance: Geometry.radius + 0.01)

            var insideSession = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: slotCount)
            #expect(insideSession.click(at: onEdge, secondary: false) == .perform(targetIdx))
            #expect(!insideSession.open)
            #expect(insideSession.finish(at: onEdge, mouse: false) == .none)
            #expect(insideSession.click(at: onEdge, secondary: false) == .none)

            // 138.01pt 圆盘外点击：双模式均取消且终止会话
            var outsideSession = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: slotCount)
            outsideSession.move(onEdge)
            #expect(outsideSession.click(at: justOutside, secondary: false) == .cancel)
            #expect(!outsideSession.open)
            #expect(outsideSession.finish(at: onEdge, mouse: false) == .none)
            #expect(outsideSession.click(at: onEdge, secondary: false) == .none)

            // 空槽点击：Hold 取消关闭；Click 保持打开不消失，点外部再关闭
            let emptyIdx = (targetIdx + 1) % slotCount
            let emptyPos = Geometry.position(emptyIdx, center: center, count: slotCount, distance: Geometry.orbit)
            var emptyClick = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: slotCount)
            if mode == .click {
                #expect(emptyClick.click(at: emptyPos, secondary: false) == .none)
                #expect(emptyClick.open)
                #expect(emptyClick.click(at: justOutside, secondary: false) == .cancel)
                #expect(!emptyClick.open)
            } else {
                #expect(emptyClick.click(at: emptyPos, secondary: false) == .cancel)
                #expect(!emptyClick.open)
                #expect(emptyClick.finish(at: onEdge, mouse: false) == .none)
            }

            // 非全空点击中心：Hold 取消关闭；Click 保持打开不消失
            var centerClick = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: slotCount)
            centerClick.move(onEdge)
            if mode == .click {
                #expect(centerClick.click(at: center, secondary: false) == .none)
                #expect(centerClick.open)
                #expect(centerClick.click(at: justOutside, secondary: false) == .cancel)
                #expect(!centerClick.open)
            } else {
                #expect(centerClick.click(at: center, secondary: false) == .cancel)
                #expect(!centerClick.open)
                #expect(centerClick.finish(at: onEdge, mouse: false) == .none)
            }

            // 右键点击：环外双模式均取消；环内 Hold 取消、Click 保持打开
            for p in [onEdge, center, justOutside] {
                var rightClick = RingSession(placement: placement, mode: mode, occupied: occupied, slotCount: slotCount)
                rightClick.move(onEdge)
                if mode == .click && p != justOutside {
                    #expect(rightClick.click(at: p, secondary: true) == .none)
                    #expect(rightClick.open)
                } else {
                    #expect(rightClick.click(at: p, secondary: true) == .cancel)
                    #expect(!rightClick.open)
                    #expect(rightClick.finish(at: onEdge, mouse: false) == .none)
                    #expect(rightClick.click(at: onEdge, secondary: false) == .none)
                }
            }
        }

        // 9b: Guard 保护态：Hold 需移动 >10pt 才解锁；Click 主动点击圆盘内有效槽位直接确认
        let edgeStart = Point(x: center.x - Geometry.orbit, y: center.y)
        let clamped = try #require(Placement(cursor: edgeStart, visible: screen))
        #expect(clamped.center == center)
        // 相对 clamped.center，edgeStart 位于正西（dx = -Geometry.orbit, dy = 0）
        let westSector = try #require(Geometry.sector(dx: -Geometry.orbit, dy: 0, count: slotCount))

        var guardedClick = RingSession(placement: clamped, mode: mode, occupied: [westSector], slotCount: slotCount)
        #expect(guardedClick.selection == .guarded)
        let tinyMove = Point(x: edgeStart.x + 6, y: edgeStart.y + 8)
        if mode == .click {
            #expect(guardedClick.click(at: tinyMove, secondary: false) == .perform(westSector))
        } else {
            #expect(guardedClick.click(at: tinyMove, secondary: false) == .cancel)
        }
        #expect(!guardedClick.open)
        #expect(guardedClick.finish(at: Point(x: edgeStart.x - 20, y: edgeStart.y), mouse: false) == .none)

        // 移动 10.01pt（向左移，仍位于西侧扇区且距离圆心 <= Geometry.radius）-> 解锁并确认
        var unlockedClick = RingSession(placement: clamped, mode: mode, occupied: [westSector], slotCount: slotCount)
        let unlockedPoint = Point(x: edgeStart.x - 10.01, y: edgeStart.y)
        #expect(unlockedClick.click(at: unlockedPoint, secondary: false) == .perform(westSector))
        #expect(!unlockedClick.open)
        #expect(unlockedClick.finish(at: unlockedPoint, mouse: false) == .none)
    }
}

// MARK: - 10. V1.1 AC-19：3–8 槽位半扇区精确边界、10000pt 远距、跨数切换与隐藏槽位隔离 + v1.0 兼容

@Test func independentV11VariableSlotBoundariesAndHiddenIsolation() async throws {
    // 10a: N = 3..8 全半扇区边界 + 10000pt 无限径向 + Geometry.dead 死区
    for count in Geometry.minSlots...Geometry.maxSlots {
        let sectorDeg = 360.0 / Double(count)
        for i in 0..<count {
            let centerDeg = Double(i) * sectorDeg
            let halfBoundaryDeg = (Double(i) + 0.5) * sectorDeg
            let nextIdx = (i + 1) % count

            // 死区边界：12点钟方向精确 Geometry.dead，斜角扣除三角函数 1-ULP 舍入
            let cRad = centerDeg * .pi / 180.0
            let insideDead = i == 0 ? Geometry.dead : Geometry.dead - 1e-6
            #expect(Geometry.sector(dx: sin(cRad) * insideDead, dy: cos(cRad) * insideDead, count: count) == nil)
            #expect(Geometry.sector(dx: sin(cRad) * (Geometry.dead + 0.0001), dy: cos(cRad) * (Geometry.dead + 0.0001), count: count) == i)

            // 半扇区边界（左闭右开）与远距离 10000pt
            for radius in [Geometry.dead + 1, Geometry.orbit, Geometry.radius, 10000.0] {
                let below = (halfBoundaryDeg - 1e-6) * .pi / 180.0
                let exact = halfBoundaryDeg * .pi / 180.0
                let above = (halfBoundaryDeg + 1e-6) * .pi / 180.0
                #expect(Geometry.sector(dx: sin(below) * radius, dy: cos(below) * radius, count: count) == i)
                #expect(Geometry.sector(dx: sin(exact) * radius, dy: cos(exact) * radius, count: count) == nextIdx)
                #expect(Geometry.sector(dx: sin(above) * radius, dy: cos(above) * radius, count: count) == nextIdx)
            }
        }
    }

    // 10b: 从 8 缩减到 3，隐藏已配置槽位不可触发，且前 3 槽为空时 RingSession 正确进入 .configure，切回 8 无损恢复
    let screen = Bounds(x: 0, y: 0, width: 1440, height: 900)
    let center = Point(x: 720, y: 450)
    let placement = try #require(Placement(cursor: center, visible: screen))

    try await makeTempDir { dir in
        let store = ConfigStore(directory: dir)
        let boot = try await store.load()

        // 仅在隐藏尾部槽位 3, 5, 7 配置目标，前 3 槽（0, 1, 2）留空
        var cfg = Config()
        let hiddenSlot3 = Slot(name: "隐藏终端", target: .app("/System/Applications/Utilities/Terminal.app"))
        let hiddenSlot5 = Slot(name: "隐藏目录", target: .folder("/Users/test/Work"))
        let hiddenSlot7 = Slot(name: "隐藏网页", target: .url("https://example.org"))
        cfg.set(hiddenSlot3, at: 3)
        cfg.set(hiddenSlot5, at: 5)
        cfg.set(hiddenSlot7, at: 7)
        let snap8 = try await store.commit(cfg, revision: boot.revision)
        #expect(snap8.config.hiddenConfiguredCount == 0)

        // 缩减到 3 槽并落盘
        var reduced = snap8.config
        reduced.preferences.slotCount = 3
        let snap3 = try await store.commit(reduced, revision: snap8.revision)
        #expect(snap3.config.visibleSlots.count == 3)
        #expect(snap3.config.visibleSlots.allSatisfy { $0 == nil })
        #expect(snap3.config.hiddenConfiguredCount == 3)

        // SlotTicket 对隐藏槽位必须返回 false
        #expect(!SlotTicket(index: 3, item: hiddenSlot3, revision: snap3.revision).matches(snap3.config, revision: snap3.revision))
        #expect(!SlotTicket(index: 5, item: hiddenSlot5, revision: snap3.revision).matches(snap3.config, revision: snap3.revision))
        #expect(!SlotTicket(index: 7, item: hiddenSlot7, revision: snap3.revision).matches(snap3.config, revision: snap3.revision))

        // RingSession 即使传入了含 3, 5, 7 的 occupied 集合，也必须自动过滤为 0..<3（全空）
        for mode in [Mode.hold, .click] {
            var sessionCenter = RingSession(placement: placement, mode: mode, occupied: [3, 5, 7], slotCount: 3)
            #expect(sessionCenter.click(at: center, secondary: false) == .configure)

            // Hold 松键在全空中心不会触发 .configure，而是安全取消
            if mode == .hold {
                var holdRelease = RingSession(placement: placement, mode: .hold, occupied: [3, 5, 7], slotCount: 3)
                #expect(holdRelease.finish(at: center, mouse: false) == .cancel)
            }

            // 指向任意 3 槽方向均不能触发隐藏槽位（Hold 取消，Click 保持打开）
            for i in 0..<3 {
                let p = Geometry.position(i, center: center, count: 3, distance: Geometry.orbit)
                var s = RingSession(placement: placement, mode: mode, occupied: [3, 5, 7], slotCount: 3)
                #expect(s.click(at: p, secondary: false) == (mode == .click ? .none : .cancel))
            }
        }

        // 重新从磁盘加载（模拟重启），再切回 8 槽位，原配置完整无损恢复
        let reloadedStore = ConfigStore(directory: dir)
        let reloaded3 = try await reloadedStore.load()
        #expect(reloaded3.config.preferences.slotCount == 3)
        #expect(reloaded3.config.hiddenConfiguredCount == 3)

        var restored = reloaded3.config
        restored.preferences.slotCount = 8
        let snapRestored = try await reloadedStore.commit(restored, revision: reloaded3.revision)
        #expect(snapRestored.config == snap8.config)
        #expect(snapRestored.config.hiddenConfiguredCount == 0)
        #expect(SlotTicket(index: 3, item: hiddenSlot3, revision: snapRestored.revision).matches(snapRestored.config, revision: snapRestored.revision))
        #expect(SlotTicket(index: 7, item: hiddenSlot7, revision: snapRestored.revision).matches(snapRestored.config, revision: snapRestored.revision))
    }

    // 10c: 临时目录构造典型 v1.0 无 slotCount 的 config.json 向后兼容验证
    try await makeTempDir { dir in
        let legacyJSON = """
        {
          "preferences": {
            "excludedBundleIDs": ["com.example.Game"],
            "hotKey": { "keyCode": 49, "modifiers": ["option"] },
            "mode": "hold",
            "pauseInFullScreen": true
          },
          "schemaVersion": 1,
          "slots": [
            { "kind": "app", "name": "终端", "path": "/System/Applications/Utilities/Terminal.app" },
            null,
            { "kind": "folder", "name": "文档", "path": "/Users/test/Documents" },
            null,
            { "kind": "file", "name": "笔记", "path": "/Users/test/notes.md" },
            null,
            { "kind": "url", "name": "示例站", "url": "https://example.org/docs" },
            null
          ]
        }
        """
        let configURL = dir.appendingPathComponent("config.json")
        try Data(legacyJSON.utf8).write(to: configURL)

        let store = ConfigStore(directory: dir)
        let loaded = try await store.load()
        #expect(loaded.backup == nil)
        #expect(loaded.config.preferences.slotCount == 8)
        #expect(loaded.config.visibleSlots.count == 8)
        #expect(loaded.config.slots[0]?.name == "终端")
        #expect(loaded.config.slots[6]?.target == .url("https://example.org/docs"))
    }
}

// MARK: - 11. V1.1 AC-21：权限引导状态机超时/负数耗时、幂等、重开与零轮询边界

@Test func independentV11PermissionGuideBoundariesAndZeroPolling() {
    // 11a: 超时边界（负数耗时、0s、119s、120s）与超时后重开轮询
    var guide = PermissionGuide()
    #expect(guide.observe(trusted: false, installed: false) == true)
    #expect(guide.state == .firstTimeUnauthorized)
    #expect(!guide.polling)

    // 多次快速 observe 幂等性：不会重复弹窗，不启动轮询
    for _ in 0..<5 {
        #expect(guide.observe(trusted: false, installed: false) == false)
        #expect(!guide.polling)
    }

    // 非轮询态下 tick 无副作用
    guide.tick(elapsedSeconds: 50)
    #expect(guide.state == .firstTimeUnauthorized)

    // 开启轮询并测试负数耗时与 119s / 120s 精确边界
    guide.begin()
    #expect(guide.polling)
    #expect(guide.state == .pollingWaiting(remainingSeconds: 120))

    guide.tick(elapsedSeconds: -10)
    #expect(guide.polling)
    #expect(guide.state == .pollingWaiting(remainingSeconds: 120))

    guide.tick(elapsedSeconds: 0)
    #expect(guide.polling)
    #expect(guide.state == .pollingWaiting(remainingSeconds: 120))

    guide.tick(elapsedSeconds: 119)
    #expect(guide.polling)
    #expect(guide.state == .pollingWaiting(remainingSeconds: 1))

    guide.tick(elapsedSeconds: 120)
    #expect(!guide.polling)
    #expect(guide.state == .pollingTimeout)

    // 超时态下再次 observe(false, false) 保持超时态不弹窗、不轮询
    #expect(guide.observe(trusted: false, installed: false) == false)
    #expect(guide.state == .pollingTimeout)
    #expect(!guide.polling)

    // 超时后用户主动重开轮询
    guide.begin()
    #expect(guide.polling)
    #expect(guide.state == .pollingWaiting(remainingSeconds: 120))

    // 授权生效立即停止轮询，且多次 observe(true, true) 幂等不开启轮询
    #expect(guide.observe(trusted: true, installed: true) == false)
    #expect(!guide.polling)
    #expect(guide.state == .authorizedReady)
    for _ in 0..<5 {
        #expect(guide.observe(trusted: true, installed: true) == false)
        #expect(!guide.polling)
    }

    // 授权生效后关闭窗口（dismiss）不静默后续首次失权，且仅提醒 1 次
    guide.dismiss()
    #expect(guide.observe(trusted: false, installed: false) == true)
    #expect(guide.state == .stalePermission)
    #expect(!guide.polling)
    // 连续失权不重复弹窗
    #expect(guide.observe(trusted: false, installed: false) == false)
    // 恢复后再失权也不再弹窗（单次运行上限 1 次）
    #expect(guide.observe(trusted: true, installed: true) == false)
    guide.dismiss()
    #expect(guide.observe(trusted: false, installed: false) == false)
    #expect(guide.state == .stalePermission)

    // 11b: 暂不授权静默边界（无论 trusted=false 还是 trusted=true&installed=false 均不自动弹窗）
    var deferred = PermissionGuide()
    #expect(deferred.observe(trusted: false, installed: false) == true)
    deferred.dismiss()
    #expect(!deferred.polling)
    #expect(deferred.observe(trusted: false, installed: false) == false)
    #expect(deferred.observe(trusted: true, installed: false) == false)
    #expect(deferred.state == .stalePermission)
    #expect(!deferred.polling)
    // 但用户主动点击授权（begin）仍可进入轮询
    deferred.begin()
    #expect(deferred.polling)
    #expect(deferred.state == .pollingWaiting(remainingSeconds: 120))
}
