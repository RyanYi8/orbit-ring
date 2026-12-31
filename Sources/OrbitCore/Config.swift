import Foundation

public enum ConfigError: LocalizedError, Equatable, Sendable {
    case invalid(String), unsupported, tooLarge, stale, protected, conflict
    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): "配置无效：\(reason)"
        case .unsupported: "不支持此配置版本，原文件保持不变"
        case .tooLarge: "配置不能超过 1 MiB"
        case .stale: "配置已更改，请重新操作"
        case .protected: "无法安全写入，请检查备份、目录及权限后重试"
        case .conflict: "快捷键已被占用，请选择其他组合"
        }
    }
}

public enum Target: Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case app, folder, file, url }
    case app(String), folder(String), file(String), url(String)
    public var kind: Kind {
        switch self { case .app: .app; case .file: .file; case .folder: .folder; case .url: .url }
    }
    public var value: String {
        switch self { case .app(let v), .file(let v), .folder(let v), .url(let v): v }
    }
    public static func web(_ input: String, complete: Bool = true) throws -> Target {
        let raw = complete ? input.trimmingCharacters(in: .whitespacesAndNewlines) : input
        let text = complete && !raw.contains("://") ? "https://" + raw : raw
        guard !text.contains("\\"), !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let parts = URLComponents(string: text, encodingInvalidCharacters: false),
              ["http", "https"].contains(parts.scheme?.lowercased()),
              let host = parts.host, !host.isEmpty, host.utf8.count <= 253,
              parts.user == nil, parts.password == nil, (1...65535).contains(parts.port ?? 443),
              let url = parts.url, url.host != nil else { throw ConfigError.invalid("仅支持有效的 HTTP(S) 网址") }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if !host.hasPrefix("[") && !labels.allSatisfy({ label in
            (1...63).contains(label.utf8.count) && !label.hasPrefix("-") && !label.hasSuffix("-") &&
            label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }) { throw ConfigError.invalid("网址主机名无效") }
        let sensitive: Set<String> = ["token", "access_token", "api_key", "password", "secret"]
        if parts.queryItems?.contains(where: { sensitive.contains($0.name.lowercased()) }) == true {
            throw ConfigError.invalid("请移除网址中的敏感参数")
        }
        return .url(text)
    }
}

public struct Slot: Codable, Sendable, Equatable {
    public var name: String
    public var target: Target
    public init(name: String, target: Target) { self.name = name; self.target = target }
    private enum Key: String, CodingKey { case name, kind, path, url }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        name = try c.decode(String.self, forKey: .name)
        switch try c.decode(Target.Kind.self, forKey: .kind) {
        case .app: target = .app(try c.decode(String.self, forKey: .path))
        case .folder: target = .folder(try c.decode(String.self, forKey: .path))
        case .file: target = .file(try c.decode(String.self, forKey: .path))
        case .url: target = .url(try c.decode(String.self, forKey: .url))
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(name, forKey: .name)
        try c.encode(target.kind, forKey: .kind)
        try c.encode(target.value, forKey: target.kind == .url ? .url : .path)
    }
}

public struct Preferences: Codable, Sendable, Equatable {
    public var hotKey = HotKey()
    public var mode = Mode.click
    public var pauseInFullScreen = true
    public var excludedBundleIDs: [String] = []
    public var slotCount = Geometry.maxSlots

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hotKey = try c.decode(HotKey.self, forKey: .hotKey)
        mode = try c.decode(Mode.self, forKey: .mode)
        pauseInFullScreen = try c.decode(Bool.self, forKey: .pauseInFullScreen)
        excludedBundleIDs = try c.decode([String].self, forKey: .excludedBundleIDs)
        if c.contains(.slotCount) { slotCount = try c.decode(Int.self, forKey: .slotCount) }
    }
}

