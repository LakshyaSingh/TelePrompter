import SwiftUI
import AppKit

// MARK: - Enums

enum ScrollingMode: String, Codable, CaseIterable, Identifiable {
    case voice, sound, constant
    var id: String { rawValue }
    var title: String {
        switch self {
        case .voice: "Voice"
        case .sound: "Sound"
        case .constant: "Constant"
        }
    }
    var symbol: String {
        switch self {
        case .voice: "waveform"
        case .sound: "ear"
        case .constant: "speedometer"
        }
    }
    var explanation: String {
        switch self {
        case .voice: "Follows your words. Pause and it waits; skip ahead and it finds you."
        case .sound: "Moves while there's sound and rests in silence. Works in any language, because it doesn't listen for words."
        case .constant: "Rolls at the speed you pick. The microphone stays off."
        }
    }
}

enum TextDirectionChoice: String, Codable, CaseIterable, Identifiable {
    case leftToRight, rightToLeft
    var id: String { rawValue }
    var title: String { self == .leftToRight ? "Left to Right" : "Right to Left" }
}

enum AlignmentChoice: String, Codable, CaseIterable, Identifiable {
    case left, center, right
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        }
    }
    var title: String { rawValue.capitalized }
    var nsAlignment: NSTextAlignment {
        switch self {
        case .left: .left
        case .center: .center
        case .right: .right
        }
    }
}

enum FontChoice: String, Codable, CaseIterable, Identifiable {
    case standard, rounded, serif, mono
    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: "Default (SF Pro)"
        case .rounded: "Rounded (SF Rounded)"
        case .serif: "Serif (New York)"
        case .mono: "Monospaced (SF Mono)"
        }
    }
    func nsFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .regular)
        let design: NSFontDescriptor.SystemDesign
        switch self {
        case .standard: return base
        case .rounded: design = .rounded
        case .serif: design = .serif
        case .mono: design = .monospaced
        }
        if let d = base.fontDescriptor.withDesign(design), let f = NSFont(descriptor: d, size: size) { return f }
        return base
    }
}

struct RGBA: Codable, Equatable, Hashable {
    var r: Double, g: Double, b: Double, a: Double = 1
    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        r = ns.redComponent; g = ns.greenComponent; b = ns.blueComponent; a = ns.alphaComponent
    }
}

enum VoiceCommand: String, Codable, CaseIterable, Identifiable {
    case start, end, nextParagraph, previousParagraph, nextSentence, previousSentence, toggleMirroring, toggleFollowMouse
    var id: String { rawValue }
    var title: String {
        switch self {
        case .start: "Jump to Start"
        case .end: "Jump to End"
        case .nextParagraph: "Next Paragraph"
        case .previousParagraph: "Previous Paragraph"
        case .nextSentence: "Next Sentence"
        case .previousSentence: "Previous Sentence"
        case .toggleMirroring: "Flip for Mirror"
        case .toggleFollowMouse: "Follow the Pointer"
        }
    }
    var defaultPhrase: String {
        switch self {
        case .start: "go start"
        case .end: "go finish"
        case .nextParagraph: "go next"
        case .previousParagraph: "go back"
        case .nextSentence: "next sentence"
        case .previousSentence: "previous sentence"
        case .toggleMirroring: "toggle mirroring"
        case .toggleFollowMouse: "toggle follow mouse"
        }
    }
}

enum RemoteAction: String, Codable, CaseIterable, Identifiable {
    case playPause, start, end, nextParagraph, previousParagraph, nextSentence, previousSentence, toggleMirroring, toggleFollowMouse
    var id: String { rawValue }
    var title: String {
        switch self {
        case .playPause: "Play or Pause"
        case .start: "Jump to Start"
        case .end: "Jump to End"
        case .nextParagraph: "Next Paragraph"
        case .previousParagraph: "Previous Paragraph"
        case .nextSentence: "Next Sentence"
        case .previousSentence: "Previous Sentence"
        case .toggleMirroring: "Flip for Mirror"
        case .toggleFollowMouse: "Follow the Pointer"
        }
    }
}

/// A key or controller button assigned to a remote action.
struct RemoteBinding: Codable, Equatable, Hashable {
    enum Kind: String, Codable { case key, controller }
    var kind: Kind
    var code: Int          // key code for keyboard
    var name: String       // display / controller element name
}

