// Draws the DMG window background at 2x. Usage: swift dmg_background.swift out.png
// The window reads like the prompter: a line already said, the line to read now, and the next one fading in.
// The app and the Applications folder are words in that line, so their positions here and in make_dmg.sh must agree.
import AppKit

let size = NSSize(width: 700, height: 450), left: CGFloat = 62
let line: CGFloat = 206                     // middle of the current line, from the top; Finder centers the icons on it
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let bounds = NSRect(origin: .zero, size: size)

// Light on purpose: Finder writes the names under the icons in black
NSGradient(colors: [color(0xF4FCFD), color(0xD3EEF3), color(0xA9DCE6)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: bounds, angle: -90)
NSGradient(starting: color(0xFFFFFF, 0.85), ending: color(0xFFFFFF, 0))!
    .draw(fromCenter: NSPoint(x: 270, y: size.height - line), radius: 0, toCenter: NSPoint(x: 270, y: size.height - line), radius: 330, options: [])

/// Text whose middle (half the height of a capital) sits `middle` points from the top.
func write(_ text: String, x: CGFloat = left, middle: CGFloat, size points: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let font = NSFont.systemFont(ofSize: points, weight: weight)
    let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .kern: points > 20 ? points * -0.032 : 0])
    s.draw(at: NSPoint(x: x, y: size.height - middle - font.capHeight / 2 + font.descender))
}
let ink = 0x07303A
write("Thanks for downloading.", middle: 74, size: 46, weight: .bold, color: color(ink, 0.2))
write("Drag", middle: line, size: 58, weight: .bold, color: color(ink))
write("into", x: 367, middle: line, size: 58, weight: .bold, color: color(ink))
write("Then just start talking.", middle: 340, size: 46, weight: .bold, color: color(ink, 0.42))
write("If macOS blocks it the first time, click Open Anyway in System Settings → Privacy & Security.",
      middle: 415, size: 12.5, weight: .medium, color: color(ink, 0.72))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
