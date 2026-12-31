import Foundation
import Testing
import OrbitCore

private func sample() -> Config {
    var config = Config()
    config.set(Slot(name: "日历", target: .app("/System/Applications/Calendar.app")), at: 0)
    config.set(Slot(name: "项目", target: .folder("/example")), at: 2)
    config.set(Slot(name: "文件", target: .file("/example/test.txt")), at: 4)
    config.set(Slot(name: "链接", target: .url("https://example.org/")), at: 6)
    config.preferences.excludedBundleIDs = ["com.example.Editor"]
    return config
}

private func sandbox(_ body: (URL) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OrbitCoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    try await body(root)
}

@Test func roundTripAndSwap() throws {
    var config = sample()
    let saved = try config.encoded()
    #expect(try Config.decode(saved) == config)
    config.swap(0, 3)
    #expect(config.slots[3] == sample().slots[0])
    #expect(config.slots[0] == nil)
    config.swap(2, 4)
    #expect(config.slots[2] == sample().slots[4])
    config.set(nil, at: 3)
    config.set(nil, at: -1)
    #expect(config.slots.count == 8)
    #expect(config.slots[6] == sample().slots[6])
}

@Test func urlsAndPaths() throws {
    #expect(try Target.web("github.com") == .url("https://github.com"))
    #expect(try Target.web("http://localhost:8080/path?a=1") == .url("http://localhost:8080/path?a=1"))
    for text in ["file:///tmp/a", "http://", "//host", "https://user:pass@example.com", "ftp://a.b", "javascript:alert(1)", "https://a..b", "https://-bad.example", "https://example.org/?token=", "https://a:66000", "https://a/%q", "/local/path", "https://a\n"] {
        #expect(throws: ConfigError.self) { try Target.web(text, complete: false) }
    }
    for target in [Target.url("domain.com"), .app("/not/an/app"), .file("~/relative"), .file("//remote"), .folder("/abc/../def"), .file("/a\0b")] {
        var config = sample()
        config.set(Slot(name: "test", target: target), at: 0)
        #expect(throws: ConfigError.self) { try config.encoded() }
    }
}

@Test func invalidPreferencesAndNames() {
    var config = sample()
    for key in [HotKey(-1), HotKey(999), HotKey(53), HotKey(58), HotKey(49, []), HotKey(49, [.option, .option]), HotKey(12, [.command])] {
        config.preferences.hotKey = key
        #expect(throws: ConfigError.self) { try config.encoded() }
    }
    config = sample()
    for ids in [["com.x", "com.x"], [""], ["foo bar"], ["com..test"]] {
        config.preferences.excludedBundleIDs = ids
        #expect(throws: ConfigError.self) { try config.encoded() }
    }
    config = sample()
    for name in ["  ", "a\nb", String(repeating: "a", count: 257)] {
        config.set(Slot(name: name, target: .file("/a")), at: 0)
        #expect(throws: ConfigError.self) { try config.encoded() }
    }
}

@Test func strictStructure() throws {
    typealias Object = [String: Any]
    let raw = try #require(JSONSerialization.jsonObject(with: sample().encoded()) as? Object)
    func reject(_ key: String, _ value: Any?) throws {
        var bad = raw
        bad[key] = value
        let data = try JSONSerialization.data(withJSONObject: bad)
        #expect(throws: ConfigError.self) { try Config.decode(data) }
    }
    try reject("schemaVersion", true)
    try reject("schemaVersion", 2)
    try reject("extra", "unknown")
    try reject("slots", nil)
    for count in [0, 7, 9] { try reject("slots", Array(repeating: NSNull(), count: count)) }
    var slots = try #require(raw["slots"] as? [Any])
    for item in [["kind": "url", "name": "x", "url": "https://example.org", "path": "/a"],
                 ["kind": "shell", "name": "x", "path": "/a"], ["name": "x", "url": "https://example.org"]] {
        slots[0] = item
        try reject("slots", slots)
    }
    let prefs = try #require(raw["preferences"] as? Object)
    for (key, value) in [("pauseInFullScreen", 1 as Any), ("mode", "other" as Any), ("hotKey", ["keyCode": true] as Any), ("extra", "" as Any)] {
        var changed = prefs
        changed[key] = value
        try reject("preferences", changed)
    }
    #expect(throws: ConfigError.tooLarge) { try Config.decode(Data(count: Config.limit+1)) }
    #expect(throws: ConfigError.self) { try Config.decode(Data([0xff, 0])) }
}

