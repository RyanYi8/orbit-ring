import SwiftUI
import OrbitCore

extension OrbitRing: NSWindowDelegate {
    func setupMenus() {
        let bar = NSMenu()
        let main = NSMenu()
        let prefs = main.addItem(withTitle: "偏好设置…", action: #selector(settings), keyEquivalent: ",")
        prefs.keyEquivalentModifierMask = [.command, .option]
        prefs.target = self
        main.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: "退出 OrbitRing", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        bar.addItem(withTitle: "OrbitRing", action: nil, keyEquivalent: "").submenu = main
        let edit = NSMenu(title: "编辑")
        for (name, action, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"),
                                    ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        bar.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = bar
    }
    private func present(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.collectionBehavior.insert(.moveToActiveSpace)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
    func showSettings() {
        guideWindow?.close()
        if settingsWindow == nil {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 920, height: 640),
                                  styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "OrbitRing 偏好设置"
            window.isReleasedWhenClosed = false
            window.contentMinSize = CGSize(width: 820, height: 580)
            let hosting = NSHostingView(rootView: SettingsView(model: self))
            hosting.sizingOptions = []
            window.contentView = hosting
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("OrbitRing.Settings.v2")
            if window.screen == nil { window.center() }
            settingsWindow = window
            watchTargets()
        }
        if let settingsWindow { present(settingsWindow) }
        refresh()
        checkPaths()
    }
    func showGuide() {
        if let guideWindow {
            present(guideWindow)
            return
        }
        let size = NSSize(width: 448, height: 390)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "欢迎使用 OrbitRing"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hosting = NSHostingView(rootView: Guide(model: self))
        hosting.sizingOptions = []
        window.contentView = hosting
        window.setContentSize(size)
        guideWindow = window
        window.center()
        present(window)
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            stopRecording()
            stopWatching()
            targetTask?.cancel()
            settingsWindow = nil
        } else if window === guideWindow {
            stopPolling()
            guide.dismiss()
            guideWindow = nil
        }
    }
    func windowDidResignKey(_ notification: Notification) { stopRecording() }
}

private struct Guide: View {
    @ObservedObject var model: OrbitRing
    var body: some View {
        VStack(spacing: 17) {
            switch model.guide.state {
            case .authorizedReady:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundStyle(.green)
                Text("授权已生效！").font(.title2.bold())
                Text(model.issue.isEmpty ? "现在即可按下快捷键体验 OrbitRing" : model.issue)
                Text(model.config.preferences.hotKey.displayName).font(.title.bold()).padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                Button("完成，开始使用") { model.guideWindow?.close() }.buttonStyle(.borderedProminent)
                Button("打开偏好设置") { model.settings() }
            case .pollingWaiting(let remaining):
                ProgressView()
                Text("等待系统授权中…").font(.title2.bold())
                Text("勾选 OrbitRing 后自动生效，无需刷新。\n剩余自动检测时间：\(remaining) 秒").monospacedDigit()
                Button("重新打开系统设置") { model.requestPermission() }
                Button("暂不授权") { model.guideWindow?.close() }.buttonStyle(.link)
            case .pollingTimeout:
                Text("尚未检测到授权生效").font(.title2.bold())
                Text("自动检测已停止。完成勾选后，可点击下方重新检测。")
                actions("重新检测并授权")
            case .firstTimeUnauthorized, .stalePermission:
                let stale = model.guide.state == .stalePermission
                Image(systemName: stale ? "exclamationmark.triangle.fill" : "circle.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(stale ? Color.orange : .blue)
                Text(stale ? "辅助功能权限已失效" : "需要「辅助功能」权限").font(.title2.bold())
                Text(privacy).fixedSize(horizontal: false, vertical: true)
                Text(stale ? "更新或重新签名可能使旧授权失效。请取消后重新勾选 OrbitRing，或移除后重新添加。" : "打开下方系统设置，在列表中勾选 OrbitRing。")
                    .fixedSize(horizontal: false, vertical: true)
                actions(stale ? "前往系统设置重新授权" : "前往系统设置授权")
            }
        }.multilineTextAlignment(.center).padding(26).frame(width: 448, height: 390)
    }
    private func actions(_ title: String) -> some View {
        VStack(spacing: 12) {
            Button(title) { model.requestPermission() }.buttonStyle(.borderedProminent)
            Button("稍后再说（暂不授权）") { model.guideWindow?.close() }
        }
    }
}
let privacy = "辅助功能仅用于识别全局热键、指针方向与确认操作、判断全屏和恢复目标窗口。全部在本机处理，不记录输入内容，不读取屏幕图像。可在系统设置 → 隐私与安全性 → 辅助功能中授权。"
