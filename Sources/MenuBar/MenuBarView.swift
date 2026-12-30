import SwiftUI
import AppKit

enum AppActions {
    static func startFromClipboard() {
        guard let s = NSPasteboard.general.string(forType: .string),
              !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            let a = NSAlert()
            a.messageText = "Clipboard is empty"
            a.informativeText = "Copy the text you want to read, then try again."
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
            return
        }
        start(text: s)
    }

    static func start(text: String) {
        let script = ScriptLibrary.shared.add(text: text)
        launch(script)
    }

    static func chooseFile() {
        StatusController.shared.closePopover()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = DocumentImporter.contentTypes
        panel.message = "Choose a script: Word, PDF, Markdown or text, or a PowerPoint file for its speaker notes."
        panel.prompt = "Start"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { open(file: url) }
    }

    /// Reads the file in the background, then starts prompting.
    static func open(file url: URL) {
        Task.detached(priority: .userInitiated) {
            let result = Result { try DocumentImporter.text(from: url) }
            await MainActor.run {
                switch result {
                case .success(let text): start(text: text)
                case .failure(let error):
                    let a = NSAlert()
                    a.messageText = "Couldn't open this file"
                    a.informativeText = error.localizedDescription
                    NSApp.activate(ignoringOtherApps: true)
                    a.runModal()
                }
            }
        }
    }

    /// Handles files dropped on one of our windows.
    static func drop(_ urls: [URL]) -> Bool {
        guard let url = urls.first(where: \.isFileURL) else { return false }
        open(file: url)
        return true
    }

    static func launch(_ script: Script) {
        StatusController.shared.closePopover()
        PrompterWindowController.shared.open(script: script)
    }

    static func copy(_ script: Script) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(script.text, forType: .string)
    }

    static func openSettings(page: SettingsPage? = nil) {
        StatusController.shared.closePopover()
        SettingsWindowController.shared.show(page: page)
    }

    static func relativeDate(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: Date())
    }
}

struct MenuBarView: View {
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject var library = ScriptLibrary.shared
    @ObservedObject var model = PrompterModel.shared
    @ObservedObject var updates = UpdateChecker.shared

    static let width: CGFloat = 332

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let version = updates.newVersion {
                Button { updates.check() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.brand)
                        Text("Version \(version) is available").font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text("Update").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.brand)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.brand.opacity(0.14)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button(action: AppActions.startFromClipboard) {
                    Label("Start from Clipboard", systemImage: "doc.on.clipboard.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.brand)
                .help("Copy any text, then click to start prompting.")
                Button(action: AppActions.chooseFile) {
                    Image(systemName: "folder").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.glass)
                .help("Open a file: Word, PDF, PowerPoint notes, Markdown or text")
                .accessibilityLabel("Open file")
            }
            .controlSize(.extraLarge)

            if visibleItems.contains(.scrollingMode) { ModePicker(mode: $store.prefs.style.mode) }

            if !rows.isEmpty {
                Card {
                    VStack(spacing: 10) { ForEach(rows) { QuickControlRow(item: $0) } }
                }
            }
            if !tiles.isEmpty {
                // two per line; a leftover tile takes the full width
                VStack(spacing: 8) {
                    ForEach(Array(stride(from: 0, to: tiles.count, by: 2)), id: \.self) { i in
                        HStack(spacing: 8) {
                            ForEach(tiles[i..<min(i + 2, tiles.count)]) { QuickToggleTile(item: $0) }
                        }
                        .fixedSize(horizontal: false, vertical: true)   // both tiles take the taller one's height
                    }
                }
            }
            recent.padding(.top, 2)
        }
        .padding(14)
        .frame(width: Self.width)
        // The popover's glass alone lets a dark window behind it swallow the text, so only a hint of it shows through
        .background { Color(nsColor: .windowBackgroundColor).opacity(0.9).ignoresSafeArea() }
    }

    private var rows: [MenuBarItem] {
        visibleItems.filter { !$0.isToggle && $0 != .scrollingMode }
    }
    private var tiles: [MenuBarItem] { visibleItems.filter(\.isToggle) }

    private var visibleItems: [MenuBarItem] {
        let all = MenuBarItem.scrollingSection + MenuBarItem.quickSection
        return all.filter { item in
            guard store.prefs.menuBarItems.contains(item) else { return false }
            let mode = store.prefs.style.mode
            switch item {
            case .speed: return mode != .voice
            case .sensitivity: return mode == .sound
            case .language, .backwardScrolling, .voiceCommands: return mode == .voice
            case .audioInput, .inputLevel: return mode != .constant
            case .pauseOnHover: return mode != .voice
            default: return true
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("TelePrompter").font(.system(size: 14, weight: .semibold))
                HStack(spacing: 5) {
                    Circle().fill(model.isPlaying ? Color.green : Color.secondary.opacity(0.6)).frame(width: 6, height: 6)
                    Text(!model.hasScript ? "Ready" : model.isPlaying ? "Prompting" : "Paused")
                        .font(.system(size: 11)).foregroundStyle(Color.quiet)
                }
            }
            Spacer()
            HeaderButton(symbol: "gearshape", help: "Settings") { AppActions.openSettings() }
            HeaderButton(symbol: "power", help: "Quit TelePrompter") { NSApp.terminate(nil) }
        }
    }

    private var recent: some View {
        let scripts = Array(library.visibleScripts(hideDemo: store.prefs.hideDemo).prefix(4))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.quiet)
                Spacer()
                Button("Show All") { AppActions.openSettings(page: .scripts) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.brand)
            }
            if scripts.isEmpty {
                Text("Nothing here yet.")
                    .font(.system(size: 12)).foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Card(padding: 4) {
                    VStack(spacing: 0) { ForEach(scripts) { RecentScriptRow(script: $0) } }
                }
            }
        }
    }
}

