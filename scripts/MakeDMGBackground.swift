// Renders the DMG window background: black, with a hand-drawn white arrow from the app to Applications.
// Usage: swift scripts/MakeDMGBackground.swift <out-dir>   → background.png, background@2x.png
// Finder draws icon labels in black over a background picture, so on pure black they vanish —
// the icons speak for themselves and the caption explains the rest.
import AppKit

enum DMG {
    static let size = CGSize(width: 660, height: 400)      // window content, points
    static let app = CGPoint(x: 180, y: 190)               // icon centers, top-left origin (Finder coords)
    static let apps = CGPoint(x: 480, y: 190)
    static let iconSize: CGFloat = 112
    static let background = NSColor.black
    static let ink = NSColor.white
}

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/dmg")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

// MARK: - Hand-drawn strokes

func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
    return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x,
                   y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
}

/// Marker stroke: stamps overlapping dots along a curve. `width(t)` gives pen pressure,
/// `wobble(t)` nudges the line sideways so it doesn't look machine-straight.
func brush(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint,
           width: (CGFloat) -> CGFloat, wobble: (CGFloat) -> CGFloat = { _ in 0 }) {
    let steps = 600
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let p = cubic(p0, p1, p2, p3, t)
        let a = cubic(p0, p1, p2, p3, max(0, t - 0.002)), b = cubic(p0, p1, p2, p3, min(1, t + 0.002))
        let len = max(hypot(b.x - a.x, b.y - a.y), 0.0001)
        let n = CGPoint(x: -(b.y - a.y) / len, y: (b.x - a.x) / len)
        let c = CGPoint(x: p.x + n.x * wobble(t), y: p.y + n.y * wobble(t))
        let r = width(t) / 2
        NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)).fill()
    }
}

func render(scale: CGFloat, to name: String) {
    let w = Int(DMG.size.width * scale), h = Int(DMG.size.height * scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = DMG.size
    NSGraphicsContext.saveGraphicsState()
    // Flipped context: draw in Finder's top-left coordinates.
    let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    cg.translateBy(x: 0, y: DMG.size.height)   // the rep's size already maps points → pixels
    cg.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

    DMG.background.setFill()
    NSRect(origin: .zero, size: DMG.size).fill()
    DMG.ink.setFill()

    // Shaft: a loose arc over the gap, pressure rising then easing off, with a slight tremble.
    let gap = DMG.iconSize / 2 + 26
    let start = CGPoint(x: DMG.app.x + gap, y: DMG.app.y + 4)
    let end = CGPoint(x: DMG.apps.x - gap, y: DMG.apps.y - 2)
    let c1 = CGPoint(x: start.x + 34, y: start.y - 44)
    let c2 = CGPoint(x: end.x - 52, y: end.y - 40)
    brush(start, c1, c2, end,
          width: { t in 2.2 + 2.4 * pow(sin(.pi * min(1, t * 1.25)), 0.6) + 1.2 * t },
          wobble: { t in 0.6 * sin(t * 7 + 0.4) + 0.25 * sin(t * 17 + 1.7) })

    // Head: two quick flicks back out of the tip, slightly uneven like a real pen.
    let before = cubic(start, c1, c2, end, 0.94)
    let angle = atan2(end.y - before.y, end.x - before.x)
    for (spread, length) in [(CGFloat.pi * 0.83, CGFloat(17)), (-CGFloat.pi * 0.80, CGFloat(15))] {
        let a = angle + spread
        let tip = CGPoint(x: end.x + cos(a) * length, y: end.y + sin(a) * length)
        let mid = CGPoint(x: (end.x + tip.x) / 2, y: (end.y + tip.y) / 2)
        brush(end, mid, mid, tip, width: { t in 4.2 - 2.0 * t })
    }

    // Caption.
    let para = NSMutableParagraphStyle()
    para.alignment = .center
    NSAttributedString(string: "Drag Stash to Applications", attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor(white: 1, alpha: 0.45),
        .paragraphStyle: para,
    ]).draw(in: NSRect(x: 0, y: 330, width: DMG.size.width, height: 20))

    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

render(scale: 1, to: "background.png")
render(scale: 2, to: "background@2x.png")
print("✓ \(out.path)/background{,@2x}.png")
