import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers
import OrbitCore

struct SettingsView: View {
    @ObservedObject var model: OrbitRing
    private let pages = [("圆环配置", "circle.grid.3x3"), ("触发与通用", "keyboard"), ("防误触", "shield"), ("备份与权限", "externaldrive")]
    var body: some View {
        HStack(spacing: 0) {
            List(selection: $model.page) {
                ForEach(pages.indices, id: \.self) { i in
                    Label(pages[i].0, systemImage: pages[i].1).tag(i)
                }
            }.listStyle(.sidebar).frame(width: 196)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                Text(pages[model.page].0).font(.system(size: 18, weight: .bold))
                if !model.issue.isEmpty {
                    HStack {
                        Text(model.issue)
                        Spacer()
                        Button(model.permission ? "刷新状态" : "前往授权") {
                            if model.permission { model.refresh() } else { model.authorize() }
                        }
                    }.padding(10).background(.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                }
                if !model.storageError.isEmpty {
                    Text(model.storageError).foregroundStyle(.red)
                    Button("重试读取") { model.loadConfig() }
                }
                Group {
                    switch model.page {
                    case 0: ScrollView { SlotEditor(model: model).padding(3) }
                    case 1: general
                    case 2: prevention
                    default: backup
                    }
                }.disabled(model.busy || !model.storageError.isEmpty)
                Spacer(minLength: 0)
            }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.onChange(of: model.page) { model.stopRecording() }
    }

    @ViewBuilder private var general: some View {
        let preferences = model.config.preferences
        HStack {
            Text("全局快捷键")
            Button(model.recording ? "请按组合键或双击修饰键，Esc 取消" : preferences.hotKey.displayName) {
                if model.recording { model.stopRecording() } else { model.record() }
            }.monospacedDigit()
        }
        Picker("触发模式", selection: Binding(get: { preferences.mode }, set: { value in
            model.edit { $0.preferences.mode = value }
        })) {
            Text("弹出后常驻，点击项目或外部关闭").tag(Mode.click)
            Text("按住热键，滑动后松开触发").tag(Mode.hold)
        }.pickerStyle(.radioGroup)
        Divider()
        Toggle("登录 macOS 时自动启动", isOn: Binding(get: { model.login == .enabled }, set: { enabled in model.setLogin(enabled) }))
        if model.login == .requiresApproval {
            Button("需要系统批准，打开登录项设置") { SMAppService.openSystemSettingsLoginItems() }
            Button("取消注册") { model.setLogin(false) }
        } else if model.login == .notFound { Text("系统未找到登录项，请检查应用安装位置与签名。") }
    }
    @ViewBuilder private var prevention: some View {
        Toggle("全屏应用时暂停唤起", isOn: Binding(get: { model.config.preferences.pauseInFullScreen }, set: { value in
            model.edit { $0.preferences.pauseInFullScreen = value }
        }))
        Text("排除应用").font(.headline)
        Text("以下应用位于前台时，快捷键将原样透传。").foregroundStyle(.secondary)
        List(model.config.preferences.excludedBundleIDs, id: \.self) { id in
            HStack {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22)
                    Text(FileManager.default.displayName(atPath: url.path)).help(id)
                } else { Text(id) }
                Spacer()
                Button("移除") { model.edit { $0.preferences.excludedBundleIDs.removeAll { $0 == id } } }
            }
        }
        Button("添加排除应用…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.applicationBundle]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard let id = Bundle(url: url)?.bundleIdentifier else { model.hud.show("应用没有有效 Bundle ID"); return }
            if !model.config.preferences.excludedBundleIDs.contains(id) { model.edit { $0.preferences.excludedBundleIDs.append(id) } }
        }
    }
    @ViewBuilder private var backup: some View {
        Text("本地配置").font(.headline)
        HStack {
            Button("导出 JSON…") { model.exportFile() }
            Button("导入 JSON…") { model.importFile() }
        }
        Text("包含目标路径、网址和偏好。请勿保存含密码或令牌的网址。").foregroundStyle(.secondary)
        Divider()
        Text(model.permission ? "辅助功能已授权" : "尚未授权辅助功能").font(.headline)
        Text(privacy).fixedSize(horizontal: false, vertical: true)
        HStack {
            Button(model.permission ? "前往系统设置" : "前往授权") { model.authorize() }
            Button("刷新状态") { model.refresh() }
        }
    }
}

