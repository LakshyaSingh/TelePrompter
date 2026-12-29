import AppKit
import SwiftUI
import Combine

final class PrompterPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    /// Lets the panel reach the very top of the screen; normally windows are kept below the menu bar.
    var mayCoverMenuBar = false
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        mayCoverMenuBar ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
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
    /// Set while the prompter sits at the camera; nil when it floats.
    @Published private(set) var placement: CameraPlacement?
    /// How far it has come out of the camera area, 0...1. Animated by the view.
    @Published private(set) var reveal = 1.0
    @Published private(set) var contentShown = true
    private var motion = 0      // identifies the latest open or close, so an older one doesn't finish late
    private var floatingFrame: NSRect?
    private var atCamera = false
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
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.placeAtCamera() }
            .store(in: &cancellables)
    }

    func open(script: Script) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        model.open(script)
        if !panel.isVisible && !prefs.prefs.inNotch {
            panel.setFrame(initialFrame(), display: true)
        }
        let arriving = !panel.isVisible || reveal < 1
        apply(prefs: prefs.prefs)
        placeAtCamera()
        if atCamera && arriving { emerge() } else { panel.orderFrontRegardless() }
    }

    func close() {
        saveFrame()
        model.close()
        if atCamera && !isFullScreen && panel?.isVisible == true { retreat(); return }
        panel?.orderOut(nil)
        if isFullScreen { isFullScreen = false; frameBeforeFullScreen = nil }
    }

    func toggleFullScreen() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        if isFullScreen {
            isFullScreen = false
            if atCamera { placeAtCamera(); panel.hasShadow = !isIsland } else { panel.setFrame(frameBeforeFullScreen ?? initialFrame(), display: true, animate: true) }
        } else {
            frameBeforeFullScreen = panel.frame
            placement = nil
            limitSize(of: panel, to: nil)
            panel.hasShadow = true
            isFullScreen = true     // before the animation, which counts as a resize
            panel.setFrame(screen.frame, display: true, animate: true)
        }
    }

    // MARK: Panel

    private func makePanel() -> PrompterPanel {
        let p = PrompterPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 260),
                              // Never changed afterwards: switching styles makes AppKit rebuild the view tree
                              styleMask: [.borderless, .resizable, .nonactivatingPanel],
                              backing: .buffered, defer: false)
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

    // MARK: At the camera

    private func setAtCamera(_ on: Bool) {
        guard let panel else { return }
        if isFullScreen { isFullScreen = false; panel.setFrame(frameBeforeFullScreen ?? initialFrame(), display: false) }
        if on && panel.isVisible { floatingFrame = panel.frame }
        atCamera = on
        panel.mayCoverMenuBar = on
        panel.isMovable = !on
        panel.isMovableByWindowBackground = !on
        panel.level = on ? .statusBar : .floating
        if on {
            placeAtCamera()
            if panel.isVisible { emerge() }
        } else {
            motion += 1
            reveal = 1
            retreating = false
            contentShown = true
            panel.hasShadow = true
            limitSize(of: panel, to: nil)
            placement = nil
            panel.setFrame(floatingFrame ?? initialFrame(), display: true)
        }
    }

    private func placeAtCamera() {
        guard atCamera, !isFullScreen, let panel,
              let place = CameraPlacement.current(body: CGSize(width: prefs.prefs.notchWidth, height: prefs.prefs.notchHeight)) else { return }
        placement = place
        limitSize(of: panel, to: isIsland ? place.frame.size : nil)
        panel.setFrame(place.frame, display: true)
        panel.invalidateShadow()
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private var retreating = false
    private var isIsland: Bool { if case .island = placement?.area { true } else { false } }

    /// At an island the window is larger than the card, so the card's own edges resize it and the window's don't.
    private func limitSize(of panel: NSPanel, to size: NSSize?) {
        panel.minSize = size ?? NSSize(width: 300, height: 140)
        panel.maxSize = size ?? NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    }

    /// Called while an edge of the card is dragged. It stays centered under the camera.
    func resizeAtIsland(to size: CGSize) {
        guard atCamera, !isFullScreen, let screen = panel?.screen else { return }
        prefs.prefs.notchWidth = min(max(400, size.width), screen.frame.width - 40)
        prefs.prefs.notchHeight = min(max(140, size.height), screen.frame.height * 0.8)
        placeAtCamera()
    }
    var cameraSize: CGSize { CGSize(width: prefs.prefs.notchWidth, height: prefs.prefs.notchHeight) }

    /// Comes out of the camera area: first the shape, then the text.
    private func emerge() {
        guard let panel else { return }
        motion += 1
        let current = motion
        panel.hasShadow = false         // a window shadow can't keep up with a moving outline
        if !retreating || !isIsland {   // reopened while closing: carry on from where it is
            contentShown = false
            reveal = reduceMotion ? 1 : 0
        }
        retreating = false
        panel.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.motion == current else { return }
            if self.isIsland {
                // Measured from Spotlight opening out of the island
                withAnimation(.spring(response: 0.36, dampingFraction: 0.74)) { self.reveal = 1 }
                withAnimation(.easeOut(duration: 0.24).delay(self.reduceMotion ? 0 : 0.06)) { self.contentShown = true }
                return
            }
            withAnimation(.spring(duration: 0.62, bounce: 0)) { self.reveal = 1 }
            withAnimation(.easeOut(duration: 0.22).delay(self.reduceMotion ? 0 : 0.34)) { self.contentShown = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
            guard let self, self.motion == current, !self.isIsland else { return }     // the island's card draws its own
            panel.hasShadow = true
            panel.invalidateShadow()
        }
    }

    /// Goes back into the camera area, then hides the window.
    private func retreat() {
        guard let panel else { return }
        motion += 1
        let current = motion
        panel.hasShadow = false
        retreating = true
        if isIsland {
            withAnimation(.easeOut(duration: 0.17)) { contentShown = false }
            if !reduceMotion { withAnimation(.spring(response: 0.32, dampingFraction: 0.92)) { reveal = 0 } }
        } else {
            withAnimation(.easeOut(duration: 0.12)) { contentShown = false }
            if !reduceMotion { withAnimation(.easeIn(duration: 0.3).delay(0.05)) { reveal = 0 } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.18 : 0.37)) { [weak self] in
            guard let self, self.motion == current else { return }
            self.retreating = false
            panel.orderOut(nil)
        }
    }

    /// Keeps the new size, and centers the panel under the camera again.
    func windowDidEndLiveResize(_ notification: Notification) {
        guard atCamera, !isFullScreen, !isIsland, let panel else { return }
        prefs.prefs.notchWidth = max(400, panel.frame.width)
        prefs.prefs.notchHeight = max(140, panel.frame.height - (placement?.bodyTop ?? 0))
        placeAtCamera()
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
        guard let panel, prefs.prefs.rememberFrame, !isFullScreen, !atCamera, panel.isVisible else { return }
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
        if p.inNotch != atCamera { setAtCamera(p.inNotch) }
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
        guard let panel, panel.isVisible, !isFullScreen, !atCamera, !model.isEditing else { return }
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
