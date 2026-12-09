// Renders the 1200×630 social preview image. Usage: swift make-og.swift <icon.png> <out.png>
import AppKit
let icon = NSImage(contentsOfFile: CommandLine.arguments[1])!
let W = 1200, H = 630
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let r = NSRect(x: 0, y: 0, width: W, height: H)
NSColor(calibratedRed: 0.02, green: 0.027, blue: 0.06, alpha: 1).setFill(); r.fill()
let blob1 = NSGradient(colors: [NSColor(calibratedRed: 0.55, green: 0.48, blue: 1, alpha: 0.32), NSColor(calibratedRed: 0.55, green: 0.48, blue: 1, alpha: 0)])!
blob1.draw(fromCenter: NSPoint(x: 1050, y: 560), radius: 0, toCenter: NSPoint(x: 1050, y: 560), radius: 520, options: [])
let blob2 = NSGradient(colors: [NSColor(calibratedRed: 0.5, green: 0.83, blue: 1, alpha: 0.2), NSColor(calibratedRed: 0.5, green: 0.83, blue: 1, alpha: 0)])!
blob2.draw(fromCenter: NSPoint(x: 150, y: 0), radius: 0, toCenter: NSPoint(x: 150, y: 0), radius: 480, options: [])
// waves
let colors: [NSColor] = [NSColor(calibratedRed: 0.5, green: 0.83, blue: 1, alpha: 0.35), NSColor(calibratedRed: 0.55, green: 0.48, blue: 1, alpha: 0.3), NSColor(calibratedRed: 0.24, green: 0.9, blue: 0.66, alpha: 0.25)]
for (k, c) in colors.enumerated() {
    let p = NSBezierPath(); p.lineWidth = 2.5
    for x in stride(from: 0, through: W, by: 4) {
        let u = Double(x) / Double(W)
        let y = 120 + Double(k) * 30 + sin(u * Double(3 + k) * 6.28 + Double(k)) * 30 * sin(u * .pi) + sin(u * 40 + Double(k)) * 6
        x == 0 ? p.move(to: NSPoint(x: x, y: Int(y))) : p.line(to: NSPoint(x: Double(x), y: y))
    }
    c.setStroke(); p.stroke()
}
icon.draw(in: NSRect(x: 90, y: 300, width: 200, height: 200))
func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, _ at: NSPoint) {
    (s as NSString).draw(at: at, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
}
text("Earshot", 104, .bold, .white, NSPoint(x: 320, y: 380))
text("PlayStation Link headsets, at home on the Mac", 36, .medium, NSColor(white: 0.85, alpha: 1), NSPoint(x: 324, y: 320))
text("Volume keys · Noise-suppressed mic · EQ · Sidetone · Free & open source", 26, .regular, NSColor(calibratedRed: 0.5, green: 0.83, blue: 1, alpha: 1), NSPoint(x: 324, y: 268))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
