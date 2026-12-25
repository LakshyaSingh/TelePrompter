import SwiftUI

struct ScriptsSettings: View {
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject var library = ScriptLibrary.shared
    @State private var search = ""
    @State private var confirmDeleteAll = false
    @State private var pendingDelete: Script?

    private var scripts: [Script] {
        let all = library.visibleScripts(hideDemo: store.prefs.hideDemo)
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? all : all.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("Hide Demo Script")
                    Spacer()
                    Toggle("", isOn: $store.prefs.hideDemo).toggleStyle(.brand).controlSize(.mini).labelsHidden()
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search scripts...", text: $search).textFieldStyle(.plain)
                    Button { AppActions.startFromClipboard() } label: {
                        Label("From Clipboard", systemImage: "doc.on.clipboard")
                    }
                    .fixedSize()
                    .help("Start from Clipboard")
                    Button { AppActions.chooseFile() } label: { Label("Open File…", systemImage: "folder") }
                        .fixedSize()
                    Button(role: .destructive) { confirmDeleteAll = true } label: {
                        Label("Delete All", systemImage: "trash")
                    }
                    .disabled(library.scripts.isEmpty)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                Divider()
            }

            if scripts.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text").font(.system(size: 30)).foregroundStyle(.tertiary)
                    Text(search.isEmpty ? "No scripts yet" : "No results for \"\(search)\"").foregroundStyle(.secondary)
                    if search.isEmpty { Footnote("Copy some text and press Start from Clipboard, or drop a document here.") }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(scripts) { s in
                        ScriptRow(script: s, onDelete: { pendingDelete = s })
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in AppActions.drop(urls) }
        .alert("Delete All Scripts?", isPresented: $confirmDeleteAll) {
            Button("Delete All", role: .destructive) { library.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All \(library.scripts.count) of your scripts will be gone for good.")
        }
        .alert("Delete Script?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) { if let s = pendingDelete { library.delete(id: s.id) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won't be able to get it back.")
        }
    }
}

struct ScriptRow: View {
    let script: Script
    let onDelete: () -> Void
    @ObservedObject var store = PrefsStore.shared

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(script.text.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if script.isDemo { DemoBadge() }
                }
                Text(script.isDemo ? "\(script.wordCount) words" : "Edited \(AppActions.relativeDate(script.modified)) · \(script.wordCount) words")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            iconButton("doc.on.doc", help: "Copy to clipboard") { AppActions.copy(script) }
            if script.isDemo {
                iconButton("eye", help: "Hide demo script") { store.prefs.hideDemo = true }
            } else {
                iconButton("trash", help: "Delete") { onDelete() }
            }
            Button { AppActions.launch(script) } label: {
                Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.brand))
            }
            .buttonStyle(.plain).help("Play")
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { AppActions.launch(script) }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 26, height: 26)
        }
        .buttonStyle(.plain).help(help)
    }
}

struct PresetsSettings: View {
    @ObservedObject var presets = PresetStore.shared
    @ObservedObject var store = PrefsStore.shared
    @State private var renaming: SettingsPreset?
    @State private var newName = ""