struct HeaderButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary.opacity(hover ? 1 : 0.7))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.primary.opacity(hover ? 0.13 : 0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct RecentScriptRow: View {
    let script: Script
    @ObservedObject var store = PrefsStore.shared
    @State private var hover = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: script.isDemo ? "sparkles" : "doc.text")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(script.isDemo ? Color.brand : Color.quiet)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(script.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if script.isDemo { DemoBadge() }
                }
                Text(script.isDemo ? "\(script.wordCount) words" : "\(AppActions.relativeDate(script.modified)) · \(script.wordCount) words")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.quiet)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                RowIconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy to clipboard") {
                    AppActions.copy(script)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                }
                if script.isDemo {
                    RowIconButton(symbol: "eye.slash", help: "Hide demo script") { store.prefs.hideDemo = true }
                } else {
                    RowIconButton(symbol: "trash", help: "Delete") { ScriptLibrary.shared.delete(id: script.id) }
                }
            }
            .opacity(hover ? 1 : 0.35)
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(hover ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onTapGesture { AppActions.launch(script) }
        .help("Click to start prompting")
    }
}

struct RowIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hover ? .primary : .secondary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.primary.opacity(hover ? 0.1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct DemoBadge: View {
    var body: some View {
        Text("DEMO")
            .font(.system(size: 8.5, weight: .bold))
            .tracking(0.4)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(Color.brand.opacity(0.18)))
            .foregroundStyle(Color.brand)
    }
}

// MARK: - Quick controls (shared by popover)

