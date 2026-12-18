// Draws the 1024x1024 app icon PNG: make_icon <output.png>
import Cocoa

let out = CommandLine.arguments[1]
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let neon = NSColor(srgbRed: 0.22, green: 1.0, blue: 0.08, alpha: 1)
let pink = NSColor(srgbRed: 1.0, green: 0.08, blue: 0.58, alpha: 1)
let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
let c = CGPoint(x: rect.midX, y: rect.midY)
let r = rect.width / 2

let ctx = NSGraphicsContext.current!.cgContext
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.45).cgColor)
neon.setFill(); NSBezierPath(ovalIn: rect).fill()
ctx.restoreGState()

NSColor.black.setStroke()
let rim = NSBezierPath(ovalIn: rect.insetBy(dx: 12, dy: 12)); rim.lineWidth = 24; rim.stroke()

for i in 0..<12 {
    let a = CGFloat(i) / 12 * 2 * .pi
    let p = NSBezierPath()
    p.move(to: CGPoint(x: c.x + sin(a) * r * 0.70, y: c.y + cos(a) * r * 0.70))
    p.line(to: CGPoint(x: c.x + sin(a) * r * 0.84, y: c.y + cos(a) * r * 0.84))
    p.lineWidth = 26; p.lineCapStyle = .round; NSColor.black.setStroke(); p.stroke()
}

// Countdown ring (timer hint)
let arc = NSBezierPath()
arc.appendArc(withCenter: c, radius: r * 0.93, startAngle: 90, endAngle: 90 - 250, clockwise: true)
arc.lineWidth = 40; arc.lineCapStyle = .round; pink.setStroke(); arc.stroke()

func hand(_ deg: CGFloat, _ len: CGFloat, _ w: CGFloat, _ col: NSColor) {
    let a = deg * .pi / 180
    let p = NSBezierPath()
    p.move(to: c)
    p.line(to: CGPoint(x: c.x + sin(a) * len, y: c.y + cos(a) * len))
    p.lineWidth = w; p.lineCapStyle = .round; col.setStroke(); p.stroke()
}
hand(300, r * 0.45, 46, .black)   // ~10 o'clock
hand(60, r * 0.66, 34, .black)    // ~10 past
hand(160, r * 0.74, 14, pink)
pink.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - 40, y: c.y - 40, width: 80, height: 80)).fill()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