public struct Config: Codable, Equatable, Sendable {
    public private(set) var schemaVersion = 1
    public var preferences = Preferences()
    public private(set) var slots = [Slot?](repeating: nil, count: Geometry.maxSlots)
    public var visibleSlots: ArraySlice<Slot?> { slots.prefix(Geometry.slotCount(preferences.slotCount)) }
    public var hiddenConfiguredCount: Int { slots.dropFirst(visibleSlots.count).count { $0 != nil } }
    public init() {}
    public mutating func set(_ slot: Slot?, at index: Int) {
        guard slots.indices.contains(index) else { return }
        slots[index] = slot
    }
    public mutating func swap(_ a: Int, _ b: Int) {
        guard slots.indices.contains(a), slots.indices.contains(b) else { return }
        slots.swapAt(a, b)
    }
    public static let limit = 1 << 20
    public func validated() throws -> Config {
        guard schemaVersion == 1 else { throw ConfigError.unsupported }
        guard (Geometry.minSlots...Geometry.maxSlots).contains(preferences.slotCount) else {
            throw ConfigError.invalid("可见槽位数必须为 3–8")
        }
        guard slots.count == Geometry.maxSlots else { throw ConfigError.invalid("必须恰好有 8 个槽位") }
        guard preferences.hotKey.valid else { throw ConfigError.invalid("热键需要有效的主键和修饰键") }
        let ids = preferences.excludedBundleIDs
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-.")
        guard Set(ids).count == ids.count, ids.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains)
            && !$0.contains("..") && !$0.hasPrefix(".") && !$0.hasSuffix(".") }) else {
            throw ConfigError.invalid("排除名单有重复或非法 Bundle ID")
        }
        for (i, item) in slots.enumerated() {
            guard let item else { continue }
            let value = item.target.value
            guard !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, item.name.count <= 256,
                  item.name.rangeOfCharacter(from: .controlCharacters) == nil else { throw ConfigError.invalid("槽位 \(i+1) 名称") }
            if item.target.kind == .url {
                guard (try? Target.web(value, complete: false)) != nil else { throw ConfigError.invalid("槽位 \(i+1) 网址") }
            } else {
                guard value.hasPrefix("/"), !value.hasPrefix("//"), !value.contains("\0"),
                      !value.split(separator: "/").contains(".."), item.target.kind != .app || value.lowercased().hasSuffix(".app")
                else { throw ConfigError.invalid("槽位 \(i+1) 路径") }
            }
        }
        return self
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(validated())
        guard data.count <= Self.limit else { throw ConfigError.tooLarge }
        return data
    }
    public static func decode(_ data: Data) throws -> Config {
        guard data.count <= limit else { throw ConfigError.tooLarge }
        typealias Object = [String: Any]
        guard String(data: data, encoding: .utf8) != nil,
              let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              let number = root["schemaVersion"] as? NSNumber, ["i", "q", "s"].contains(String(cString: number.objCType))
        else { throw ConfigError.invalid("UTF-8 JSON 或 schemaVersion") }
        guard number.intValue == 1 else { throw ConfigError.unsupported }
        guard Set(root.keys) == ["schemaVersion", "preferences", "slots"],
              let prefs = root["preferences"] as? Object,
              Set(prefs.keys).subtracting(["slotCount"]) == ["hotKey", "mode", "pauseInFullScreen", "excludedBundleIDs"],
              let hotKey = prefs["hotKey"] as? Object,
              Set(hotKey.keys).subtracting(["doubleTap"]) == ["keyCode", "modifiers"],
              let raw = root["slots"] as? [Any] else { throw ConfigError.invalid("缺少字段或存在未知字段") }
        if let rawDoubleTap = hotKey["doubleTap"] {
            guard let flag = rawDoubleTap as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID()
            else { throw ConfigError.invalid("doubleTap 必须为布尔值") }
        }
        // JSONDecoder accepts integral floats; reject those and CFBoolean before decoding.
        if let rawCount = prefs["slotCount"] {
            guard let count = rawCount as? NSNumber, ["i", "q", "s"].contains(String(cString: count.objCType))
            else { throw ConfigError.invalid("槽位数量必须为整数") }
        }
        for (i, value) in raw.enumerated() where !(value is NSNull) {
            guard let slot = value as? Object,
                  Set(slot.keys) == ["kind", "name", (slot["kind"] as? String) == "url" ? "url" : "path"]
            else { throw ConfigError.invalid("槽位 \(i+1) 字段") }
        }
        guard let config = try? JSONDecoder().decode(Self.self, from: data) else { throw ConfigError.invalid("字段类型或枚举值错误") }
        return try config.validated()
    }
}