    var body: some View {
        Form {
            Section {
                ForEach(presets.presets) { presetRow($0) }
            } footer: {
                HStack(alignment: .top) {
                    Footnote("A preset stores fonts, colors, spacing and scrolling. Applying one doesn't change your script.")
                    Spacer(minLength: 16)
                    Button { PresetUI.promptSave() } label: { Label("Save Current Look…", systemImage: "plus") }
                }
                .padding(.top, 6)
            }
        }
        .formStyle(.grouped)
        .alert("Rename Preset", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let r = renaming { presets.rename(r, to: newName) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func presetRow(_ p: SettingsPreset) -> some View {
        let current = p.style == store.prefs.style
        return HStack(spacing: 12) {
            Button { presets.apply(p) } label: {
                HStack(spacing: 12) {
                    Text("Aa")
                        .font(Font(p.style.font.nsFont(size: 17)))
                        .foregroundStyle(p.style.fontColor.color)
                        .frame(width: 54, height: 38)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(p.style.solidBackground ? p.style.backgroundColor.color : Color(white: 0.15)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
                        Text("\(Int(p.style.fontSize)) pt · \(p.style.alignment.title) · \(p.style.mode.title) scrolling")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if current {
                        Label("In use", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.brand)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Apply this preset")
            Menu {
                Button("Apply") { presets.apply(p) }
                Button("Update with Current Settings") {
                    if let i = presets.presets.firstIndex(of: p) { presets.presets[i].style = store.prefs.style }
                }
                Button("Rename…") { newName = p.name; renaming = p }
                Divider()
                Button("Delete", role: .destructive) { presets.delete(p) }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.vertical, 2)
    }
}

struct MenuBarSettings: View {
    @ObservedObject var store = PrefsStore.shared
    private static let previewScale: CGFloat = 0.66

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Form {
                Section("Scrolling") { rows(MenuBarItem.scrollingSection) }
                Section("Text & Window") { rows(MenuBarItem.quickSection) }
            }
            .formStyle(.grouped)
            preview
        }
    }

    /// The real popover, scaled down and not clickable, so changes show immediately.
    private var preview: some View {
        VStack(spacing: 8) {
            Text("Preview").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            ScrollView {
                ScaledToWidth(scale: Self.previewScale) {
                    MenuBarView()
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.primary.opacity(0.12)))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            .animation(.snappy(duration: 0.25), value: store.prefs.menuBarItems)
        }
        .frame(width: MenuBarView.width * Self.previewScale)
        .padding(.top, 20)
        .padding(.trailing, 20)
    }

    @ViewBuilder private func rows(_ items: [MenuBarItem]) -> some View {
        ForEach(items) { item in
            Toggle(isOn: Binding(
                get: { store.prefs.menuBarItems.contains(item) },
                set: { on in if on { store.prefs.menuBarItems.insert(item) } else { store.prefs.menuBarItems.remove(item) } })) {
                HStack(spacing: 10) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                        if let sub = item.subtitle { Footnote(sub) }
                    }
                }
            }
            .toggleStyle(.brand)
        }
    }
}

/// Draws a view smaller and takes up only the smaller size.
struct ScaledToWidth<Content: View>: View {
    let scale: CGFloat
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0
    var body: some View {
        content
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .scaleEffect(scale, anchor: .top)
            .frame(width: MenuBarView.width * scale, height: height * scale, alignment: .top)
    }
}

struct StatsSettings: View {
    @ObservedObject var stats = StatsStore.shared

    private var next: StatsStore.Milestone? { StatsStore.milestones.first { $0.words > stats.wordsSpoken } }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 0) {
                    figure(stats.wordsSpoken, "words spoken")
                    Divider().padding(.vertical, 6)
                    figure(stats.scriptsCreated, "scripts created")
                }
                if let next {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Next milestone")
                            Spacer()
                            Text("\((next.words - stats.wordsSpoken).formatted()) words to go").foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(stats.wordsSpoken), total: Double(next.words)).labelsHidden().tint(.brand)
                    }
                    .padding(.vertical, 4)
                }
            }
            Section("Milestones") {
                ForEach(StatsStore.milestones) { m in
                    let done = stats.wordsSpoken >= m.words
                    HStack(spacing: 10) {
                        Image(systemName: done ? "checkmark.seal.fill" : "lock.fill")
                            .font(.system(size: done ? 15 : 11))
                            .foregroundStyle(done ? Color.brand : Color.secondary.opacity(0.6))
                            .frame(width: 18)
                        Text("\(m.words.formatted()) words").foregroundStyle(done ? .primary : .secondary)
                        Spacer()
                        if done { Text(m.title).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func figure(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value.formatted()).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
}
