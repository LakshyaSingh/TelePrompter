// Draws the DMG window background (640×400 pt at 2x). Usage: swift dmg_background.swift out.png
import AppKit

let size = NSSize(width: 640, height: 400)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 800, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

NSGradient(colors: [NSColor(srgbRed: 0.97, green: 0.99, blue: 1, alpha: 1), NSColor(srgbRed: 0.80, green: 0.91, blue: 0.94, alpha: 1)])!
    .draw(in: NSRect(origin: .zero, size: size), angle: -90)

func centered(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
    let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    s.draw(at: NSPoint(x: (size.width - s.size().width) / 2, y: y))
}
let ink = NSColor(srgbRed: 0.04, green: 0.22, blue: 0.28, alpha: 1)
centered("Drag TelePrompter to Applications", y: 330, font: .systemFont(ofSize: 20, weight: .semibold), color: ink)

// arrow between the two icons
let arrow = NSBezierPath()
arrow.lineWidth = 5; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 284, y: 205)); arrow.line(to: NSPoint(x: 356, y: 205))
arrow.move(to: NSPoint(x: 336, y: 223)); arrow.line(to: NSPoint(x: 356, y: 205)); arrow.line(to: NSPoint(x: 336, y: 187))
NSColor(srgbRed: 0, green: 0.50, blue: 0.60, alpha: 1).setStroke(); arrow.stroke()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
