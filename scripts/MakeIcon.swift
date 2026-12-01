// Icon pipeline for Stash:  swift scripts/MakeIcon.swift <projectRoot>
//
//  • Resources/AppIcon.icon      — Icon Composer bundle (Liquid Glass, iOS/iPadOS/macOS "squares: shared").
//                                   Background = solid fill, foreground = 2 SVG layers in 2 glass groups.
//  • build/AppIcon.iconset       — static .icns fallback (CLT-only builds can't compile .icon without Xcode).
//  • build/icon-preview.png      — approximate preview of the six system appearances.
//
// Mark: the shelf silhouette as a rounded outline, a dot sitting on its top-right corner,
// separated by a circular gap. Layers follow Apple HIG: 1024×1024, square, unmasked,
// no baked shadows/highlights in the artwork (the system adds Liquid Glass).
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let canvas: CGFloat = 1024

// MARK: - Geometry (1024 pt canvas, y-up)

struct Mark {
    let outline: CGPath
    let dot: CGPath

    static func make(box: CGRect, stroke: CGFloat, dotRadius: CGFloat, gap: CGFloat) -> Mark {
        let rect = box.insetBy(dx: stroke / 2, dy: stroke / 2)
        let radius = rect.width * 0.30
        let k = radius * (1 - 0.7071)
        let c = CGPoint(x: rect.maxX - k, y: rect.maxY - k)
        let ring = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            .copy(strokingWithWidth: stroke, lineCap: .round, lineJoin: .round, miterLimit: 10)
        let cut = CGPath(ellipseIn: CGRect(x: c.x - dotRadius - gap, y: c.y - dotRadius - gap,
                                           width: (dotRadius + gap) * 2, height: (dotRadius + gap) * 2), transform: nil)
        let dot = CGPath(ellipseIn: CGRect(x: c.x - dotRadius, y: c.y - dotRadius,
                                           width: dotRadius * 2, height: dotRadius * 2), transform: nil)
        return Mark(outline: ring.subtracting(cut), dot: dot)
    }
}

/// Thicker than the old flat mark: HIG warns against thin line weights, and glass needs body to refract.
let mark = Mark.make(box: CGRect(x: 287, y: 287, width: 450, height: 450), stroke: 62, dotRadius: 64, gap: 28)

// MARK: - SVG export (y-down)