struct QuickControlRow: View {
    let item: MenuBarItem
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject var model = PrompterModel.shared
    @ObservedObject var presets = PresetStore.shared

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: item.symbol)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                .frame(width: 18)
            Text(item.title).font(.system(size: 12.5)).fixedSize()
            control.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(minHeight: 22)
        .controlSize(.small)
    }

    @ViewBuilder private var control: some View {
        let s = $store.prefs.style
        switch item {
        case .speed:
            CompactSlider(value: s.speed, range: 0.5...10, step: 0.1, format: { String(format: "%.1f w/s", $0) })
        case .sensitivity:
            CompactSlider(value: s.sensitivity, range: 0...100, step: 1, format: { "\(Int($0))%" })
        case .language:
            ValueMenu(title: item.title, value: store.prefs.language == "auto" ? "Automatic" : Languages.displayName(Locale(identifier: store.prefs.language))) {
                LanguageMenuItems(model: model)
            }
        case .audioInput:
            ValueMenu(title: item.title, value: AudioDevices.device(uid: store.prefs.audioDeviceUID)?.name ?? "System Default") { MicrophoneMenuItems() }
        case .inputLevel:
            LiveLevelMeter(meter: model.audio.meter).frame(width: CompactSlider.width)
        case .presets:
            let current = presets.presets.first { $0.style == store.prefs.style }
            ValueMenu(title: item.title, value: current?.name ?? "Custom") {
                Picker("Presets", selection: Binding<UUID?>(
                    get: { current?.id },
                    set: { id in
                        if let id, let p = presets.presets.first(where: { $0.id == id }) { presets.apply(p) }
                    })) {
                    ForEach(presets.presets) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.inline).labelsHidden()
            }
        case .fontSize:
            CompactSlider(value: s.fontSize, range: 10...160, step: 1, format: { "\(Int($0)) pt" })
        case .lineSpacing:
            CompactSlider(value: s.lineSpacing, range: 60...120, step: 5, format: { "\(Int($0))%" })
        case .paragraphSpacing:
            CompactSlider(value: s.paragraphSpacing, range: 0...20, step: 1, format: { "\(Int($0)) pt" })
        case .sideMargins:
            CompactSlider(value: s.sideMargins, range: 0...100, step: 1, format: { "\(Int($0)) pt" })
        case .activeLine:
            CompactSlider(value: s.activeLine, range: 0...80, step: 1, format: { "\(Int($0))%" })
        case .textAlignment:
            Picker("", selection: s.alignment) {
                ForEach(AlignmentChoice.allCases) { Image(systemName: $0.symbol).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize().tint(.brand)
        case .textDirection:
            ValueMenu(title: item.title, value: store.prefs.style.textDirection.title) {
                Picker("Text Direction", selection: s.textDirection) { ForEach(TextDirectionChoice.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.inline).labelsHidden()
            }
        case .fontColor:
            FontColorPicker(color: s.fontColor)
        default:
            EmptyView()   // the mode picker and on/off tiles are drawn separately
        }
    }
}

/// An on/off setting as a compact tile that lights up when enabled.
struct QuickToggleTile: View {
    let item: MenuBarItem
    @ObservedObject var store = PrefsStore.shared
    @State private var hover = false

    private var isOn: Binding<Bool> {
        switch item {
        case .backwardScrolling: $store.prefs.backwardScrolling
        case .voiceCommands: $store.prefs.voiceCommandsEnabled
        case .notch: $store.prefs.inNotch
        case .followMouse: $store.prefs.followMouse
        case .startAtActiveLine: $store.prefs.style.startAtActiveLine
        case .pauseOnHover: $store.prefs.style.pauseOnHover
        case .solidBackground: $store.prefs.style.solidBackground
        case .mirroring: $store.prefs.style.mirrorVertical
        case .horizontalMirroring: $store.prefs.style.mirrorHorizontal
        default: .constant(false)
        }
    }

    private var label: String {
        switch item {
        case .backwardScrolling: "Go Back"
        case .voiceCommands: "Commands"
        case .startAtActiveLine: "Open Lower"
        case .pauseOnHover: "Hold on Hover"
        case .notch: CameraPlacement.currentArea.tileTitle
        case .solidBackground: "Solid Fill"
        case .mirroring: "Flip Vertical"
        case .horizontalMirroring: "Flip Horizontal"
        default: item.title
        }
    }

    var body: some View {
        let on = isOn.wrappedValue
        VStack(spacing: 8) {
            Button { isOn.wrappedValue.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.primary.opacity(0.7))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(on ? Color.brand : Color.primary.opacity(0.09)))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text(on ? "On" : "Off").font(.system(size: 10.5)).foregroundStyle(Color.quiet)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
            if item == .solidBackground && on {
                HStack(spacing: 6) {
                    Slider(value: $store.prefs.style.backgroundOpacity, in: 0...100).labelsHidden().tint(.brand).help("Opacity")
                    ColorPicker("", selection: Binding(get: { store.prefs.style.backgroundColor.color },
                                                       set: { store.prefs.style.backgroundColor = RGBA($0) }), supportsOpacity: false)
                        .labelsHidden()
                }
                .controlSize(.mini)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(hover ? 0.08 : 0.05)))
        .onHover { hover = $0 }
        .help(item.subtitle ?? item.title)
        .animation(.easeOut(duration: 0.15), value: on)
    }
}

/// The current choice and a small arrow, only as wide as its text. A standard pop-up button is as wide as its longest choice.
struct ValueMenu<Items: View>: View {
    let title: String, value: String
    @ViewBuilder var items: Items
    @State private var hover = false
    var body: some View {
        Menu { items } label: {
            HStack(spacing: 5) {
                Text(value).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Color.quiet)
            }
            .padding(.horizontal, 7).frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(hover ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .padding(.trailing, -7)     // the arrow lines up with the values below it
        .onHover { hover = $0 }
        .help(value)
        .accessibilityLabel(title).accessibilityValue(value)
    }
}

struct CompactSlider: View {
    /// The same for every row, so the sliders line up. Leaves room for the longest title, Paragraph Spacing.
    static let width: CGFloat = 132
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String
    var body: some View {
        HStack(spacing: 6) {
            Slider(value: $value, in: range).labelsHidden().tint(.brand)
            Text(format(value)).font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.quiet)
                .frame(width: 46, alignment: .trailing)
        }
        .frame(width: Self.width)
    }
}

/// Observes the microphone itself, so the rest of the popover doesn't redraw with it.
struct LiveLevelMeter: View {
    @ObservedObject var meter: AudioMeter
    var body: some View { LevelMeter(level: meter.level) }
}

struct LevelMeter: View {
    var level: Float
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(Color.green).frame(width: g.size.width * CGFloat(level))
            }
        }
        .frame(height: 6)
        .animation(.easeOut(duration: 0.08), value: level)
    }
}

struct FontColorPicker: View {
    @Binding var color: RGBA
    var body: some View {
        HStack(spacing: 8) {
            swatch(.black)
            swatch(.white)
            ColorPicker("", selection: Binding(get: { color.color }, set: { color = RGBA($0) }), supportsOpacity: false)
                .labelsHidden()
        }
    }
    private func swatch(_ c: RGBA) -> some View {
        Button { color = c } label: {
            Circle().fill(c.color).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.25)))
                .overlay(Circle().strokeBorder(Color.brand, lineWidth: 2).padding(-3).opacity(color == c ? 1 : 0))
        }.buttonStyle(.plain)
    }
}

enum PresetUI {
    static func promptSave() {
        let alert = NSAlert()
        alert.messageText = "Save Current Settings as Preset"
        alert.informativeText = "Keeps the current fonts, colors, spacing and scrolling under a name you choose."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Preset name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            PresetStore.shared.add(name: name.isEmpty ? "Preset \(PresetStore.shared.presets.count + 1)" : name,
                                   style: PrefsStore.shared.style)
        }
    }
}
