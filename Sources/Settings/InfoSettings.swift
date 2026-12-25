import SwiftUI

struct HelpItem: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Footnote(text)
            }
        }
        .padding(.vertical, 2)
    }
}

struct HelpSettings: View {
    var body: some View {
        Form {
            Section("Your First Read") {
                HelpItem(symbol: "1.circle", title: "Copy something",
                         text: "Any text works: a talk, an email, notes from a meeting. Or click the folder to open a Word, PDF or Markdown file, or a PowerPoint file for its speaker notes.")
                HelpItem(symbol: "2.circle", title: "Click the quotation mark in the menu bar",
                         text: "Then press Start from Clipboard. Can't find it? It may be tucked behind the notch; drag icons with ⌘ held to make room, or switch on the Dock icon in General.")
                HelpItem(symbol: "3.circle", title: "Start talking",
                         text: "The script moves as you read. In a hurry, select text in another app, right-click it, and pick Start TelePrompter from Services.")
            }
            Section("While You Read") {
                HelpItem(symbol: "arrow.uturn.right", title: "Changing your mind is fine",
                         text: "Reword a sentence or drop a paragraph. A few matching words are enough for the prompter to catch up.")
                HelpItem(symbol: "cursorarrow.click", title: "Moving by hand",
                         text: "Click a word to go to it, or scroll there and rest for a second. Reading picks up from your reading height.")
                HelpItem(symbol: "curlybraces", title: "Notes to yourself",
                         text: "Put reminders in square brackets, like [slow down]. They appear dimmed and don't need to be spoken.")
                HelpItem(symbol: "keyboard", title: "Hands on the keyboard",
                         text: "Space plays and pauses. Arrow keys step through sentences and paragraphs. \(HotKeys.playPauseDisplay) works from any app.")
            }
            Section("If It Isn't Following You") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Check that TelePrompter may use the microphone and speech recognition, and that the right mic is selected in the prompter's bottom bar.")
                    Text("Some languages need a one-time download from Apple. Adding the language under Dictation starts it.")
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Microphone Access") { SystemLinks.microphonePrivacy() }
                        Button("Speech Access") { SystemLinks.speechPrivacy() }
                        Button("Dictation Languages") { SystemLinks.dictation() }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AboutSettings: View {
    @ObservedObject var updates = UpdateChecker.shared
    @ObservedObject var store = PrefsStore.shared

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
                    Text("TelePrompter").font(.system(size: 17, weight: .bold))
                    Text(version).font(.system(size: 12)).foregroundStyle(.secondary)
                    Text("A voice-following teleprompter that lives in your menu bar.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section("Updates") {
                HStack {
                    switch updates.state {
                    case .available(let v): Label("Version \(v) is available", systemImage: "arrow.down.circle.fill").foregroundStyle(Color.brand)
                    case .current: Text("You have the latest version")
                    case .checking: Text("Checking…")
                    case .failed: Text("Couldn't reach GitHub")
                    case .unknown: Text("Look for a newer version")
                    }
                    Spacer()
                    if updates.newVersion != nil {
                        Button("Download…") { updates.openDownloadPage() }
                    } else {
                        Button("Check Now") { updates.check() }.disabled(updates.state == .checking)
                    }
                }
                DescribedRow(description: "Asks GitHub once a day. Nothing about you or your scripts is sent.") {
                    Toggle("Check Automatically", isOn: $store.prefs.checkForUpdates).toggleStyle(.brand)
                }
            }
            Section {
                Button { SettingsWindowController.shared.show(page: .help) } label: {
                    HStack {
                        SettingsIcon(symbol: "questionmark")
                        Text("Help & Tips").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { SettingsWindowController.shared.show(page: .stats) } label: {
                    HStack {
                        SettingsIcon(symbol: "chart.bar.fill")
                        Text("Your Stats").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Section("License") {
                LabeledContent("Plan", value: "Free — all features unlocked")
                LabeledContent("Scripts", value: "Up to \(ScriptLibrary.maxScripts) saved")
            }
        }
        .formStyle(.grouped)
    }
}