func svgPathData(_ path: CGPath) -> String {
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    func p(_ pt: CGPoint) -> String { "\(f(pt.x)) \(f(canvas - pt.y))" }
    var d = ""
    path.applyWithBlock { el in
        let pts = el.pointee.points
        switch el.pointee.type {
        case .moveToPoint: d += "M\(p(pts[0]))"
        case .addLineToPoint: d += "L\(p(pts[0]))"
        case .addQuadCurveToPoint: d += "Q\(p(pts[0])) \(p(pts[1]))"
        case .addCurveToPoint: d += "C\(p(pts[0])) \(p(pts[1])) \(p(pts[2]))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

func svg(_ path: CGPath) -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      <path fill="#FFFFFF" fill-rule="nonzero" d="\(svgPathData(path))"/>
    </svg>

    """
}

// MARK: - Icon Composer bundle

func writeIconBundle() throws {
    let bundle = root.appendingPathComponent("Resources/AppIcon.icon")
    let assets = bundle.appendingPathComponent("Assets")
    try? FileManager.default.removeItem(at: bundle)
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    try svg(mark.outline).write(to: assets.appendingPathComponent("shelf.svg"), atomically: true, encoding: .utf8)
    try svg(mark.dot).write(to: assets.appendingPathComponent("dot.svg"), atomically: true, encoding: .utf8)

    // Same layout Icon Composer writes: sorted keys, 2-space indent, "key" : value.
    let json = """
    {
      "fill-specializations" : [
        {
          "value" : {
            "solid" : "srgb:0.00000,0.00000,0.00000,1.00000"
          }
        },
        {
          "appearance" : "light",
          "value" : {
            "solid" : "srgb:1.00000,1.00000,1.00000,1.00000"
          }
        }
      ],
      "groups" : [
        {
          "layers" : [
            {
              "fill-specializations" : [
                {
                  "value" : {
                    "solid" : "srgb:1.00000,1.00000,1.00000,1.00000"
                  }
                },
                {
                  "appearance" : "light",
                  "value" : {
                    "solid" : "srgb:0.00000,0.00000,0.00000,1.00000"
                  }
                }
              ],
              "glass" : true,
              "image-name" : "dot.svg",
              "name" : "dot",
              "position" : {
                "scale" : 1,
                "translation-in-points" : [
                  0,
                  0
                ]
              }
            }
          ],
          "name" : "Dot",
          "shadow" : {
            "kind" : "neutral",
            "opacity" : 0.5
          },
          "specular" : true,
          "translucency" : {
            "enabled" : false,
            "value" : 0.5
          }
        },
        {
          "layers" : [
            {
              "fill-specializations" : [
                {
                  "value" : {
                    "solid" : "srgb:1.00000,1.00000,1.00000,1.00000"
                  }
                },
                {
                  "appearance" : "light",
                  "value" : {
                    "solid" : "srgb:0.00000,0.00000,0.00000,1.00000"
                  }
                }
              ],
              "glass" : true,
              "image-name" : "shelf.svg",
              "name" : "shelf",
              "position" : {
                "scale" : 1,
                "translation-in-points" : [
                  0,
                  0
                ]
              }
            }
          ],
          "name" : "Shelf",
          "shadow" : {
            "kind" : "neutral",
            "opacity" : 0.5
          },
          "specular" : true,
          "translucency" : {
            "enabled" : true,
            "value" : 0.3
          }
        }
      ],
      "supported-platforms" : {
        "circles" : [
          "watchOS"
        ],
        "squares" : "shared"
      }
    }

    """
    try json.write(to: bundle.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
}

// MARK: - Static glass approximation (for .icns + previews)

func color(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(gray: w, alpha: a) }
func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: locations)!
}

/// Glass-like glyph: soft neutral shadow, light-from-above body, specular rim on the top-left edges.
func drawGlass(_ path: CGPath, _ ctx: CGContext, body: CGColor, rim: CGFloat = 0.95, shadow: CGFloat = 0.45) {
    let bb = path.boundingBoxOfPath

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: color(0, shadow))
    ctx.addPath(path)
    ctx.setFillColor(body)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient([color(1, 0.30), color(1, 0), color(0, 0.14)], [0, 0.45, 1]),
                           start: CGPoint(x: bb.midX, y: bb.maxY), end: CGPoint(x: bb.midX, y: bb.minY), options: [])
    // specular rim
    ctx.addPath(path)
    ctx.setLineWidth(7)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(gradient([color(1, rim), color(1, 0.05), color(1, rim * 0.35)], [0, 0.55, 1]),
                           start: CGPoint(x: bb.minX, y: bb.maxY), end: CGPoint(x: bb.maxX, y: bb.minY), options: [])
    ctx.restoreGState()
}

enum Appearance: String, CaseIterable {
    case `default` = "Default", dark = "Dark", clearLight = "Clear light", clearDark = "Clear dark",
         tintedLight = "Tinted light", tintedDark = "Tinted dark"
}

/// Draws the icon for an appearance into `rect` (full-bleed body; caller sets the mask).
func drawIcon(_ ctx: CGContext, in rect: CGRect, _ appearance: Appearance) {
    let s = rect.width / canvas
    let tint = rgba(0.24, 0.55, 1.0)

    // background
    switch appearance {
    case .default: ctx.setFillColor(color(1)); ctx.fill(rect)
    case .dark: ctx.setFillColor(color(0.02)); ctx.fill(rect)
    case .clearLight: ctx.setFillColor(color(1, 0.28)); ctx.fill(rect)
    case .clearDark: ctx.setFillColor(color(0, 0.42)); ctx.fill(rect)
    case .tintedLight: ctx.setFillColor(rgba(0.86, 0.92, 1.0)); ctx.fill(rect)
    case .tintedDark: ctx.setFillColor(rgba(0.04, 0.06, 0.10)); ctx.fill(rect)
    }

    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    ctx.scaleBy(x: s, y: s)
    switch appearance {
    case .default:
        drawGlass(mark.outline, ctx, body: color(0, 0.92), rim: 0.55, shadow: 0.25)
        drawGlass(mark.dot, ctx, body: color(0), rim: 0.55, shadow: 0.25)
    case .dark:
        drawGlass(mark.outline, ctx, body: color(0.92, 0.85))
        drawGlass(mark.dot, ctx, body: color(0.95))
    case .clearLight:
        drawGlass(mark.outline, ctx, body: color(1, 0.75), shadow: 0.25)
        drawGlass(mark.dot, ctx, body: color(1, 0.9), shadow: 0.25)
    case .clearDark:
        drawGlass(mark.outline, ctx, body: color(1, 0.7), shadow: 0.35)
        drawGlass(mark.dot, ctx, body: color(1, 0.85), shadow: 0.35)
    case .tintedLight:
        drawGlass(mark.outline, ctx, body: tint.copy(alpha: 0.85)!, rim: 0.7, shadow: 0.2)
        drawGlass(mark.dot, ctx, body: tint, rim: 0.7, shadow: 0.2)
    case .tintedDark:
        drawGlass(mark.outline, ctx, body: tint.copy(alpha: 0.8)!, rim: 0.6)
        drawGlass(mark.dot, ctx, body: tint, rim: 0.6)
    }
    ctx.restoreGState()

    // glass edge of the icon body itself
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 1.5 * s * 2, dy: 1.5 * s * 2), cornerWidth: rect.width * 0.2237,
                       cornerHeight: rect.width * 0.2237, transform: nil))
    ctx.setLineWidth(max(1, 4 * s))
    ctx.setStrokeColor(color(1, appearance == .tintedLight || appearance == .clearLight ? 0.45 : 0.16))
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - Real Liquid Glass renders (Icon Composer's ictool, when installed)

let ictool = "/Applications/Icon Composer.app/Contents/Executables/ictool"
let realDir = root.appendingPathComponent("build/real")

/// Exports one appearance through Icon Composer's renderer. nil when ictool is unavailable or fails.
func realRender(_ rendition: String, px: Int = 1024) -> CGImage? {
    guard FileManager.default.isExecutableFile(atPath: ictool) else { return nil }
    try? FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
    let out = realDir.appendingPathComponent("\(rendition).png")
    try? FileManager.default.removeItem(at: out) // ictool silently keeps an existing file
    let p = Process()
    p.executableURL = URL(fileURLWithPath: ictool)
    var args = [root.appendingPathComponent("Resources/AppIcon.icon").path, "--export-image",
                "--output-file", out.path, "--platform", "macOS", "--rendition", rendition,
                "--width", "\(px)", "--height", "\(px)", "--scale", "1"]
    if rendition.hasPrefix("Tinted") { args += ["--tint-color", "0.6", "--tint-strength", "0.75"] }
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    p.waitUntilExit()
    guard p.terminationStatus == 0, let src = CGImageSourceCreateWithURL(out as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

/// The static .icns can show only one appearance — dark, matching a dark-mode desktop.
let dockAppearance: Appearance = .dark

/// Pixels of an icon-sized image, un-premultiplied RGBA in 0...1, plus a way back to a CGImage.
struct Pixels {
    let n: Int
    let space: CGColorSpace
    var rgba: [Double]

    init(_ image: CGImage) {
        n = image.width
        space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 16, bytesPerRow: n * 8, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let p = ctx.data!.bindMemory(to: UInt16.self, capacity: n * n * 4)
        rgba = [Double](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            let a = Double(p[i * 4 + 3]) / 65535
            rgba[i * 4 + 3] = a
            for c in 0..<3 { rgba[i * 4 + c] = a > 0 ? Double(p[i * 4 + c]) / 65535 / a : 0 }
        }
    }

    /// Row-major from the top, like the bitmap memory.
    func alpha(_ x: Int, _ y: Int) -> Double { rgba[(y * n + x) * 4 + 3] }
    func value(_ x: Int, _ y: Int, _ c: Int) -> Double { rgba[(y * n + x) * 4 + c] }

    func image() -> CGImage {
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 16, bytesPerRow: n * 8, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)!
        let p = ctx.data!.bindMemory(to: UInt16.self, capacity: n * n * 4)
        for i in 0..<(n * n) {
            let a = rgba[i * 4 + 3]
            p[i * 4 + 3] = UInt16((a * 65535).rounded())
            for c in 0..<3 { p[i * 4 + c] = UInt16((min(1, max(0, rgba[i * 4 + c])) * a * 65535).rounded()) }
        }
        return ctx.makeImage()!
    }
}

/// The render's glass tile carries rim lighting (a bright line top and bottom, a dark one on the sides).
/// Live, the system animates it; frozen into a static icon it reads as a grey border. So the tile is
/// repainted as a clean black gradient, keeping the shape's alpha, and only the glyph area is taken from
/// the render: each pixel there moves by (new tile − old tile) in proportion to how much of it is tile,
/// which keeps the glass glyph and its soft shadow exactly as rendered.
func retile(_ px: inout Pixels, top: Double = 0.105, bottom: Double = 0.012) {
    let n = px.n, k = Double(n) / Double(canvas)
    let lo = Int(230 * k), hi = Int(830 * k)         // the mark and its dot sit inside this square
    let fade = 40 * k                                 // glyph area blends into the new tile over this distance

    // Old tile colour per row, measured beside the glyph and clear of the rim.
    var old = [Double?](repeating: nil, count: n)
    for y in lo..<hi {
        var sum = 0.0, count = 0.0
        for x in Array(Int(70 * k)..<Int(200 * k)) + Array(Int(860 * k)..<Int(954 * k)) where px.alpha(x, y) > 0.99 {
            sum += (px.value(x, y, 0) + px.value(x, y, 1) + px.value(x, y, 2)) / 3; count += 1
        }
        if count > 0 { old[y] = sum / count }
    }

    for y in 0..<n {
        let t = Double(y) / Double(n - 1)
        let tile = top + (bottom - top) * t * t * (3 - 2 * t)
        let was = old[min(max(y, lo), hi - 1)] ?? tile
        let dy = Double(max(lo - y, y - hi, 0))
        for x in 0..<n where px.alpha(x, y) > 0 {
            let i = (y * n + x) * 4
            let dx = Double(max(lo - x, x - hi, 0))
            let keep = max(0, 1 - (dx * dx + dy * dy).squareRoot() / fade)
            guard keep > 0 else { for c in 0..<3 { px.rgba[i + c] = tile }; continue }
            let lum = (px.rgba[i] + px.rgba[i + 1] + px.rgba[i + 2]) / 3
            let glyphShare = min(1, max(0, (lum - was) / (0.8 - was)))
            for c in 0..<3 {
                let fromRender = px.rgba[i + c] + (tile - was) * (1 - glyphShare)
                px.rgba[i + c] = tile + (fromRender - tile) * keep
            }
        }
    }
}

func dockIcon(_ render: CGImage) -> CGImage {
    var px = Pixels(render)
    retile(&px)
    return px.image()
}

let renditions: [(Appearance, String)] = [(.default, "Default"), (.dark, "Dark"), (.clearLight, "ClearLight"),
                                          (.clearDark, "ClearDark"), (.tintedLight, "TintedLight"), (.tintedDark, "TintedDark")]
let real: [Appearance: CGImage] = Dictionary(uniqueKeysWithValues: renditions.compactMap { a, name in
    realRender(name).map { (a, $0) }
})
let dockImage = real[dockAppearance].map(dockIcon)

func bitmap(_ w: Int, _ h: Int, draw: (CGContext) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gc
    draw(gc.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

/// macOS .icns: body on the 824/1024 grid with the system-style drop shadow.
func writeIconset() throws {
    let out = root.appendingPathComponent("build/AppIcon.iconset")
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                       ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        let data = bitmap(px, px) { ctx in
            let k = CGFloat(px) / canvas
            ctx.scaleBy(x: k, y: k)
            let body = CGRect(x: 100, y: 100, width: 824, height: 824)
            if let image = dockImage {
                // Liquid Glass render on a clean black tile (see retile); add the Dock shadow.
                ctx.interpolationQuality = .high
                ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: color(0, 0.35))
                ctx.draw(image, in: body)
                return
            }
            let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: color(0, 0.35))
            ctx.addPath(shape)
            ctx.setFillColor(color(0))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            drawIcon(ctx, in: body, dockAppearance)
            ctx.restoreGState()
        }
        try data.write(to: out.appendingPathComponent("icon_\(name).png"))
    }
}

func writePreview() throws {
    let tile: CGFloat = 300, pad: CGFloat = 70, label: CGFloat = 46
    let w = Int(pad + 3 * (tile + pad)), h = Int(pad + 2 * (tile + label + pad))
    let data = bitmap(w, h) { ctx in
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        // a wallpaper so Clear / Tinted have something to show through
        ctx.drawLinearGradient(gradient([rgba(0.98, 0.62, 0.42), rgba(0.55, 0.42, 0.86), rgba(0.16, 0.48, 0.80)], [0, 0.5, 1]),
                               start: CGPoint(x: 0, y: full.maxY), end: CGPoint(x: full.maxX, y: 0), options: [])
        for (i, a) in Appearance.allCases.enumerated() {
            let col = CGFloat(i % 3), row = CGFloat(i / 3)
            let rect = CGRect(x: pad + col * (tile + pad), y: full.maxY - pad - tile - row * (tile + label + pad),
                              width: tile, height: tile)
            if let image = real[a] {
                ctx.interpolationQuality = .high
                ctx.draw(image, in: rect)
            } else {
            let shape = CGPath(roundedRect: rect, cornerWidth: tile * 0.2237, cornerHeight: tile * 0.2237, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: color(0, 0.3))
            ctx.addPath(shape)
            ctx.setFillColor(color(0, 0.01))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            if a == .clearLight || a == .clearDark {
                // frosted: lighten/darken what is behind
                ctx.setFillColor(color(a == .clearLight ? 1 : 0, 0.18))
                ctx.fill(rect)
            }
            drawIcon(ctx, in: rect, a)
            ctx.restoreGState()
            }

            let text = NSAttributedString(string: a.rawValue, attributes: [
                .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
                .foregroundColor: NSColor.white,
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.minY - label + 6))
        }
    }
    try data.write(to: root.appendingPathComponent("build/icon-preview.png"))
}

try FileManager.default.createDirectory(at: root.appendingPathComponent("build"), withIntermediateDirectories: true)
try writeIconBundle()
try writeIconset()
try writePreview()
print("✓ Resources/AppIcon.icon, build/AppIcon.iconset, build/icon-preview.png — "
      + (real.count == renditions.count ? "real Liquid Glass render (Icon Composer)" : "approximate render (Icon Composer not found)"))
