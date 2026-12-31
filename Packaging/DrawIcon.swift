// Run from the repository root: swift Packaging/DrawIcon.swift
import AppKit

let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
let tile = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 203, yRadius: 203)
NSGradient(starting: NSColor(red: 0.06, green: 0.1, blue: 0.31, alpha: 1),
           ending: NSColor(red: 0.15, green: 0.46, blue: 1, alpha: 1))?.draw(in: tile, angle: 65)
let center = NSPoint(x: 512, y: 512)
for i in 0..<8 {
    let angle = CGFloat(90 - 45 * i)
    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: 281, startAngle: angle - 14, endAngle: angle + 14)
    arc.lineWidth = i == 1 ? 66 : 42
    arc.lineCapStyle = .round
    (i == 1 ? NSColor.cyan : NSColor.white.withAlphaComponent(0.9)).setStroke()
    arc.stroke()
}
NSColor.white.setFill()
let needle = NSBezierPath()
needle.move(to: NSPoint(x: 646, y: 646))
needle.line(to: NSPoint(x: 552, y: 364))
needle.line(to: NSPoint(x: 492, y: 492))
needle.line(to: NSPoint(x: 364, y: 552))
needle.close()
needle.fill()
try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Packaging/OrbitRing.png"))
