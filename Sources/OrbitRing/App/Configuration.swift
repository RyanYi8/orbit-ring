import AppKit
import ServiceManagement
import OrbitCore
import UniformTypeIdentifiers

extension OrbitRing {
    func loadConfig() {
        guard !busy else { return }
        busy = true
        Task {
            defer { finishWrite() }
            do {
                let snapshot = try await store.load()
                storageError = ""
                do { try snapshot.config.preferences.hotKey.probe() }
                catch { hotKeyIssue = error.localizedDescription }
                apply(snapshot)
                if let backup = snapshot.backup {
                    let alert = NSAlert()
                    alert.messageText = "配置已损坏，已恢复默认空圆环"
                    alert.informativeText = "原件已备份至 \(backup.path)"
                    NSApp.activate()
                    alert.runModal()
                }
            } catch {
                storageError = "读取或恢复失败，已保护原文件：\(error.localizedDescription)"
                showSettings()
            }
            if permission, revision != nil, config.visibleSlots.allSatisfy({ $0 == nil }),
               !UserDefaults.standard.bool(forKey: "didIntroduce") {
                UserDefaults.standard.set(true, forKey: "didIntroduce")
                showSettings()
            }
        }
    }

    private func apply(_ snapshot: Snapshot) {
        input.cancel()
        revision = snapshot.revision
        config = snapshot.config
        let prefs = config.preferences
        selected = max(0, min(selected, prefs.slotCount - 1))
        input.slotCount = prefs.slotCount
        input.mode = prefs.mode
        input.binding = prefs.hotKey
        input.policy.excluded = prefs.excludedBundleIDs
        input.policy.pauseInFullScreen = prefs.pauseInFullScreen
        input.occupied = Set(config.visibleSlots.indices.filter { config.slots[$0] != nil })
        tiles = [:]
        iconDates.removeAll()
        for (i, slot) in config.visibleSlots.enumerated() {
            guard let slot else { continue }
            let icon = NSImage(systemSymbolName: slot.target.kind.symbol, accessibilityDescription: slot.name) ?? NSImage()
            tiles[i] = Tile(name: slot.name, kind: slot.target.kind.label, icon: icon, isSymbol: true, invalid: false)
        }
        refresh()
        checkPaths()
        watchTargets()
    }

    private func finishWrite(success: Bool = true) {
        busy = false
        if waitingToQuit {
            waitingToQuit = false
            NSApp.reply(toApplicationShouldTerminate: success)
        }
    }

    func edit(_ change: (inout Config) -> Void) {
        guard !busy, let revision else { hud.show("配置暂不可写，请稍后重试"); return }
        var next = config
        change(&next)
        guard next != config else { return }
        let newShortcut = next.preferences.hotKey != config.preferences.hotKey
        do {
            if newShortcut { try next.preferences.hotKey.probe() }
        } catch { hud.show(error.localizedDescription); return }
        busy = true
        Task {
            do {
                let snapshot = try await store.commit(next, revision: revision)
                if newShortcut { hotKeyIssue = "" }
                apply(snapshot)
                finishWrite()
            } catch {
                hud.show("未保存：\(error.localizedDescription)")
                finishWrite(success: false)
            }
        }
    }

