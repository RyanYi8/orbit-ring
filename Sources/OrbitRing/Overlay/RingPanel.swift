import AppKit
import OrbitCore

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(size: NSSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }
}

struct Tile {
    let name: String
    let kind: String
    let icon: NSImage
    let isSymbol: Bool
    let invalid: Bool
}

@MainActor final class RingPanel {
    private let window = FloatingPanel(size: CGSize(width: Geometry.canvas, height: Geometry.canvas))
    private let view = RingView(frame: CGRect(x: 0, y: 0, width: Geometry.canvas, height: Geometry.canvas))
    private var hide: Task<Void, Never>?
    private var presentation = Presentation()
    init() { window.contentView = view }

    func show(_ session: RingSession, tiles: [Int: Tile]) {
        let c = session.placement.center
        let opening = !presentation.visible
        if opening {
            presentation.update(visible: true)
            hide?.cancel()
            window.setFrameOrigin(CGPoint(x: c.x - Geometry.canvas / 2, y: c.y - Geometry.canvas / 2))
            view.prepare(tiles, count: session.slotCount)
        }
        view.select(session.selection, animate: !opening)
        if opening {
            window.orderFrontRegardless()
            view.fade(opening: true)
        }
    }

    func refreshTiles(_ tiles: [Int: Tile]) {
        guard presentation.visible else { return }
        view.update(tiles)
    }

    func confirm(_ index: Int) {
        guard presentation.visible else { return }
        let token = presentation.update(visible: false)
        hide?.cancel()
        let reduced = view.reduced
        view.confirm(index, reduced: reduced)
        hide = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(reduced ? 140 : 165))
                guard let self, presentation.matches(token, visible: false) else { return }
                view.fade(opening: false, confirming: true)
                try await Task.sleep(for: .milliseconds(reduced ? 80 : 75))
                guard presentation.matches(token, visible: false) else { return }
                window.orderOut(nil)
            } catch { return }
        }
    }

    func close(immediate: Bool = false) {
        guard presentation.visible || immediate else { return }
        let token = presentation.update(visible: false)
        hide?.cancel()
        if immediate { window.orderOut(nil); return }
        view.fade(opening: false)
        hide = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard let self, presentation.matches(token, visible: false) else { return }
            window.orderOut(nil)
        }
    }
}