@Test func persistAndRestore() async throws {
    try await sandbox { root in
        let store = ConfigStore(directory: root)
        let initial = try await store.load()
        #expect(initial.config == Config())
        let first = try await store.commit(sample(), revision: initial.revision)
        let backup = root.appendingPathComponent("export.json")
        try await store.export(to: backup)
        let candidate = try await store.validateImport(backup)
        #expect(candidate == sample())
        let second = try await store.commit(Config(), revision: first.revision)
        let canceled = try await store.restore(candidate, revision: second.revision, confirmed: false, conflict: false)
        #expect(canceled == nil)
        var conflicting = candidate
        conflicting.preferences.hotKey = HotKey(35, [.control])
        await #expect(throws: ConfigError.conflict) { try await store.restore(conflicting, revision: second.revision, confirmed: true, conflict: true) }
        await #expect(throws: ConfigError.stale) { try await store.commit(candidate, revision: 0) }
        let before = try await store.load()
        #expect(before == second)
        _ = try await store.restore(candidate, revision: second.revision, confirmed: true, conflict: false)
        let reload = try await ConfigStore(directory: root).load()
        #expect(reload.config == sample())
        await #expect(throws: ConfigError.protected) { try await store.export(to: root.appendingPathComponent("config.json")) }
    }
}

@Test func concurrentCommitsCannotOverwrite() async throws {
    try await sandbox { root in
        let store = ConfigStore(directory: root)
        _ = try await store.load()
        async let a = try? store.commit(sample(), revision: 0)
        async let b = try? store.commit(Config(), revision: 0)
        let saved = await [a, b].compactMap { $0 }
        #expect(saved.count == 1)
        let reload = try await ConfigStore(directory: root).load()
        #expect(reload.config == saved.first?.config)
    }
}

@Test func corruptedBytesArePreserved() async throws {
    try await sandbox { root in
        let file = root.appendingPathComponent("config.json")
        let bytes = Data("{\"schemaVersion\": 1,".utf8)
        try bytes.write(to: file)
        let healed = try await ConfigStore(directory: root).load()
        let original = try #require(healed.backup)
        #expect(try Data(contentsOf: original) == bytes)
        #expect(try Config.decode(Data(contentsOf: file)) == Config())
        let again = try await ConfigStore(directory: root).load()
        #expect(again.backup == nil)
    }
}

@Test func failedBackupKeepsOriginal() async throws {
    try await sandbox { root in
        let file = root.appendingPathComponent("config.json")
        let bytes = Data([0xff, 0, 12])
        try bytes.write(to: file)
        let store = ConfigStore(directory: root) { url in
            if url.lastPathComponent.hasPrefix("config.corrupt-") { throw ConfigError.protected }
        }
        await #expect(throws: ConfigError.protected) { try await store.load() }
        await #expect(throws: ConfigError.protected) { try await store.commit(Config(), revision: 0) }
        #expect(try Data(contentsOf: file) == bytes)
    }
}

@Test func futureVersionAndWriteFailure() async throws {
    try await sandbox { root in
        let file = root.appendingPathComponent("config.json")
        let future = Data("{\"schemaVersion\": 2}".utf8)
        try future.write(to: file)
        let store = ConfigStore(directory: root) { _ in throw ConfigError.protected }
        await #expect(throws: ConfigError.unsupported) { try await store.load() }
        #expect(try Data(contentsOf: file) == future)
        let previous = try sample().encoded()
        try previous.write(to: file)
        let snapshot = try await store.load()
        await #expect(throws: ConfigError.protected) { try await store.commit(Config(), revision: 0) }
        let invalid = root.appendingPathComponent("malformed.json")
        try Data("[1]".utf8).write(to: invalid)
        await #expect(throws: ConfigError.self) { try await store.validateImport(invalid) }
        let same = try await store.load()
        #expect(same == snapshot)
        #expect(try Data(contentsOf: file) == previous)
    }
}

private actor Spy: TargetChecking, ActionExecuting {
    var calls: [Target] = []
    let failure: ActionError?
    init(_ failure: ActionError? = nil) { self.failure = failure }
    func check(_ target: Target) async -> ActionError? { failure }
    func open(_ target: Target) async -> ActionError? { calls.append(target); return .failed }
}

@Test func dispatchNeverRetries() async {
    let spy = Spy(), missing = Spy(.missing)
    let slot = sample().slots[0]
    _ = await ActionDispatch.run(nil, checker: spy, executor: spy)
    let error = await ActionDispatch.run(slot, checker: missing, executor: spy)
    #expect(error == .missing)
    let calls = await spy.calls
    #expect(calls.isEmpty)
    for item in sample().slots.compactMap({ $0 }) {
        let failure = await ActionDispatch.run(item, checker: spy, executor: spy)
        #expect(failure == .failed)
    }
    let opened = await spy.calls
    #expect(opened == sample().slots.compactMap { $0?.target })
}