    func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "OrbitRing.json"
        panel.message = "备份包含本地路径与网址，请妥善保管。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        Task {
            do {
                try await store.export(to: url)
                hud.show("备份已导出")
                finishWrite()
            } catch {
                hud.show("导出失败：\(error.localizedDescription)")
                finishWrite(success: false)
            }
        }
    }
    func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard let revision, panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        Task {
            do {
                let draft = try await store.validateImport(url)
                try draft.preferences.hotKey.probe()
                let slots = draft.visibleSlots.compactMap { $0 }
                var invalid = 0
                for item in slots where await LocalTargets().check(item.target) != nil { invalid += 1 }
                let alert = NSAlert()
                alert.messageText = "覆盖当前圆环与偏好设置？"
                alert.informativeText = "包含 \(slots.count) 个可见目标（另有 \(draft.hiddenConfiguredCount) 个隐藏目标），其中 \(invalid) 个暂不可用。不会更改权限或登录项。"
                alert.addButton(withTitle: "覆盖并导入")
                alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
                let confirmed = alert.runModal() == .alertFirstButtonReturn
                if confirmed { try draft.preferences.hotKey.probe() }
                if let snapshot = try await store.restore(draft, revision: revision, confirmed: confirmed, conflict: false) {
                    hotKeyIssue = ""
                    apply(snapshot)
                    hud.show("配置已导入")
                }
                finishWrite()
            } catch {
                hud.show("导入失败：\(error.localizedDescription)")
                finishWrite(success: false)
            }
        }
    }

    func assign(_ url: URL, to index: Int, expected: Target.Kind? = nil) {
        guard config.visibleSlots.indices.contains(index) else { return }
        let current = revision
        targetTask?.cancel()
        targetTask = Task {
            do {
                let slot = try await Task.detached { try LocalTargets.identify(url) }.value
                guard current == revision, !Task.isCancelled else { return }
                if let expected, slot.target.kind != expected { throw ActionError.wrongType }
                selected = index
                edit { $0.set(slot, at: index) }
            } catch { if !Task.isCancelled { hud.show("无法添加，请检查目标类型和访问权限") } }
        }
    }

    @objc func checkPaths() {
        pathCheck?.cancel()
        let slots = config.visibleSlots, version = revision
        pathCheck = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            for (i, slot) in slots.enumerated() {
                guard let slot, slot.target.kind != .url else { continue }
                let failure = await LocalTargets().check(slot.target)
                let modified = await LocalTargets.modified(slot.target)
                guard !Task.isCancelled, let self, revision == version else { return }
                guard let previous = tiles[i] else { continue }
                let icon: NSImage
                if failure == nil {
                    if modified != nil, iconDates[i] == modified, !previous.invalid { continue }
                    iconDates[i] = modified
                    icon = NSWorkspace.shared.icon(forFile: slot.target.value)
                    icon.size = NSSize(width: 64, height: 64)
                } else {
                    if previous.invalid { continue }
                    icon = previous.icon
                }
                tiles[i] = Tile(name: slot.name, kind: slot.target.kind.label, icon: icon,
                                isSymbol: failure != nil && previous.isSymbol, invalid: failure != nil)
                ring.refreshTiles(tiles)
            }
        }
    }
    func watchTargets() {
        stopWatching()
        guard settingsWindow != nil else { return }
        let paths = Set(config.visibleSlots.compactMap { item -> String? in
            guard let target = item?.target, target.kind != .url else { return nil }
            return (target.value as NSString).deletingLastPathComponent
        })
        for path in paths {
            let fd = open(path, O_EVTONLY | O_CLOEXEC)
            guard fd >= 0 else { continue }
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
            watcher.setEventHandler { [weak self] in self?.checkPaths() }
            watcher.setCancelHandler { close(fd) }
            watcher.resume()
            watchers.append(watcher)
        }
    }
    func stopWatching() {
        watchers.forEach { $0.cancel() }
        watchers.removeAll()
    }

    func execute(_ index: Int) {
        guard config.visibleSlots.indices.contains(index), let slot = config.slots[index], let version = revision else { return }
        let ticket = SlotTicket(index: index, item: slot, revision: version)
        Task {
            guard input.policy.active, ticket.matches(config, revision: revision), AXIsProcessTrusted() else { return }
            let service = LocalTargets()
            guard let failure = await ActionDispatch.run(slot, checker: service, executor: service), ticket.matches(config, revision: revision) else { return }
            checkPaths()
            hud.show("\(slot.name)：\(failure.rawValue)") { [weak self] in
                guard let self, ticket.matches(config, revision: revision) else { return }
                selected = index
                page = 0
                showSettings()
            }
        }
    }

    func record() {
        input.cancel()
        recording = true
        input.policy.recording = true
        recorder.start { [weak self] shortcut in
            self?.stopRecording()
            if let shortcut { self?.edit { $0.preferences.hotKey = shortcut } }
        }
    }
    func stopRecording() {
        recorder.stop()
        recording = false
        input.policy.recording = false
    }
    func setLogin(_ enabled: Bool) {
        Task {
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
            } catch { hud.show("登录项设置失败：\(error.localizedDescription)") }
            login = SMAppService.mainApp.status
        }
    }
}
