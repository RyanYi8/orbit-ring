import AppKit
import OrbitCore
import ServiceManagement

@main @MainActor
final class OrbitRing: NSObject, NSApplicationDelegate, NSMenuDelegate, ObservableObject {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let input = InputTap()
    lazy var desktop = DesktopContext(input: input)
    let ring = RingPanel()
    @Published var guide = PermissionGuide(previouslyReady: UserDefaults.standard.bool(forKey: "hadWorkingTap"))
    var permission: Bool { guide.state == .authorizedReady }
    private var polling: Task<Void, Never>?
    @Published var issue = ""
    @Published var login = SMAppService.mainApp.status
    @Published var tiles = [Int: Tile]()
    @Published var config = Config()
    @Published var selected = 0
    @Published var page = 0
    @Published var recording = false
    @Published var busy = false
    @Published var storageError = ""
    let recorder = ShortcutRecorder()
    let hud = HUD()
    let store = ConfigStore(directory: URL.applicationSupportDirectory.appending(path: "OrbitRing", directoryHint: .isDirectory))
    var revision: Int?
    var hotKeyIssue = ""
    var settingsWindow: NSWindow?
    var guideWindow: NSWindow?
    var pathCheck: Task<Void, Never>?
    var targetTask: Task<Void, Never>?
    var watchers: [DispatchSourceFileSystemObject] = []
    var iconDates: [Int: Date] = [:]
    var waitingToQuit = false

    static func main() {
        let app = NSApplication.shared
        let delegate = OrbitRing()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        input.onOpen = { [weak self] in self?.checkPaths() }
        input.onFailure = { [weak self] in
            guard let self else { return }
            input.stop()
            checkPermission(tapFailed: true)
            desktop.refresh()
        }
        input.onChange = { [weak self] session, outcome in
            guard let self else { return }
            if let session {
                ring.show(session, tiles: tiles)
                return
            }
            if case .perform(let index) = outcome {
                execute(index)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                ring.confirm(index)
            } else {
                ring.close(immediate: !input.policy.active)
                if outcome == .configure { DispatchQueue.main.async { self.settings() } }
            }
        }
        desktop.refreshPermission = { [weak self] in self?.checkPermission() }
        setupMenus()
        desktop.start()
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(checkPaths), name: name, object: nil)
        }
        loadConfig()
    }

    func checkPermission(tapFailed: Bool = false) {
        let trusted = AXIsProcessTrusted()
        if !trusted && input.installed { input.stop() }
        let wasReady = permission
        let installed = trusted && !tapFailed && input.install()
        let present = guide.observe(trusted: trusted, installed: installed)
        input.policy.authorized = permission && revision != nil && hotKeyIssue.isEmpty
        if permission {
            stopPolling()
            if !wasReady { UserDefaults.standard.set(true, forKey: "hadWorkingTap") }
            issue = revision == nil ? "配置未就绪" : hotKeyIssue
        } else {
            issue = trusted ? "热键监听不可用，请检查辅助功能授权" : "缺少辅助功能权限，全局快捷键暂不可用"
        }
        updateStatus()
        if present && guideWindow == nil { showGuide() }
    }

    @objc func refresh() {
        if !hotKeyIssue.isEmpty {
            do { try config.preferences.hotKey.probe(); hotKeyIssue = "" }
            catch { hotKeyIssue = error.localizedDescription }
        }
        checkPermission()
        desktop.refresh()
        login = SMAppService.mainApp.status
    }
    func applicationDidBecomeActive(_ notification: Notification) { refresh(); checkPaths() }
    func applicationDidResignActive(_ notification: Notification) { stopRecording() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        waitingToQuit = busy
        return busy ? .terminateLater : .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        stopPolling()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopRecording()
        stopWatching()
        pathCheck?.cancel()
        targetTask?.cancel()
        desktop.stop()
        input.stop()
        NSStatusBar.system.removeStatusItem(status)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func updateStatus() {
        let paused = input.policy.paused
        let symbol = !issue.isEmpty ? "exclamationmark.circle.fill" : (paused ? "pause.circle" : "circle.circle.fill")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "OrbitRing")
        image?.isTemplate = true
        status.button?.image = image
        status.button?.alphaValue = paused && issue.isEmpty ? 0.45 : 1
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        let available = input.policy.authorized
        checkPermission()
        if available != input.policy.authorized { desktop.refresh() }
        menu.removeAllItems()
        let paused = input.policy.paused
        let state = !issue.isEmpty ? issue : (paused ? "已暂停唤起" : (input.policy.allowed ? "正常运行" : "当前应用已暂停或全屏状态未确定"))
        func add(_ title: String, _ action: Selector?, _ key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add(state, nil)
        if !permission { add("前往授权…", #selector(authorize)) }
        if !issue.isEmpty { add("刷新状态", #selector(refresh)) }
        add(paused ? "恢复唤起" : "暂停唤起", #selector(togglePause))
        menu.addItem(.separator())
        let prefs = menu.addItem(withTitle: "偏好设置…", action: #selector(settings), keyEquivalent: ",")
        prefs.keyEquivalentModifierMask = [.command, .option]
        prefs.target = self
        add("关于 OrbitRing", #selector(about))
        menu.addItem(withTitle: "退出 OrbitRing", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    @objc func about() {
        DispatchQueue.main.async {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        }
    }
    @objc func togglePause() {
        input.cancel()
        input.policy.paused.toggle()
        updateStatus()
    }
    @objc func authorize() {
        if permission { openAccessibility(); return }
        DispatchQueue.main.async {
            self.showGuide()
            self.refresh()
        }
    }
    private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
           NSWorkspace.shared.open(url) { return }
        hud.show("请打开系统设置 → 隐私与安全性 → 辅助功能")
    }
    func requestPermission() {
        guard guideWindow != nil, !permission else { return }
        if guide.polling { openAccessibility(); return }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openAccessibility()
        guard guideWindow != nil, !permission else { return }
        guide.begin()
        let start = ContinuousClock.now
        polling = Task { [weak self] in
            let deadline = start.advanced(by: .seconds(PermissionGuide.timeout))
            while !Task.isCancelled {
                let next = min(ContinuousClock.now.advanced(by: .seconds(1)), deadline)
                do { try await Task.sleep(until: next, clock: .continuous) }
                catch { return }
                guard let self, !Task.isCancelled, guide.polling else { return }
                checkPermission()
                if permission { desktop.refresh(); return }
                guide.tick(elapsedSeconds: Int(start.duration(to: .now).components.seconds))
                if !guide.polling { stopPolling(); return }
            }
        }
    }
    func stopPolling() {
        polling?.cancel()
        polling = nil
    }
    @objc func settings() {
        DispatchQueue.main.async { self.showSettings() }
    }
}
