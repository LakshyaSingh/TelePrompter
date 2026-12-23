import AppKit
import GameController
import Carbon.HIToolbox

/// Keyboard remotes, foot pedals, presentation clickers (which send keys) and game controllers.
final class RemoteInput: ObservableObject {
    static let shared = RemoteInput()

    @Published private(set) var lastPressed: String = ""
    @Published private(set) var connected: [String] = []
    /// When set, the next press is captured for this action instead of performing it.
    @Published var capturing: RemoteAction?
    @Published var captureResult: RemoteBinding?

    private var prefs: PrefsStore { .shared }
    private var monitor: Any?

    private init() {
        GCController.shouldMonitorBackgroundEvents = true
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in
            if let c = n.object as? GCController { self?.attach(c) }
            self?.refreshConnected()
        }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.refreshConnected()
        }
        GCController.controllers().forEach(attach)
        GCController.startWirelessControllerDiscovery {}
        refreshConnected()

        // Keys pressed while one of our other windows (settings, popover) is focused.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if self.capturing != nil {
                self.captured(RemoteBinding(kind: .key, code: Int(e.keyCode), name: Self.keyName(e)))
                return nil
            }
            // never steal typing from text fields
            if let r = e.window?.firstResponder, r is NSText || r is NSTextView { return e }
            if e.window is PrompterPanel { return e } // panel handles its own keys
            return self.handle(keyEvent: e) ? nil : e
        }
    }

    private func refreshConnected() {
        connected = GCController.controllers().map { $0.vendorName ?? "Controller" }
    }

    private func attach(_ c: GCController) {
        let profile = c.physicalInputProfile
        for (name, button) in profile.buttons {
            button.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                DispatchQueue.main.async { self?.controllerPressed(name: name, vendor: c.vendorName ?? "Controller") }
            }
        }
    }

    private func controllerPressed(name: String, vendor: String) {
        let binding = RemoteBinding(kind: .controller, code: 0, name: name)
        if capturing != nil { captured(binding); return }
        lastPressed = "\(name) (\(vendor))"
        guard prefs.prefs.remotesEnabled else { return }
        // Game controllers keep working while another app is in front, if the reader is visible.
        guard PrompterWindowController.shared.isVisible else { return }
        perform(for: binding)
    }

    /// Returns true if the key was bound to an action and performed.
    func handle(keyEvent e: NSEvent) -> Bool {
        let binding = RemoteBinding(kind: .key, code: Int(e.keyCode), name: Self.keyName(e))
        lastPressed = binding.name
        guard prefs.prefs.remotesEnabled, !e.modifierFlags.contains(.command) else { return false }
        return perform(for: binding)
    }

    @discardableResult
    private func perform(for binding: RemoteBinding) -> Bool {
        guard let entry = prefs.prefs.bindings.first(where: { $0.value.kind == binding.kind && ($0.value.kind == .key ? $0.value.code == binding.code : $0.value.name == binding.name) }),
              let action = RemoteAction(rawValue: entry.key) else { return false }
        run(action)
        return true
    }

    func run(_ action: RemoteAction) {
        let m = PrompterModel.shared
        switch action {
        case .playPause: m.toggle()
        case .start: m.goStart()
        case .end: m.goEnd()
        case .nextParagraph: m.nextParagraph()
        case .previousParagraph: m.previousParagraph()
        case .nextSentence: m.nextSentence()
        case .previousSentence: m.previousSentence()
        case .toggleMirroring: prefs.prefs.style.mirrorVertical.toggle()
        case .toggleFollowMouse: prefs.prefs.followMouse.toggle()
        }
    }

    private func captured(_ b: RemoteBinding) {
        captureResult = b
    }

    func assign(_ b: RemoteBinding, to action: RemoteAction) {
        // a button can only control one action
        for (k, v) in prefs.prefs.bindings where v == b { prefs.prefs.bindings[k] = nil }
        prefs.prefs.bindings[action.rawValue] = b
    }

    func existingAction(for b: RemoteBinding) -> RemoteAction? {
        prefs.prefs.bindings.first { $0.value == b }.flatMap { RemoteAction(rawValue: $0.key) }
    }

    static func keyName(_ e: NSEvent) -> String {
        switch Int(e.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Escape: return "Escape"
        case kVK_LeftArrow: return "Left Arrow"
        case kVK_RightArrow: return "Right Arrow"
        case kVK_UpArrow: return "Up Arrow"
        case kVK_DownArrow: return "Down Arrow"
        case kVK_PageUp: return "Page Up"
        case kVK_PageDown: return "Page Down"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_Delete: return "Delete"
        case kVK_F1...kVK_F20: return "F-key \(e.keyCode)"
        default:
            let c = e.charactersIgnoringModifiers?.uppercased() ?? ""
            return c.isEmpty || c.unicodeScalars.first!.value < 32 ? "Key \(e.keyCode)" : c
        }
    }
}

// MARK: - Global shortcuts (no Accessibility permission needed)

final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef?] = []
    private var actions: [UInt32: () -> Void] = [:]

    static let playPauseDisplay = "⌥⌘P"
    static let followMouseDisplay = "⌥⌘F"

    func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            DispatchQueue.main.async { HotKeys.shared.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, nil)

        add(id: 1, key: kVK_ANSI_P, mods: optionKey | cmdKey) {
            let m = PrompterModel.shared
            if m.hasScript { m.toggle() }
        }
        add(id: 2, key: kVK_ANSI_F, mods: optionKey | cmdKey) {
            PrefsStore.shared.prefs.followMouse.toggle()
        }
    }

    private func add(id: UInt32, key: Int, mods: Int, action: @escaping () -> Void) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x54505254), id: id) // 'TPRT'
        RegisterEventHotKey(UInt32(key), UInt32(mods), hkID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
        actions[id] = action
    }
}