private struct SlotEditor: View {
    @ObservedObject var model: OrbitRing
    @State private var name = ""
    @State private var address = ""
    @State private var editingURL = false
    private var index: Int { model.selected }
    private var slot: Slot? { model.config.slots[index] }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Text("圆盘个数").font(.headline)
                Picker("槽位数量", selection: Binding(get: { model.config.preferences.slotCount }, set: { count in
                    model.edit { $0.preferences.slotCount = count }
                })) {
                    ForEach(Geometry.minSlots...Geometry.maxSlots, id: \.self) { Text("\($0) 个").tag($0) }
                }.labelsHidden().pickerStyle(.segmented).controlSize(.large).frame(maxWidth: 360)
            }
            if model.config.hiddenConfiguredCount > 0 {
                Text("已隐藏 \(model.config.hiddenConfiguredCount) 个已配置槽位，增加数量后可恢复")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .center, spacing: 28) {
                ZStack {
                    Circle().fill(.quaternary.opacity(0.22)).frame(width: 344, height: 344)
                    Circle().stroke(.secondary.opacity(0.28), lineWidth: 1.5).frame(width: 256, height: 256)
                    Circle().fill(.background.opacity(0.75)).frame(width: 96, height: 96)
                        .overlay { Circle().stroke(.secondary.opacity(0.2), lineWidth: 1) }
                    ForEach(model.config.visibleSlots.indices, id: \.self) { i in
                        let p = Geometry.position(i, center: Point(x: 184, y: 184), count: model.config.preferences.slotCount, distance: 128)
                        SlotButton(model: model, index: i).position(x: p.x, y: 368 - p.y)
                    }
                    VStack(spacing: 2) {
                        Text("槽位 \(index + 1)").font(.headline)
                        Text(slot?.name ?? "空").font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 78)
                    }
                }.frame(width: 368, height: 368)
                VStack(alignment: .leading, spacing: 14) {
                    Text("槽位 \(index + 1) · \(slot?.target.kind.label ?? "空槽位")").font(.title3.bold())
                    if model.tiles[index]?.invalid == true { Label("路径失效", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    if let slot {
                        Text(slot.target.value).font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).help(slot.target.value)
                        TextField("显示名称", text: $name).textFieldStyle(.roundedBorder).controlSize(.large).onSubmit { saveName() }
                        if name != slot.name { Button("保存名称") { saveName() }.controlSize(.large) }
                    }
                    HStack(spacing: 10) {
                        Menu(slot == nil ? "＋ 添加目标" : "更换目标") {
                            ForEach(Target.Kind.allCases, id: \.self) { kind in
                                Button(kind.label) { choose(kind) }
                            }
                        }.controlSize(.large).fixedSize()
                        if slot != nil {
                            Button("清空槽位", role: .destructive) { model.edit { $0.set(nil, at: index) } }
                                .controlSize(.large)
                        }
                    }
                    if editingURL {
                        TextField("example.org", text: $address).textFieldStyle(.roundedBorder).controlSize(.large).onSubmit { saveURL() }
                        Button("保存网址") { saveURL() }.controlSize(.large).buttonStyle(.borderedProminent)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(model.tiles.isEmpty ? "拖入常用应用或点击添加，打造你的专属圆环。" : "提示：直接拖动任意两个槽位即可交换位置，或从 Finder 拖入应用/文件夹/文件到对应槽位。")
                .foregroundStyle(.secondary)
        }.onChange(of: index, initial: true) { reset() }.onChange(of: slot) { reset() }
    }
    private func reset() {
        name = slot?.name ?? ""
        editingURL = slot?.target.kind == .url
        address = editingURL ? slot?.target.value ?? "" : ""
    }
    private func saveName() {
        guard var item = slot else { return }
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        model.edit { $0.set(item, at: index) }
    }
    private func saveURL() {
        do {
            let target = try Target.web(address)
            let title = slot?.target.kind == .url && !name.isEmpty ? name : URL(string: target.value)?.host ?? target.value
            model.edit { $0.set(Slot(name: title, target: target), at: index) }
        } catch { model.hud.show(error.localizedDescription) }
    }
    private func choose(_ kind: Target.Kind) {
        if kind == .url { editingURL = true; return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = kind == .folder
        panel.canChooseFiles = kind != .folder
        if kind == .app { panel.allowedContentTypes = [.applicationBundle] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.assign(url, to: index, expected: kind)
    }
}

private struct SlotButton: View {
    @ObservedObject var model: OrbitRing
    let index: Int
    @State private var targeted = false
    private let slotType = "local.orbitring.slot-index"
    var body: some View {
        let isSelected = model.selected == index
        Button { model.selected = index } label: {
            VStack(spacing: 4) {
                if let tile = model.tiles[index] {
                    Image(nsImage: tile.icon).resizable().scaledToFit().frame(width: 44, height: 44)
                } else {
                    Image(systemName: "plus.circle.dashed").font(.system(size: 30)).foregroundStyle(.secondary).frame(height: 44)
                }
                Text(model.tiles[index]?.name ?? "槽位 \(index + 1)")
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(model.tiles[index]?.invalid == true ? Color.red : (isSelected ? .primary : .secondary))
            }
            .padding(.horizontal, 4)
            .frame(width: 78, height: 78)
            .background(isSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [5]))
                } else if isSelected {
                    RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor, lineWidth: 2)
                } else {
                    RoundedRectangle(cornerRadius: 14).stroke(Color.secondary.opacity(0.22), lineWidth: 1)
                }
            }
        }.buttonStyle(.plain).help(model.tiles[index]?.name ?? "点击配置或拖入目标")
        .onDrag {
            let provider = NSItemProvider()
            let source = index
            provider.registerDataRepresentation(forTypeIdentifier: slotType, visibility: .ownProcess) { completion in
                completion(Data([UInt8(source)]), nil)
                return nil
            }
            return provider
        }.onDrop(of: [slotType, UTType.fileURL.identifier], isTargeted: $targeted) { providers in
            guard providers.count == 1, let provider = providers.first else { model.hud.show("请一次拖入一个目标"); return false }
            let internalDrag = provider.hasItemConformingToTypeIdentifier(slotType)
            let current = model.revision
            provider.loadDataRepresentation(forTypeIdentifier: internalDrag ? slotType : UTType.fileURL.identifier) { data, _ in
                Task { @MainActor in
                    guard let data, model.revision == current, model.settingsWindow != nil,
                          model.config.visibleSlots.indices.contains(index) else { return }
                    if internalDrag, data.count == 1, let source = data.first, model.config.visibleSlots.indices.contains(Int(source)) {
                        model.edit { $0.swap(Int(source), index) }
                        model.selected = index
                    } else if !internalDrag, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                        model.assign(url, to: index)
                    } else { model.hud.show("无法识别拖入的目标") }
                }
            }
            return true
        }
    }
}
