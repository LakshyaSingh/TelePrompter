import AppKit
import SwiftUI

final class StatusController: NSObject {
    static let shared = StatusController()
    private var item: NSStatusItem?
    private let popover = NSPopover()

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.menuBarImage()
            button.target = self
            button.action = #selector(toggle(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "TelePrompter"
        }
        self.item = item
        popover.behavior = .transient
        popover.animates = true
        popover.hasFullSizeContent = true       // the background reaches into the arrow
        let host = NSHostingController(rootView: MenuBarView())
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
    }

    /// Template version of the app icon's opening quotation mark (same curves as Scripts/make_icon.py,
    /// set slightly further apart so the two halves stay separate at this size).
    static func menuBarImage() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let cy = 606.0, r = 144.0, stroke = 64.0
            let fit = NSAffineTransform()
            fit.translateX(by: 9, yBy: 9)
            fit.scale(by: 16.5 / 756)
            fit.translateX(by: -512, yBy: -525)
            fit.concat()
            NSColor.black.set()
            for cx in [310.0, 714.0] {
                let mark = NSBezierPath()
                mark.move(to: NSPoint(x: cx + 96, y: cy - 306))
                mark.curve(to: NSPoint(x: cx - r, y: cy), controlPoint1: NSPoint(x: cx - 70, y: cy - 250), controlPoint2: NSPoint(x: cx - r, y: cy - 124))
                mark.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: r, startAngle: 180, endAngle: -90, clockwise: true)
                mark.curve(to: NSPoint(x: cx + 106, y: cy - 292), controlPoint1: NSPoint(x: cx + 8, y: cy - 206), controlPoint2: NSPoint(x: cx + 46, y: cy - 262))
                mark.close()
                mark.lineWidth = stroke
                mark.lineJoinStyle = .round
                mark.fill()
                mark.stroke()
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Where the icon is on screen, or nil when a full menu bar or the notch hides it.
    var iconFrame: NSRect? {
        guard let window = item?.button?.window, window.isVisible, window.occlusionState.contains(.visible),
              let screen = window.screen, screen.frame.contains(window.frame) else { return nil }
        if let right = screen.auxiliaryTopRightArea, window.frame.minX < right.minX { return nil }
        return window.frame
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        WelcomeWindowController.shared.finish()      // finding the icon is the last thing it teaches
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func closePopover() {
        if popover.isShown { popover.performClose(nil) }
    }
}
