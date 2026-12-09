// Renders the app icon into an .iconset (or a single 1024 px PNG).
//   swift make-icon.swift <out.iconset> [variant]      variant: range (default) | band | ring
//   swift make-icon.swift --png <out.png> [variant]
// Drawn with plain geometry on the macOS icon grid (824 px squircle on a 1024 px canvas).
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
let pngMode = args.first == "--png"
let rest = pngMode ? Array(args.dropFirst()) : args
let out = URL(fileURLWithPath: rest[0])
let variant = rest.count > 1 ? rest[1] : "range"

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

/// Apple-style icon shape: a superellipse (|x|^5 + |y|^5 = 1) sampled finely.
func squircle(_ r: CGRect) -> CGPath {
    let p = CGMutablePath(), n = 5.0, steps = 720
    for i in 0...steps {
        let t = Double(i) / Double(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = copysign(pow(abs(ct), 2 / n), ct), y = copysign(pow(abs(st), 2 / n), st)
        let pt = CGPoint(x: r.midX + CGFloat(x) * r.width / 2, y: r.midY + CGFloat(y) * r.height / 2)
        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
    }
    p.closeSubpath()
    return p
}

func draw(_ ctx: CGContext, _ s: CGFloat) {
    let u = s / 1024                       // design units: 1024 grid
    let tile = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let shape = squircle(tile)
    let dark = variant != "band"
    let bg: (UInt32, UInt32) = dark ? (0x1F1F1D, 0x111110) : (0xFBFAF7, 0xEDEBE5)
    let ink = dark ? c(0xF4F2EC) : c(0x161615)

    // soft drop shadow like system icons
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 28 * u, color: c(0x000000, 0.28))
    ctx.addPath(shape); ctx.setFillColor(c(bg.1)); ctx.fillPath()
    ctx.restoreGState()

    // background: barely visible vertical tone
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c(bg.0), c(bg.1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    // hairline inner edge
    ctx.addPath(shape); ctx.setStrokeColor(dark ? c(0xFFFFFF, 0.08) : c(0x000000, 0.06)); ctx.setLineWidth(4 * u); ctx.strokePath()
    ctx.restoreGState()

    ctx.setStrokeColor(ink); ctx.setFillColor(ink); ctx.setLineCap(.round)
    let cx = 512 * u, cy = 512 * u

    switch variant {
    case "band":
        // Headphones from two primitives: one arc and two cups that hang from its ends.
        let r = 214 * u, by = cy + 10 * u, w = 44 * u
        ctx.setLineWidth(w); ctx.setLineCap(.butt)
        ctx.addArc(center: CGPoint(x: cx, y: by), radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
        ctx.strokePath()
        for side in [-1.0, 1.0] as [CGFloat] {
            let cw = 112 * u, ch = 196 * u
            let cup = CGRect(x: cx + side * r - cw / 2, y: by - ch + 34 * u, width: cw, height: ch)
            ctx.addPath(CGPath(roundedRect: cup, cornerWidth: 50 * u, cornerHeight: 50 * u, transform: nil)); ctx.fillPath()
        }
        ctx.setLineCap(.round)
    case "ring":
        // A single ring with a solid core: "within earshot".
        ctx.setLineWidth(40 * u)
        ctx.addEllipse(in: CGRect(x: cx - 230 * u, y: cy - 230 * u, width: 460 * u, height: 460 * u)); ctx.strokePath()
        ctx.addEllipse(in: CGRect(x: cx - 86 * u, y: cy - 86 * u, width: 172 * u, height: 172 * u)); ctx.fillPath()
    default: // "range"
        // A source and two arcs of sound: the range of hearing.
        let ox = 372 * u
        ctx.addEllipse(in: CGRect(x: ox - 62 * u, y: cy - 62 * u, width: 124 * u, height: 124 * u)); ctx.fillPath()
        ctx.setLineWidth(44 * u)
        for (i, r) in ([178, 300] as [CGFloat]).enumerated() {
            ctx.setAlpha(i == 0 ? 1 : 0.55)
            ctx.addArc(center: CGPoint(x: ox, y: cy), radius: r * u, startAngle: -.pi / 3.4, endAngle: .pi / 3.4, clockwise: false)
            ctx.strokePath()
        }
        ctx.setAlpha(1)
    }
}

func render(_ px: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx, CGFloat(px))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

if pngMode {
    try render(1024).write(to: out)
} else {
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                       ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        try render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
    }
}
