import SwiftUI

struct VoiceCommandSettings: View {
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject var model = PrompterModel.shared
    @State private var editLanguage: String = Locale.current.language.languageCode?.identifier ?? "en"

    private var currentLanguage: Locale {
        Languages.resolve(preference: store.prefs.language, text: model.rawText)
    }

    private var languageCodes: [String] {
        Array(Set(Languages.supported.compactMap { $0.language.languageCode?.identifier })).sorted {
            name(for: $0) < name(for: $1)
        }
    }

    private func name(for code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    var body: some View {
        Form {
            Section {
                Toggle("Enable Voice Commands", isOn: $store.prefs.voiceCommandsEnabled).toggleStyle(.brand)
                if store.prefs.style.mode != .voice {
                    HStack {
                        Label("These need Voice mode.", systemImage: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                        Spacer()
                        Button("Switch to Voice") { store.prefs.style.mode = .voice }
                    }
                }
                Footnote("Listens for these phrases while you read. Each language has its own set.")
                LabeledContent("Current Language", value: name(for: currentLanguage.language.languageCode?.identifier ?? "en"))
            }

            Section("Customize Phrases") {
                Picker("Edit Phrases For", selection: $editLanguage) {
                    ForEach(languageCodes, id: \.self) { Text(name(for: $0)).tag($0) }
                }
                ForEach(VoiceCommand.allCases) { cmd in
                    HStack {
                        Text(cmd.title)
                        TextField("", text: Binding(get: { store.phrase(for: cmd, language: editLanguage) },
                                                    set: { store.setPhrase($0, for: cmd, language: editLanguage) }),
                                  prompt: Text("Disabled"))
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.plain)
                    }
                }
                Button("Reset Phrases for This Language") { store.resetPhrases(language: editLanguage) }
            }

            Section {
                Footnote("Short phrases you wouldn't normally say on camera work best. Clear a field to switch that command off, and give each command its own phrase.")
                Footnote("If a phrase is also in the part of the script you're reading, it counts as reading, not as a command.")
            }
        }
        .formStyle(.grouped)
        .onAppear { editLanguage = currentLanguage.language.languageCode?.identifier ?? "en" }
    }
}

struct RemoteSettings: View {
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject var remote = RemoteInput.shared
    @State private var assigning: RemoteAction?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $store.prefs.remotesEnabled) {
                    HStack(spacing: 6) { Text("Enable Remote Controllers"); ProBadge(text: "BETA", color: .orange) }
                }.toggleStyle(.brand)
                LabeledContent("Last Button Pressed", value: remote.lastPressed.isEmpty ? "Waiting for a press…" : remote.lastPressed)
                LabeledContent("Connected", value: remote.connected.isEmpty ? "None" : remote.connected.joined(separator: ", "))
            }

            Section("Button Actions") {
                ForEach(RemoteAction.allCases) { action in
                    Button { assigning = action } label: {
                        HStack {
                            Text(action.title).foregroundStyle(.primary)
                            Spacer()
                            Text(store.prefs.bindings[action.rawValue]?.name ?? "Not assigned").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section {
                Footnote("Works with game controllers, foot pedals, clickers and spare keyboards. Connect one, choose an action above, then press the button you want for it.")
                Footnote("Controllers respond even when another app is in front, as long as the prompter is open. Anything that acts as a keyboard needs the prompter selected first.")
            }

            Section("Keyboard Shortcuts") {
                LabeledContent("Start / pause prompting (global)", value: HotKeys.playPauseDisplay)
                LabeledContent("Toggle Follow Mouse (global)", value: HotKeys.followMouseDisplay)
                LabeledContent("Play / Pause (prompter focused)", value: "Space")
                LabeledContent("Previous / Next Sentence", value: "↑ / ↓")
                LabeledContent("Previous / Next Paragraph", value: "← / →")
                LabeledContent("Increase / Decrease Font Size", value: "⌘+ / ⌘−")
                LabeledContent("Edit Script", value: "⌘E")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $assigning) { action in
            RemoteBindingSheet(action: action) { assigning = nil }
        }
    }
}

struct RemoteBindingSheet: View {
    let action: RemoteAction
    let done: () -> Void
    @ObservedObject var remote = RemoteInput.shared
    @ObservedObject var store = PrefsStore.shared
    @State private var conflict: RemoteAction?

    var body: some View {
        VStack(spacing: 16) {
            Text(action.title).font(.headline)
            Image(systemName: "keyboard.badge.ellipsis").font(.system(size: 36)).foregroundStyle(.secondary)
            if let b = remote.captureResult {
                if let c = conflict {
                    Text("“\(b.name)” is already used for \(c.title). Use it for \(action.title) instead?")
                        .multilineTextAlignment(.center)
                    HStack {
                        Button("Cancel") { remote.captureResult = nil; conflict = nil }
                        Button("Reassign Button") { save(b) }.keyboardShortcut(.defaultAction)
                    }
                } else {
                    Text("Button saved: \(b.name)").foregroundStyle(.green)
                }
            } else {
                Text("Press the key or button you'd like to use.").foregroundStyle(.secondary)
            }
            HStack {
                if store.prefs.bindings[action.rawValue] != nil {
                    Button("Remove Assignment", role: .destructive) {
                        store.prefs.bindings[action.rawValue] = nil
                        close()
                    }
                }
                Spacer()
                Button("Done") { close() }
            }
        }
        .padding(24)
        .frame(width: 380)
        .onAppear { remote.captureResult = nil; remote.capturing = action }
        .onDisappear { remote.capturing = nil; remote.captureResult = nil }
        .onChange(of: remote.captureResult) { _, b in
            guard let b else { return }
            if let existing = remote.existingAction(for: b), existing != action {
                conflict = existing
            } else {
                save(b)
            }
        }
    }

    private func save(_ b: RemoteBinding) {
        remote.assign(b, to: action)
        conflict = nil
        remote.capturing = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { close() }
    }

    private func close() {
        remote.capturing = nil
        remote.captureResult = nil
        done()
    }
}