private final class RingView: NSView {
    private let middle = CGPoint(x: Geometry.canvas / 2, y: Geometry.canvas / 2)
    private let iconSize: CGFloat = 52
    private var tiles = [Int: Tile]()
    private let glass = NSVisualEffectView(frame: CGRect(
        x: Geometry.canvas / 2 - Geometry.radius,
        y: Geometry.canvas / 2 - Geometry.radius,
        width: Geometry.radius * 2,
        height: Geometry.radius * 2
    ))
    private let disk = CALayer()
    private let headline = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private var sectors = [CAShapeLayer]()
    private var arcs = [CAShapeLayer]()
    private var icons = [CALayer]()
    private var names = [CATextLayer]()
    private var badges = [CATextLayer]()
    private var selected: Selection = .center
    private let canvas = NSView()
    private var ripple: CAShapeLayer?
    private var confirming = false
    var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        glass.material = .popover
        glass.state = .active
        glass.blendingMode = .behindWindow
        glass.wantsLayer = true
        glass.layer?.cornerRadius = Geometry.radius
        glass.layer?.masksToBounds = true
        glass.layer?.borderWidth = 1.25
        addSubview(glass)
        canvas.frame = bounds
        canvas.wantsLayer = true
        addSubview(canvas)
        setupCenter()
    }
    private func rebuild(_ count: Int) {
        guard let root = canvas.layer, icons.count != count else { return }
        for i in icons.indices {
            for item in [sectors[i], arcs[i], icons[i], names[i], badges[i]] { item.removeFromSuperlayer() }
        }
        sectors.removeAll(); arcs.removeAll(); icons.removeAll(); names.removeAll(); badges.removeAll()
        let half = Double.pi / Double(count)
        let labelFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        for i in 0..<count {
            let angle = Double.pi / 2 - Double(i) * 2 * half
            let start = angle - half, end = angle + half
            let wedge = CGMutablePath()
            wedge.addArc(center: middle, radius: Geometry.radius - 1, startAngle: start, endAngle: end, clockwise: false)
            wedge.addArc(center: middle, radius: Geometry.dead, startAngle: end, endAngle: start, clockwise: true)
            wedge.closeSubpath()
            let arc = CGMutablePath()
            arc.addArc(center: middle, radius: Geometry.radius - 2.5, startAngle: start, endAngle: end, clockwise: false)
            let fill = CAShapeLayer(), line = CAShapeLayer()
            fill.path = wedge
            fill.lineWidth = 0.75
            line.path = arc
            line.fillColor = nil
            line.lineWidth = 4.5
            let center = Geometry.position(i, center: Point(middle), count: count).cg
            let icon = CALayer()
            icon.position = CGPoint(x: center.x, y: center.y + 8)
            icon.bounds.size = CGSize(width: iconSize, height: iconSize)
            icon.contentsGravity = .resizeAspect
            let name = CATextLayer()
            name.frame = CGRect(x: center.x - 42, y: center.y - 34, width: 84, height: 15)
            name.font = labelFont
            name.fontSize = 11.5
            name.alignmentMode = .center
            name.truncationMode = .end
            name.isWrapped = false
            let badge = CATextLayer()
            badge.frame = CGRect(x: icon.position.x + 12, y: icon.position.y - 26, width: 18, height: 18)
            badge.string = "!"
            badge.font = NSFont.boldSystemFont(ofSize: 13)
            badge.fontSize = 13
            badge.alignmentMode = .center
            badge.foregroundColor = NSColor.white.cgColor
            badge.backgroundColor = NSColor.systemRed.cgColor
            badge.cornerRadius = 9
            for item in [fill, line, icon, name, badge] { root.insertSublayer(item, below: disk) }
            sectors.append(fill); arcs.append(line); icons.append(icon); names.append(name); badges.append(badge)
        }
    }
    private func setupCenter() {
        disk.frame = CGRect(
            x: middle.x - Geometry.dead,
            y: middle.y - Geometry.dead,
            width: Geometry.dead * 2,
            height: Geometry.dead * 2
        )
        disk.cornerRadius = Geometry.dead
        canvas.layer?.addSublayer(disk)
        let labelWidth = Geometry.dead * 2 - 18
        for (label, y, font, height) in [
            (headline, middle.y + 2, NSFont.systemFont(ofSize: 15, weight: .semibold), 21.0),
            (detail, middle.y - 19, NSFont.systemFont(ofSize: 12, weight: .medium), 17.0)
        ] {
            label.frame = NSRect(x: middle.x - labelWidth / 2, y: y, width: labelWidth, height: height)
            label.alignment = .center
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.font = font
            addSubview(label)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refresh() }
    @objc private func refresh() {
        guard !sectors.isEmpty, !confirming else { return }
        update(tiles)
    }
    func update(_ tiles: [Int: Tile]) {
        prepare(tiles, count: icons.count, opening: false)
        select(selected, animate: false)
    }
    func prepare(_ tiles: [Int: Tile], count: Int, opening: Bool = true) {
        self.tiles = tiles
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if opening {
            confirming = false
            layer?.removeAnimation(forKey: "visibility")
            ripple?.removeFromSuperlayer()
            ripple = nil
            disk.borderWidth = 0
            disk.shadowOpacity = 0
            headline.textColor = .labelColor
            rebuild(count)
            for i in icons.indices {
                for item in [sectors[i], arcs[i], icons[i], names[i], badges[i]] {
                    item.removeAllAnimations()
                    item.opacity = 1
                    item.transform = CATransform3DIdentity
                }
                arcs[i].lineWidth = 4.5
            }
        }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let workspace = NSWorkspace.shared
        let base = NSColor(white: dark ? 0.12 : 0.97, alpha: workspace.accessibilityDisplayShouldReduceTransparency ? 1 : 0.34)
        glass.layer?.backgroundColor = base.cgColor
        glass.layer?.borderColor = NSColor.white.withAlphaComponent(dark ? 0.18 : 0.72).cgColor
        disk.backgroundColor = NSColor(white: dark ? 0.095 : 1, alpha: 0.92).cgColor
        layer?.shadowPath = CGPath(ellipseIn: glass.frame, transform: nil)
        layer?.shadowRadius = 11
        layer?.shadowOpacity = dark ? 0.58 : 0.24
        let foreground = (dark ? NSColor.white : NSColor.black).cgColor
        let nameColor = (dark ? NSColor.white.withAlphaComponent(0.92) : NSColor.black.withAlphaComponent(0.86)).cgColor
        let empty = NSImage(systemSymbolName: "circle.dashed", accessibilityDescription: nil)
        for i in icons.indices {
            let tile = tiles[i]
            sectors[i].strokeColor = NSColor(white: dark ? 1 : 0, alpha: workspace.accessibilityDisplayShouldIncreaseContrast ? 0.42 : 0.09).cgColor
            let icon = icons[i]
            let scale = window?.backingScaleFactor ?? 2
            icon.contentsScale = scale
            names[i].contentsScale = scale
            badges[i].contentsScale = scale
            if let tile, !tile.isSymbol {
                icon.mask = nil
                icon.backgroundColor = nil
                icon.contents = tile.icon
            } else {
                // A layer does not tint template images. Use just the symbol's alpha.
                let mask = icon.mask ?? CALayer()
                mask.frame = tile == nil ? icon.bounds.insetBy(dx: 8, dy: 8) : icon.bounds
                mask.contentsScale = scale
                mask.contentsGravity = .resizeAspect
                mask.contents = tile?.icon ?? empty
                icon.contents = nil
                icon.backgroundColor = foreground
                icon.mask = mask
            }
            icon.opacity = tile == nil ? 0.28 : (tile?.invalid == true ? 0.58 : 1)
            names[i].string = tile?.name ?? ""
            names[i].foregroundColor = nameColor
            names[i].opacity = tile == nil ? 0 : (tile?.invalid == true ? 0.65 : 0.95)
            badges[i].isHidden = tile?.invalid != true
        }
    }
    func select(_ selection: Selection, animate: Bool) {
        selected = selection
        let centerHover = selection == .center
        var title = "偏好设置", subtitle = "点击打开"
        if tiles.isEmpty { title = "圆环为空"; subtitle = "点此配置" }
        if selection == .guarded { title = "选择项目"; subtitle = "点外部关闭" }
        if selection == .outside { title = "点击外部"; subtitle = "关闭圆盘" }
        if case .sector(let i) = selection, !tiles.isEmpty {
            title = tiles[i]?.name ?? "未配置"
            subtitle = tiles[i]?.invalid == true ? "路径已失效" : (tiles[i]?.kind ?? "点外部关闭")
        }
        headline.stringValue = title
        detail.stringValue = subtitle
        detail.textColor = (tiles.isEmpty || centerHover) ? .systemBlue : .secondaryLabelColor
        CATransaction.begin()
        CATransaction.setDisableActions(!animate)
        CATransaction.setAnimationDuration(reduced ? 0.08 : 0.09)
        if !confirming {
            disk.borderColor = centerHover ? NSColor.systemBlue.withAlphaComponent(0.65).cgColor : nil
            disk.borderWidth = centerHover ? 1.5 : 0
        }
        for i in icons.indices {
            let active = selection == .sector(i) && tiles[i] != nil
            let color: NSColor = tiles[i]?.invalid == true ? .systemOrange : .systemBlue
            sectors[i].fillColor = active ? color.withAlphaComponent(0.26).cgColor : NSColor.clear.cgColor
            arcs[i].strokeColor = active ? color.cgColor : NSColor.clear.cgColor
            let scale = active && !reduced ? 58.0 / iconSize : 1
            icons[i].transform = CATransform3DMakeScale(scale, scale, 1)
        }
        CATransaction.commit()
    }
    func confirm(_ index: Int, reduced: Bool) {
        guard icons.indices.contains(index) else { return }
        confirming = true
        layer?.removeAnimation(forKey: "visibility")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for i in icons.indices {
            for item in [sectors[i], arcs[i], icons[i], names[i], badges[i]] {
                item.removeAllAnimations()
                if i != index {
                    let dim = CABasicAnimation(keyPath: "opacity")
                    dim.fromValue = item.opacity
                    item.opacity *= reduced ? 0.40 : 0.32
                    dim.toValue = item.opacity
                    dim.duration = 0.12
                    item.add(dim, forKey: "dim")
                }
            }
        }
        select(.sector(index), animate: false)
        let invalid = tiles[index]?.invalid == true
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let accent: NSColor = invalid ? .systemOrange : .systemBlue
        let flash: NSColor = invalid ? .systemOrange : (dark ? .systemTeal : .systemBlue)
        detail.stringValue = invalid ? "路径已失效" : "✓ 已触发"
        detail.textColor = accent
        headline.textColor = accent
        disk.borderColor = accent.cgColor
        disk.borderWidth = 2
        disk.shadowColor = accent.cgColor
        disk.shadowOffset = .zero
        disk.shadowRadius = 9
        disk.shadowOpacity = 0.46
        sectors[index].fillColor = accent.withAlphaComponent(dark ? 0.48 : 0.36).cgColor
        let arc = arcs[index]
        arc.strokeColor = flash.cgColor
        arc.lineWidth = 7
        guard !reduced else { return }
        let width = CABasicAnimation(keyPath: "lineWidth")
        width.fromValue = 4.5
        width.toValue = 7
        width.duration = 0.065
        arc.add(width, forKey: "flash")
        let pulse = CABasicAnimation(keyPath: "fillColor")
        pulse.fromValue = accent.withAlphaComponent(0.62).cgColor
        pulse.toValue = sectors[index].fillColor
        pulse.duration = 0.165
        sectors[index].add(pulse, forKey: "pulse")
        let icon = icons[index]
        icon.transform = CATransform3DMakeScale(1.18, 1.18, 1)
        let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
        bounce.values = [1.12, 0.90, 1.24, 1.18]
        bounce.keyTimes = [0, 0.32, 0.78, 1]
        bounce.timingFunctions = Array(repeating: CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1), count: 3)
        bounce.duration = 0.165
        icon.add(bounce, forKey: "bounce")
        let wave = CAShapeLayer()
        wave.bounds = icon.bounds
        wave.position = icon.position
        wave.path = CGPath(ellipseIn: wave.bounds, transform: nil)
        wave.strokeColor = flash.cgColor
        wave.fillColor = nil
        wave.lineWidth = 2.5
        wave.opacity = 0
        canvas.layer?.insertSublayer(wave, below: disk)
        ripple = wave
        let expand = CABasicAnimation(keyPath: "transform.scale")
        expand.fromValue = 0.55
        expand.toValue = 2.15
        expand.duration = 0.165
        let dissolve = CABasicAnimation(keyPath: "opacity")
        dissolve.fromValue = 0.55
        dissolve.toValue = 0
        dissolve.duration = 0.165
        wave.add(expand, forKey: "expand")
        wave.add(dissolve, forKey: "dissolve")
    }
    func fade(opening: Bool, confirming: Bool = false) {
        guard let layer else { return }
        layer.removeAllAnimations()
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = opening ? 0 : 1
        opacity.toValue = opening ? 1 : 0
        // AppKit owns the backing layer's anchor. Scale about the ring center relative to it.
        let anchor = CGPoint(x: layer.bounds.minX + layer.anchorPoint.x * layer.bounds.width,
                             y: layer.bounds.minY + layer.anchorPoint.y * layer.bounds.height)
        func centeredScale(_ factor: CGFloat) -> NSValue {
            var transform = CATransform3DMakeScale(factor, factor, 1)
            transform.m41 = (middle.x - anchor.x) * (1 - factor)
            transform.m42 = (middle.y - anchor.y) * (1 - factor)
            return NSValue(caTransform3D: transform)
        }
        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = centeredScale(opening ? 0.90 : 1)
        scale.toValue = centeredScale(opening ? 1 : 0.95)
        let group = CAAnimationGroup()
        group.animations = reduced ? [opacity] : [opacity, scale]
        group.duration = reduced ? 0.08 : (opening ? 0.11 : (confirming ? 0.075 : 0.08))
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        layer.add(group, forKey: "visibility")
    }
}
