import Foundation

struct Script: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var created = Date()
    var modified = Date()
    var isDemo = false

    var title: String {
        let clean = text.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Untitled Script" : clean
    }
    var wordCount: Int { text.split(whereSeparator: { $0.isWhitespace }).count }
}

enum DemoScript {
    static let id = UUID(uuidString: "00000000-0000-0000-0000-00000000D3E0")!
    static let text = """
    [Deep breath. Read this aloud whenever you're ready]
    Hi there. You're reading from TelePrompter, and it's keeping up with you right now.
    Notice how each word dims once you've said it? That's your place in the script.
    Try pausing for a moment. [count to three] See, nothing ran away from you.
    Now go off script for a second. Tell me what you had for breakfast, then come back to this line. I'll find you.
    Anything written in brackets is a note to yourself. [look at the camera] You see it, but you don't have to say it.
    If you lose your place, click a word. If you want to look ahead, use two fingers on the trackpad.
    People on your video call can't see this window, so your notes stay yours.
    Ready for your own words? Copy them, open the quotation mark in the menu bar, and press Start from Clipboard.
    [smile] You've got this.
    """
    static var script: Script { Script(id: id, text: text, created: .distantPast, modified: .distantPast, isDemo: true) }
}

/// Persistent script library (up to 100 scripts), stored as JSON in Application Support.
final class ScriptLibrary: ObservableObject {
    static let shared = ScriptLibrary()
    static let maxScripts = 100

    @Published private(set) var scripts: [Script] = []

    private var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TelePrompter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("scripts.json")
    }

    private init() {
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([Script].self, from: data) {
            scripts = s.filter { !$0.isDemo }
        }
    }

    /// Scripts sorted most recent first, with the demo at the end unless hidden.
    func visibleScripts(hideDemo: Bool) -> [Script] {
        let sorted = scripts.sorted { $0.modified > $1.modified }
        return hideDemo ? sorted : sorted + [DemoScript.script]
    }

    func script(id: UUID) -> Script? {
        id == DemoScript.id ? DemoScript.script : scripts.first { $0.id == id }
    }

    @discardableResult
    func add(text: String) -> Script {
        let s = Script(text: text)
        scripts.insert(s, at: 0)
        if scripts.count > Self.maxScripts {
            scripts = Array(scripts.sorted { $0.modified > $1.modified }.prefix(Self.maxScripts))
        }
        StatsStore.shared.scriptsCreated += 1
        persist()
        return s
    }

    func update(id: UUID, text: String) {
        guard let i = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[i].text = text
        scripts[i].modified = Date()
        persist()
    }

    func touch(id: UUID) {
        guard let i = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[i].modified = Date()
        persist()
    }

    func delete(id: UUID) {
        scripts.removeAll { $0.id == id }
        persist()
    }

    func deleteAll() {
        scripts.removeAll()
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(scripts) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - Presets

struct SettingsPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var style: PrompterStyle
}

final class PresetStore: ObservableObject {
    static let shared = PresetStore()
    @Published var presets: [SettingsPreset] {
        didSet { save() }
    }
    private let key = "presets.v1"

    private init() {
        if let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode([SettingsPreset].self, from: d) {
            presets = p
        } else {
            presets = [SettingsPreset(name: "Default", style: PrompterStyle())]
        }
    }
    private func save() {
        if let d = try? JSONEncoder().encode(presets) { UserDefaults.standard.set(d, forKey: key) }
    }
    func add(name: String, style: PrompterStyle) {
        presets.append(SettingsPreset(name: name, style: style))
    }
    func apply(_ preset: SettingsPreset) {
        PrefsStore.shared.style = preset.style
    }
    func delete(_ preset: SettingsPreset) {
        presets.removeAll { $0.id == preset.id }
    }
    func rename(_ preset: SettingsPreset, to name: String) {
        if let i = presets.firstIndex(where: { $0.id == preset.id }) { presets[i].name = name }
    }
}

// MARK: - Stats

final class StatsStore: ObservableObject {
    static let shared = StatsStore()
    @Published var wordsSpoken: Int { didSet { UserDefaults.standard.set(wordsSpoken, forKey: "stats.words") } }
    @Published var scriptsCreated: Int { didSet { UserDefaults.standard.set(scriptsCreated, forKey: "stats.scripts") } }

    private init() {
        wordsSpoken = UserDefaults.standard.integer(forKey: "stats.words")
        scriptsCreated = UserDefaults.standard.integer(forKey: "stats.scripts")
    }

    struct Milestone: Identifiable { let words: Int; let title: String; var id: Int { words } }
    static let milestones: [Milestone] = [
        .init(words: 50, title: "Mic check"),
        .init(words: 100, title: "Warmed up"),
        .init(words: 1_000, title: "Opening night"),
        .init(words: 10_000, title: "Keynote material"),
        .init(words: 20_000, title: "Longer than a TED talk. Much longer."),
        .init(words: 50_000, title: "You just read a novel aloud"),
        .init(words: 100_000, title: "Voice of a generation"),
        .init(words: 200_000, title: "Drink some water"),
        .init(words: 500_000, title: "The camera is nervous around you"),
    ]
}
