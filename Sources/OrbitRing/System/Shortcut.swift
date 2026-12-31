import AppKit
import Carbon.HIToolbox
import OrbitCore

extension HotKey {
    var displayName: String {
        let labels: [Modifier: String] = [.option: "⌥", .control: "⌃", .command: "⌘", .shift: "⇧"]
        if doubleTap, let mod = modifiers.first, let symbol = labels[mod] {
            return "双击 \(symbol)"
        }
        let names = [49: "Space", 36: "Return", 48: "Tab", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        let key = names[keyCode] ?? CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true)
            .flatMap { NSEvent(cgEvent: $0)?.charactersIgnoringModifiers?.uppercased() }
        return modifiers.compactMap { labels[$0] }.joined() + " " + (key?.isEmpty == false ? key ?? "" : "Key \(keyCode)")
    }

    @MainActor func probe() throws {
        guard valid else { throw ConfigError.invalid("请使用修饰键和非保留主键，或双击单个修饰键") }
        if doubleTap { return }
        let bits: [Modifier: Int] = [.command: cmdKey, .shift: shiftKey, .control: controlKey, .option: optionKey]
        let mask = modifiers.reduce(0) { $0 | (bits[$1] ?? 0) }
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]]
        else { throw ConfigError.invalid("系统快捷键检查失败") }
        if entries.contains(where: { ($0["kHISymbolicHotKeyEnabled"] as? Bool) == true &&
            $0["kHISymbolicHotKeyCode"] as? Int == keyCode && $0["kHISymbolicHotKeyModifiers"] as? Int == mask }) {
            throw ConfigError.conflict
        }
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(keyCode), UInt32(mask), EventHotKeyID(signature: 0x4F524254, id: 1),
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
        if result == eventHotKeyExistsErr { throw ConfigError.conflict }
        guard result == noErr, let ref, UnregisterEventHotKey(ref) == noErr else {
            throw ConfigError.invalid("无法完成快捷键检测（\(result)）")
        }
    }
}

@MainActor final class ShortcutRecorder {
    private var monitor: Any?
    func start(_ complete: @escaping @MainActor (HotKey?) -> Void) {
        stop()
        var candidate: HotKey?
        var taps = Dictionary(uniqueKeysWithValues: Modifier.allCases.map { ($0, ModifierDoubleTap()) })
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            if event.type == .flagsChanged {
                let raw = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                let flags = Set(Modifier.allCases.filter { raw.contains($0.flag) })
                let now = ProcessInfo.processInfo.systemUptime
                for mod in Modifier.allCases {
                    if taps[mod]?.flagsChanged(flags, now: now, target: mod, allowed: true, isOpen: false) == .begin {
                        self?.stop()
                        complete(.doubleTap(mod))
                        return nil
                    }
                }
                return nil
            }
            if event.keyCode == 53 { self?.stop(); complete(nil); return nil }
            if event.type == .keyDown && !event.isARepeat {
                for mod in Modifier.allCases { taps[mod]?.otherKeyPressed() }
                let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                candidate = HotKey(Int(event.keyCode), Modifier.allCases.filter { flags.contains($0.flag) })
            } else if event.type == .keyUp, candidate?.keyCode == Int(event.keyCode) {
                self?.stop()
                complete(candidate)
            }
            return nil
        }
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
