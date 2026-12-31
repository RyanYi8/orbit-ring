import AppKit

private final class RepairButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class HUD: NSObject {
    private let panel = FloatingPanel(size: CGSize(width: 410, height: 48))
    private let label = NSTextField(labelWithString: "")
    private let button = RepairButton()
    private var task: Task<Void, Never>?
    private var repair: (() -> Void)?
    override init() {
        super.init()
        let glass = NSVisualEffectView(frame: panel.contentView?.bounds ?? .zero)
        glass.material = .popover
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerRadius = 24
        glass.layer?.masksToBounds = true
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 1
        button.title = "去修复"
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(clicked)
        button.frame = CGRect(x: 317, y: 9, width: 82, height: 30)
        glass.addSubview(label)
        glass.addSubview(button)
        panel.contentView = glass
    }
    func show(_ text: String, repair: (() -> Void)? = nil) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        task?.cancel()
        self.repair = repair
        label.stringValue = text
        label.frame = CGRect(x: 19, y: 14, width: repair == nil ? 372 : 294, height: 20)
        button.isHidden = repair == nil
        panel.ignoresMouseEvents = repair == nil
        let visible = screen.visibleFrame
        panel.setFrameOrigin(CGPoint(x: visible.midX - 205, y: visible.maxY - 72))
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        task = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(2320))
                await NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.08
                    self?.panel.animator().alphaValue = 0
                }
                try Task.checkCancellation()
                self?.dismiss()
            } catch { return }
        }
    }
    private func dismiss() {
        task?.cancel()
        repair = nil
        panel.orderOut(nil)
    }
    @objc private func clicked() {
        let action = repair
        dismiss()
        action?()
    }
}
