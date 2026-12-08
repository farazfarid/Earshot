// Renders the app icon (1024 px master) into an .iconset. Usage: swift make-icon.swift <out.iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), inset = s * 0.1, r = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.22, alpha: 1),
                        NSColor(calibratedRed: 0.02, green: 0.03, blue: 0.08, alpha: 1)])!.draw(in: shape, angle: -90)
    // pulse line
    let line = NSBezierPath(); line.lineWidth = s * 0.028; line.lineCapStyle = .round; line.lineJoinStyle = .round
    let y0 = r.minY + r.height * 0.24, x0 = r.minX + r.width * 0.14, w = r.width * 0.72
    let pts: [(CGFloat, CGFloat)] = [(0, 0), (0.30, 0), (0.38, 0.09), (0.46, -0.08), (0.54, 0.14), (0.62, 0), (1, 0)]
    for (i, p) in pts.enumerated() { let pt = NSPoint(x: x0 + p.0 * w, y: y0 + p.1 * r.height); i == 0 ? line.move(to: pt) : line.line(to: pt) }
    NSColor(calibratedRed: 0.35, green: 0.75, blue: 1, alpha: 1).setStroke(); line.stroke()
    // headphones symbol
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .medium)
    if let sym = NSImage(systemSymbolName: "headphones", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let tinted = NSImage(size: sym.size, flipped: false) { rect in
            sym.draw(in: rect); NSColor.white.set(); rect.fill(using: .sourceAtop); return true }
        let sz = tinted.size
        tinted.draw(in: NSRect(x: (s - sz.width) / 2, y: r.minY + r.height * 0.36, width: sz.width, height: sz.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}
