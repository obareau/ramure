// Icône Ramure : un boîtier crème, trois câbles, celui du milieu allumé.
import AppKit
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cream = NSColor(red: 0.953, green: 0.933, blue: 0.89, alpha: 1), orange = NSColor(red: 0.976, green: 0.451, blue: 0.086, alpha: 1)
NSColor(white: 0.04, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 180, yRadius: 180).fill()
for (y, c) in [(CGFloat(712), cream), (312, cream), (512, orange)] {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 400, y: 512))
    p.curve(to: NSPoint(x: 660, y: y), controlPoint1: NSPoint(x: 540, y: 490), controlPoint2: NSPoint(x: 520, y: y - 22))
    p.lineWidth = 40; c.setStroke(); p.stroke()
    c.setFill()
    NSBezierPath(roundedRect: NSRect(x: 650, y: y - 58, width: 176, height: 116), xRadius: 26, yRadius: 26).fill()
}
cream.setFill()
NSBezierPath(roundedRect: NSRect(x: 196, y: 392, width: 230, height: 240), xRadius: 44, yRadius: 44).fill()
orange.setFill()
let bayer = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
for r in 0..<8 { for c in 0..<4 where bayer[r % 4][c] < 15 - c * 4 {
    NSRect(x: 226 + CGFloat(c) * 22, y: 424 + CGFloat(r) * 22, width: 22, height: 22).fill()
} }
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