enum MenuBarItem: String, Codable, CaseIterable, Identifiable {
    // Scrolling mode section
    case scrollingMode, speed, sensitivity, language, audioInput, inputLevel, backwardScrolling, voiceCommands
    // Quick settings section
    case presets, fontSize, lineSpacing, paragraphSpacing, sideMargins, activeLine, startAtActiveLine,
         textAlignment, textDirection, fontColor, notch, followMouse, pauseOnHover, solidBackground, mirroring, horizontalMirroring

    var id: String { rawValue }
    var title: String {
        switch self {
        case .scrollingMode: "Scrolling Mode"
        case .speed: "Speed"
        case .sensitivity: "Sensitivity"
        case .language: "Language"
        case .audioInput: "Audio Input"
        case .inputLevel: "Input Level"
        case .backwardScrolling: "Go Back on Repeat"
        case .voiceCommands: "Voice Commands"
        case .presets: "Presets"
        case .fontSize: "Font Size"
        case .lineSpacing: "Line Spacing"
        case .paragraphSpacing: "Paragraph Spacing"
        case .sideMargins: "Side Margins"
        case .activeLine: "Reading Height"
        case .startAtActiveLine: "Open at Reading Height"
        case .textAlignment: "Text Alignment"
        case .textDirection: "Text Direction"
        case .fontColor: "Font Color"
        case .notch: "Sit at the Camera"
        case .followMouse: "Follow Pointer"
        case .pauseOnHover: "Hold on Hover"
        case .solidBackground: "Solid Background"
        case .mirroring: "Mirroring"
        case .horizontalMirroring: "Horizontal Mirroring"
        }
    }
    var symbol: String {
        switch self {
        case .scrollingMode: "waveform"
        case .speed: "speedometer"
        case .sensitivity: "ear"
        case .language: "globe"
        case .audioInput: "mic"
        case .inputLevel: "chart.bar"
        case .backwardScrolling: "arrow.uturn.up"
        case .voiceCommands: "text.bubble"
        case .presets: "slider.horizontal.3"
        case .fontSize: "textformat.size"
        case .lineSpacing: "arrow.up.and.down.text.horizontal"
        case .paragraphSpacing: "text.justify.leading"
        case .sideMargins: "arrow.left.and.right.square"
        case .activeLine: "rectangle.topthird.inset.filled"
        case .startAtActiveLine: "arrow.down.to.line"
        case .textAlignment: "text.alignleft"
        case .textDirection: "arrow.left.arrow.right"
        case .fontColor: "paintpalette"
        case .notch: "camera.metering.center.weighted"
        case .followMouse: "cursorarrow.motionlines"
        case .pauseOnHover: "hand.raised"
        case .solidBackground: "rectangle.fill"
        case .mirroring: "arrow.up.and.down.righttriangle.up.righttriangle.down"
        case .horizontalMirroring: "arrow.left.and.right.righttriangle.left.righttriangle.right"
        }
    }
    /// Shown as an on/off tile in the popover rather than a row.
    var isToggle: Bool {
        switch self {
        case .backwardScrolling, .voiceCommands, .startAtActiveLine, .notch, .followMouse, .pauseOnHover,
             .solidBackground, .mirroring, .horizontalMirroring: true
        default: false
        }
    }
    var subtitle: String? {
        switch self {
        case .inputLevel: "See that your mic is picking you up"
        case .backwardScrolling: "Reread a line and the script returns to it"
        case .voiceCommands: "Say a phrase to move around the script"
        case .presets: "Switch between saved looks"
        case .startAtActiveLine: "Begin further down the window"
        case .notch: "Read from right under the lens"
        case .solidBackground: "Swap the glass for a plain color"
        case .horizontalMirroring: "For viewing in a mirror"
        default: nil
        }
    }
    static let scrollingSection: [MenuBarItem] = [.scrollingMode, .speed, .sensitivity, .language, .audioInput, .inputLevel, .backwardScrolling, .voiceCommands]
    static let quickSection: [MenuBarItem] = [.presets, .fontSize, .lineSpacing, .paragraphSpacing, .sideMargins, .activeLine, .startAtActiveLine, .textAlignment, .textDirection, .fontColor, .notch, .followMouse, .pauseOnHover, .solidBackground, .mirroring, .horizontalMirroring]
    static let defaults: Set<MenuBarItem> = [.scrollingMode, .speed, .sensitivity, .audioInput, .presets, .fontSize, .activeLine, .notch, .followMouse, .pauseOnHover, .solidBackground]
}

