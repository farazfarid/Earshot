// Renders the 1200×630 social preview image in the site's warm monochrome style.
// Usage: swift make-og.swift <icon.png> <popover.png> <out.png>
import AppKit
let a = CommandLine.arguments
let icon = NSImage(contentsOfFile: a[1])!, shot = NSImage(contentsOfFile: a[2])!
let W = 1200, H = 630
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
func rgb(_ h: UInt32, _ al: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: al) }
rgb(0xFBFBFA).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
NSGradient(colors: [rgb(0xD6C4A0, 0.22), rgb(0xD6C4A0, 0)])!.draw(fromCenter: NSPoint(x: 180, y: 640), radius: 0, toCenter: NSPoint(x: 180, y: 640), radius: 520, options: [])

// popover screenshot in a window frame, right side, bleeding off the bottom
let sw: CGFloat = 400, sh = sw * shot.size.height / shot.size.width
let frame = NSRect(x: 730, y: H - 70 - Int(sh), width: Int(sw), height: Int(sh))
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow(); shadow.shadowBlurRadius = 40; shadow.shadowOffset = NSSize(width: 0, height: -16); shadow.shadowColor = rgb(0x28241C, 0.16); shadow.set()
let clip = NSBezierPath(roundedRect: frame, xRadius: 18, yRadius: 18)
rgb(0xECECEC).setFill(); clip.fill()
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.saveGraphicsState(); clip.addClip(); shot.draw(in: frame); NSGraphicsContext.restoreGraphicsState()
rgb(0xDCDBD7).setStroke(); clip.lineWidth = 1.5; clip.stroke()

icon.draw(in: NSRect(x: 80, y: 446, width: 96, height: 96))
func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, _ rect: NSRect, kern: CGFloat = 0) {
    let ps = NSMutableParagraphStyle(); ps.lineHeightMultiple = 0.98
    (s as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .kern: kern, .paragraphStyle: ps])
}
text("Your PlayStation Link\nheadset, at home\non the Mac.", 64, .semibold, rgb(0x111111), NSRect(x: 80, y: 150, width: 640, height: 260), kern: -2.4)
text("Battery · Headset EQ · Clean mic · Free and open source", 24, .regular, rgb(0x787774), NSRect(x: 84, y: 80, width: 640, height: 40))
NSGraphicsContext.restoreGraphicsState()
let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])!
try! jpg.write(to: URL(fileURLWithPath: a[3]))
