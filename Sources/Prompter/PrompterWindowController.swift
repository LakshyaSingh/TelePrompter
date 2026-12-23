import AppKit
import SwiftUI
import Combine

final class PrompterPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) == true { return }
        super.keyDown(with: event)
    }
    override func cancelOperation(_ sender: Any?) {
        _ = keyHandler?(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                         context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                         isARepeat: false, keyCode: 53)!)
    }
}

/// Owns the floating teleprompter panel: placement, full screen, follow-mouse, capture visibility.
final class PrompterWindowController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PrompterWindowController()

    @Published private(set) var isFullScreen = false
    private var panel: PrompterPanel?
    private var frameBeforeFullScreen: NSRect?
    private var followTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let model = PrompterModel.shared
    private var prefs: PrefsStore { .shared }

    var isVisible: Bool { panel?.isVisible ?? false }

    override init() {
        super.init()
        prefs.$prefs.sink { [weak self] p in
            DispatchQueue.main.async { self?.apply(prefs: p) }
        }.store(in: &cancellables)
    }

    func open(script: Script) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        model.open(script)
        if !panel.isVisible {
            panel.setFrame(initialFrame(), display: true)
        }
        panel.orderFrontRegardless()
        apply(prefs: prefs.prefs)
    }

    func close() {
        saveFrame()
        model.close()
        panel?.orderOut(nil)
        if isFullScreen { isFullScreen = false; frameBeforeFullScreen = nil }
    }

    func toggleFullScreen() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        if isFullScreen {
            panel.setFrame(frameBeforeFullScreen ?? initialFrame(), display: true, animate: true)
            isFullScreen = false
        } else {
            frameBeforeFullScreen = panel.frame
            panel.setFrame(screen.frame, display: true, animate: true)
            isFullScreen = true
        }
    }

    // MARK: Panel

    private func makePanel() -> PrompterPanel {
        let p = PrompterPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 260),
                              styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        p.titlebarAppearsTransparent = true
        p.titleVisibility = .hidden
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { p.standardWindowButton($0)?.isHidden = true }
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.minSize = NSSize(width: 300, height: 140)
        p.becomesKeyOnlyIfNeeded = true
        p.delegate = self
        p.appearance = NSAppearance(named: .darkAqua)
        p.title = "TelePrompter"
        let host = NSHostingView(rootView: PrompterView(model: model, controller: self))
        host.autoresizingMask = [.width, .height]
        host.sizingOptions = []          // the user owns the window size; content never stretches it
        p.contentView = host
        p.keyHandler = { [weak self] e in self?.handleKey(e) ?? false }
        return p
    }

    private func initialFrame() -> NSRect {
        if prefs.prefs.rememberFrame, let s = prefs.prefs.savedFrame {
            let r = NSRectFromString(s)
            if r.width > 100, NSScreen.screens.contains(where: { $0.frame.intersects(r) }) { return r }
        }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let size = NSSize(width: 480, height: 260)
        return NSRect(x: vf.midX - size.width / 2, y: vf.maxY - size.height - 8, width: size.width, height: size.height)
    }

    private func saveFrame() {
        guard let panel, prefs.prefs.rememberFrame, !isFullScreen, panel.isVisible else { return }
        prefs.prefs.savedFrame = NSStringFromRect(panel.frame)
    }

    func windowDidMove(_ notification: Notification) { saveFrameDebounced() }
    func windowDidResize(_ notification: Notification) { saveFrameDebounced() }
    private var saveWork: DispatchWorkItem?
    private func saveFrameDebounced() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveFrame() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    private func apply(prefs p: Prefs) {
        guard let panel else { return }
        panel.sharingType = p.hideFromCapture ? .none : .readOnly
        if p.followMouse && followTimer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.followMouseStep() }
            RunLoop.main.add(t, forMode: .common)
            followTimer = t
        } else if !p.followMouse {
            followTimer?.invalidate()
            followTimer = nil
        }
    }

    /// The prompter hangs just below the pointer. Hold Option to keep it still.
    private func followMouseStep() {
        guard let panel, panel.isVisible, !isFullScreen, !model.isEditing else { return }
        if NSEvent.modifierFlags.contains(.option) { return }
        if NSEvent.pressedMouseButtons != 0 { return }
        let m = NSEvent.mouseLocation
        let size = panel.frame.size
        var origin = NSPoint(x: m.x - size.width / 2, y: m.y - size.height - 22)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) }) {
            let vf = screen.visibleFrame
            origin.x = min(max(origin.x, vf.minX), vf.maxX - size.width)
            origin.y = min(max(origin.y, vf.minY), vf.maxY - size.height)
        }
        let cur = panel.frame.origin
        // light smoothing keeps it fluid without lagging
        let next = NSPoint(x: cur.x + (origin.x - cur.x) * 0.5, y: cur.y + (origin.y - cur.y) * 0.5)
        if abs(next.x - cur.x) > 0.3 || abs(next.y - cur.y) > 0.3 { panel.setFrameOrigin(next) }
    }

    // MARK: Keyboard

    private func handleKey(_ e: NSEvent) -> Bool {
        guard !model.isEditing else {
            if e.keyCode == 53 { model.cancelEditing(); return true }
            return false
        }
        if RemoteInput.shared.handle(keyEvent: e) { return true }
        let cmd = e.modifierFlags.contains(.command)
        switch e.keyCode {
        case 49: model.toggle(); return true                         // space
        case 53: if isFullScreen { toggleFullScreen() }; return true // esc
        case 126: model.previousSentence(); return true              // up
        case 125: model.nextSentence(); return true                  // down
        case 123: model.previousParagraph(); return true             // left
        case 124: model.nextParagraph(); return true                 // right
        case 115: model.goStart(); return true                       // home
        case 119: model.goEnd(); return true                         // end
        default: break
        }
        if cmd, let c = e.charactersIgnoringModifiers {
            if c == "=" || c == "+" { prefs.prefs.style.fontSize = min(160, prefs.prefs.style.fontSize + 2); return true }
            if c == "-" { prefs.prefs.style.fontSize = max(10, prefs.prefs.style.fontSize - 2); return true }
            if c == "e" { model.beginEditing(); return true }
            if c == "w" { close(); return true }
        }
        return false
    }
}
