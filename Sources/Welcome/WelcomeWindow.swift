import AppKit
import SwiftUI

/// Hosts the welcome card on a clear window as large as the screen, so the card can fly to the menu bar icon.
/// Clicks outside the card go to whatever is underneath.
final class WelcomeWindowController: NSObject {
    static let shared = WelcomeWindowController()
    private(set) var window: NSWindow?
    private(set) var model: WelcomeModel?

    var isShowing: Bool { window != nil }

    func show() {
        if isShowing { comeForward(); return }
        guard let screen = StatusController.shared.iconFrame.flatMap({ f in NSScreen.screens.first { $0.frame.contains(f) } }) ?? NSScreen.main else { return }
        let model = WelcomeModel()
        let w = WelcomeWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        w.title = "Welcome to TelePrompter"
        w.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: WelcomeView(model: model, screen: screen.frame))
        host.sizingOptions = []
        w.contentView = host
        w.setFrame(screen.frame, display: true)
        self.model = model
        window = w
        comeForward()
    }

    func comeForward() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Above the menu bar while the card points at the icon.
    func pointAtIcon(_ on: Bool) { window?.level = on ? .statusBar : .normal }

    /// Closing counts as done: it isn't shown again, but Help can bring it back.
    func finish(then action: (() -> Void)? = nil) {
        guard let window else { return }
        PrefsStore.shared.prefs.didOnboard = true
        model?.stopListening()
        self.window = nil
        model = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; window.animator().alphaValue = 0 }) {
            window.orderOut(nil)
            action?()
        }
    }
}

private final class WelcomeWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }   // may cover the menu bar
}
