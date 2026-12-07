// The menu bar version of the toy clock: same colours, fewer details so it reads at 18 pt.
import AppKit

let menuClockIcon: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        func rgb(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        let deep = rgb(0x4E8F74), body = rgb(0x93CFB2), cream = rgb(0xFFFBF0)
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: NSColor) {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
        }
        func line(_ points: [NSPoint], _ width: CGFloat, _ color: NSColor) {
            let p = NSBezierPath()
            p.move(to: points[0])
            points.dropFirst().forEach { p.line(to: $0) }
            p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
            color.setStroke(); p.stroke()
        }
        line([NSPoint(x: 5, y: 3.5), NSPoint(x: 3.5, y: 1.2)], 1.8, body) // feet
        line([NSPoint(x: 13, y: 3.5), NSPoint(x: 14.5, y: 1.2)], 1.8, body)
        dot(3.8, 13.8, 2.7, body) // bells
        dot(14.2, 13.8, 2.7, body)
        dot(9, 8.6, 7.4, body)
        dot(9, 8.6, 5.4, cream)
        line([NSPoint(x: 9, y: 11.9), NSPoint(x: 9, y: 8.6), NSPoint(x: 11.7, y: 8.6)], 1.4, deep) // hands
        return true
    }
    image.accessibilityDescription = "Pomodoro Focus"
    return image
}()
