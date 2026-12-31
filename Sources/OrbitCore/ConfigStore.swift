import Foundation

public struct Snapshot: Sendable, Equatable {
    public let config: Config
    public let revision: Int
    public let backup: URL?
}

public actor ConfigStore {
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("config.json") }
    private var current: Snapshot?
    private let beforeWrite: @Sendable (URL) throws -> Void

    public init(directory: URL, beforeWrite: @escaping @Sendable (URL) throws -> Void = { _ in }) {
        self.directory = directory
        self.beforeWrite = beforeWrite
    }
    private func read(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw ConfigError.protected }
        guard (info.fileSize ?? 0) <= Config.limit else { throw ConfigError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: Config.limit + 1) ?? Data()
    }
    private func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".orbit-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw ConfigError.protected }
        defer { if fm.fileExists(atPath: tmp.path) { try? fm.removeItem(at: tmp) } }
        let handle = try FileHandle(forWritingTo: tmp)
        do { try handle.write(contentsOf: data); try handle.close() }
        catch { try? handle.close(); throw error }
        try beforeWrite(url)
        if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: tmp, options: .usingNewMetadataOnly) }
        else { try fm.moveItem(at: tmp, to: url) }
    }
    public func load() throws -> Snapshot {
        if let current { return current }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var config = Config()
        var backup: URL?
        do {
            let data = try read(file)
            do { config = try Config.decode(data) }
            catch ConfigError.invalid {
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                let copy = directory.appendingPathComponent("config.corrupt-\(stamp)-\(UUID().uuidString).json")
                try write(data, to: copy)
                guard try read(copy) == data else { throw ConfigError.protected }
                try write(config.encoded(), to: file)
                backup = copy
            }
        } catch CocoaError.fileReadNoSuchFile where !fm.fileExists(atPath: file.path) {
            // No previous configuration. Never convert unreadable files to empty ones.
        }
        let snapshot = Snapshot(config: config, revision: 0, backup: backup)
        current = snapshot
        return snapshot
    }
    public func commit(_ config: Config, revision: Int) throws -> Snapshot {
        guard let current else { throw ConfigError.protected }
        guard current.revision == revision else { throw ConfigError.stale }
        try write(config.encoded(), to: file)
        let next = Snapshot(config: config, revision: revision + 1, backup: nil)
        self.current = next
        return next
    }
    public func validateImport(_ url: URL) throws -> Config { try Config.decode(read(url)) }
    public func restore(_ config: Config, revision: Int, confirmed: Bool, conflict: Bool) throws -> Snapshot? {
        guard confirmed else { return nil }
        guard !conflict else { throw ConfigError.conflict }
        return try commit(config, revision: revision)
    }
    public func export(to url: URL) throws {
        guard let current, url.resolvingSymlinksInPath().standardizedFileURL != file.resolvingSymlinksInPath().standardizedFileURL
        else { throw ConfigError.protected }
        try write(current.config.encoded(), to: url)
    }
}
