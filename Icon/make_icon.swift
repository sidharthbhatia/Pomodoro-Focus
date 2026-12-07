// Draws the toy alarm clock icon. Usage: swift Icon/make_icon.swift <out.png>
import AppKit

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let deep = rgb(0x4E8F74), body = rgb(0x93CFB2), light = rgb(0xBFE6D2), pale = rgb(0xE6F6EC)
let cream = rgb(0xFFFBF0), coral = rgb(0xF2A38C)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
}
func fill(_ path: NSBezierPath, _ color: NSColor) { color.setFill(); path.fill() }
func line(_ a: NSPoint, _ b: NSPoint, _ width: CGFloat, _ color: NSColor) {
    let p = NSBezierPath()
    p.move(to: a); p.line(to: b)
    p.lineWidth = width; p.lineCapStyle = .round
    color.setStroke(); p.stroke()
}
func shadowed(_ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowColor = rgb(0x2F6650).withAlphaComponent(0.28)
    s.shadowBlurRadius = 28; s.shadowOffset = NSSize(width: 0, height: -16)
    s.set(); draw()
    NSGraphicsContext.restoreGraphicsState()
}

// Background tile
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: pale, ending: light)!.draw(in: tile, angle: -90)

// Feet
line(NSPoint(x: 372, y: 288), NSPoint(x: 318, y: 208), 58, deep)
line(NSPoint(x: 652, y: 288), NSPoint(x: 706, y: 208), 58, deep)

// Handle and hammer
let handle = NSBezierPath()
handle.appendArc(withCenter: NSPoint(x: 512, y: 690), radius: 132, startAngle: 35, endAngle: 145)
handle.lineWidth = 34; handle.lineCapStyle = .round
deep.setStroke(); handle.stroke()
line(NSPoint(x: 512, y: 700), NSPoint(x: 512, y: 760), 24, deep)
fill(circle(512, 766, 30), coral)

// Twin bells
for side: CGFloat in [-1, 1] {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: 512 + side * 200, yBy: 672)
    t.rotate(byDegrees: -side * 40)
    t.concat()
    let bell = NSBezierPath()
    bell.appendArc(withCenter: .zero, radius: 108, startAngle: 0, endAngle: 180)
    bell.close()
    shadowed { fill(bell, body) }
    line(NSPoint(x: -108, y: 0), NSPoint(x: 108, y: 0), 24, deep)
    fill(circle(0, 112, 22), deep)
    line(NSPoint(x: -66, y: 42), NSPoint(x: -34, y: 76), 18, pale)
    NSGraphicsContext.restoreGraphicsState()
}

// Case and face
shadowed { fill(circle(512, 468, 270), body) }
fill(circle(512, 468, 232), deep)
fill(circle(512, 468, 214), cream)

// Hour marks
for i in 0..<12 {
    let a = CGFloat(i) * .pi / 6
    let big = i % 3 == 0
    fill(circle(512 + 170 * sin(a), 468 + 170 * cos(a), big ? 15 : 8), big ? deep : body)
}

// Face: rosy cheeks and a smile
fill(circle(424, 420, 24), coral.withAlphaComponent(0.55))
fill(circle(600, 420, 24), coral.withAlphaComponent(0.55))
let smile = NSBezierPath()
smile.appendArc(withCenter: NSPoint(x: 512, y: 412), radius: 44, startAngle: 215, endAngle: 325)
smile.lineWidth = 13; smile.lineCapStyle = .round
deep.setStroke(); smile.stroke()

// Hands at ten past ten
line(NSPoint(x: 512, y: 468), NSPoint(x: 431, y: 530), 30, deep)
line(NSPoint(x: 512, y: 468), NSPoint(x: 633, y: 540), 20, deep)
fill(circle(512, 468, 27), coral)
fill(circle(512, 468, 9), cream)

// Gloss on the case
let gloss = NSBezierPath()
gloss.appendArc(withCenter: NSPoint(x: 512, y: 468), radius: 251, startAngle: 112, endAngle: 158)
gloss.lineWidth = 16; gloss.lineCapStyle = .round
pale.setStroke(); gloss.stroke()

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