// MARK: - Appearance & scrolling settings (the part captured by presets)

struct PrompterStyle: Codable, Equatable {
    var textDirection: TextDirectionChoice = .leftToRight
    var alignment: AlignmentChoice = .left
    var font: FontChoice = .rounded
    var fontSize: Double = 18
    var lineSpacing: Double = 100        // percent
    var paragraphSpacing: Double = 4     // pt
    var sideMargins: Double = 12         // pt
    var activeLine: Double = 20          // percent from top
    var startAtActiveLine = false
    var incrementalScrolling = true
    var mirrorVertical = false
    var mirrorHorizontal = false
    var fontColor: RGBA = .white
    var solidBackground = false
    var backgroundOpacity: Double = 90   // percent
    var backgroundColor: RGBA = .black
    var mode: ScrollingMode = .voice
    var speed: Double = 3.5              // words per second
    var sensitivity: Double = 75         // percent
    var pauseOnHover = true
}

struct Prefs: Codable, Equatable {
    var style = PrompterStyle()
    var hideFromCapture = true
    var removeEmptyLines = true
    var rememberFrame = false
    var savedFrame: String? = nil
    var followMouse = false
    var showDockIcon = false
    var language: String = "auto"        // "auto" or locale identifier
    var backwardScrolling = false
    var listeningRange: Double = 150
    var showListeningRange = false
    var voiceCommandsEnabled = false
    var phrases: [String: [String: String]] = [:]  // language code -> command -> phrase
    var audioDeviceUID: String = ""       // empty = system default
    var menuBarItems: Set<MenuBarItem> = MenuBarItem.defaults
    var remotesEnabled = false
    var bindings: [String: RemoteBinding] = [:]
    var hideDemo = false
    var controlsHidden = false
    var didOnboard = false
    var showProgress = true
    var inNotch = false
    var notchWidth: Double = 480
    var notchHeight: Double = 220        // below the camera
    var checkForUpdates = true
}

// MARK: - Store

final class PrefsStore: ObservableObject {
    static let shared = PrefsStore()
    private let key = "prefs.v1"

    @Published var prefs: Prefs {
        didSet { if prefs != oldValue { save() } }
    }

    var style: PrompterStyle {
        get { prefs.style }
        set { prefs.style = newValue }
    }

    private init() {
        prefs = PrefsStore.load(key: "prefs.v1")
    }

    /// Decodes stored prefs on top of defaults so newly added keys keep their default values.
    private static func load(key: String) -> Prefs {
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defData = try? JSONEncoder().encode(Prefs()),
              var merged = try? JSONSerialization.jsonObject(with: defData) as? [String: Any]
        else { return Prefs() }
        merge(&merged, stored)
        if let mergedData = try? JSONSerialization.data(withJSONObject: merged),
           var p = try? JSONDecoder().decode(Prefs.self, from: mergedData) {
            // Added in 1.2: people who already chose their menu items should still discover it.
            if stored["inNotch"] == nil { p.menuBarItems.insert(.notch) }
            return p
        }
        return Prefs()
    }

    private static func merge(_ base: inout [String: Any], _ over: [String: Any]) {
        for (k, v) in over {
            if var b = base[k] as? [String: Any], let o = v as? [String: Any], k == "style" {
                merge(&b, o); base[k] = b
            } else {
                base[k] = v
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: key) }
    }

    func restoreDefaults() {
        var fresh = Prefs()
        fresh.didOnboard = true
        prefs = fresh
    }

    func resetFontAndSpacing() {
        let d = PrompterStyle()
        prefs.style.font = d.font
        prefs.style.fontSize = d.fontSize
        prefs.style.lineSpacing = d.lineSpacing
        prefs.style.paragraphSpacing = d.paragraphSpacing
        prefs.style.sideMargins = d.sideMargins
    }

    // Phrases
    func phrase(for command: VoiceCommand, language: String) -> String {
        prefs.phrases[language]?[command.rawValue] ?? command.defaultPhrase
    }
    func setPhrase(_ phrase: String, for command: VoiceCommand, language: String) {
        var map = prefs.phrases[language] ?? [:]
        map[command.rawValue] = phrase
        prefs.phrases[language] = map
    }
    func resetPhrases(language: String) { prefs.phrases[language] = nil }
}
