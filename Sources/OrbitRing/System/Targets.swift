import AppKit
import OrbitCore

extension Target.Kind {
    var label: String {
        switch self { case .app: "应用"; case .folder: "文件夹"; case .file: "文件"; case .url: "网页" }
    }
    var symbol: String {
        switch self { case .app: "app"; case .folder: "folder.fill"; case .file: "doc.fill"; case .url: "globe" }
    }
}

struct LocalTargets: TargetChecking, ActionExecuting {
    static func identify(_ url: URL) throws -> Slot {
        guard url.isFileURL else { throw ActionError.wrongType }
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isApplicationKey])
        let path = url.standardizedFileURL.path
        let target: Target
        if url.pathExtension.lowercased() == "app" {
            guard info.isApplication == true, let executable = Bundle(url: url)?.executablePath,
                  FileManager.default.isExecutableFile(atPath: executable) else { throw ActionError.wrongType }
            target = .app(path)
        } else if info.isDirectory == true { target = .folder(path) }
        else if info.isRegularFile == true { target = .file(path) }
        else { throw ActionError.wrongType }
        return Slot(name: FileManager.default.displayName(atPath: path), target: target)
    }

    static func modified(_ target: Target) async -> Date? {
        let url = URL(fileURLWithPath: target.value)
        return try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func check(_ target: Target) async -> ActionError? {
        if case .url(let text) = target { return (try? Target.web(text, complete: false)) == nil ? .wrongType : nil }
        do {
            let actual = try Self.identify(URL(fileURLWithPath: target.value))
            return actual.target.kind == target.kind ? nil : .wrongType
        } catch CocoaError.fileReadNoSuchFile { return .missing }
        catch let failure as ActionError { return failure }
        catch { return .inaccessible }
    }

    @MainActor func open(_ target: Target) async -> ActionError? {
        let workspace = NSWorkspace.shared
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            switch target {
            case .url(let text):
                guard let url = URL(string: text), workspace.open(url) else { return .failed }
            case .file(let path):
                guard workspace.open(URL(fileURLWithPath: path)) else { return .failed }
            case .folder(let path):
                guard let finder = workspace.urlForApplication(withBundleIdentifier: "com.apple.finder") else { return .failed }
                _ = try await workspace.open([URL(fileURLWithPath: path)], withApplicationAt: finder, configuration: config)
            case .app(let path):
                let url = URL(fileURLWithPath: path).standardizedFileURL
                if let running = workspace.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL == url }) {
                    if running.isHidden { running.unhide() }
                    let activated = running.activate(options: [])
                    let pid = running.processIdentifier
                    let result = await Task.detached { Self.restore(pid) }.value
                    if result == nil || !activated {
                        _ = try await workspace.openApplication(at: url, configuration: config)
                    } else if result == false { return .window }
                } else { _ = try await workspace.openApplication(at: url, configuration: config) }
            }
            return nil
        } catch { return .failed }
    }

    // nil asks LaunchServices to reopen an application without a usable window.
    private static func restore(_ pid: pid_t) -> Bool? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        let main: AXUIElement? = axValue(app, kAXMainWindowAttribute)
        let windows: [AXUIElement] = axValue(app, kAXWindowsAttribute) ?? []
        guard let window = main ?? windows.first(where: { (axValue($0, kAXSubroleAttribute) as String?) == kAXStandardWindowSubrole }) else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.2)
        if axValue(window, kAXMinimizedAttribute) == true {
            var writable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(window, kAXMinimizedAttribute as CFString, &writable) == .success,
                  writable.boolValue, AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success
            else { return false }
        }
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        return true
    }
}
