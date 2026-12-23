import SwiftUI
import AppKit

enum SystemLinks {
    static func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }
    static func dictation() { open("x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation") }
    static func microphonePrivacy() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") }
    static func speechPrivacy() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition") }
}

struct ScrollingSettings: View {
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject var model = PrompterModel.shared
    @State private var modeTaps = 0
    @StateObject private var meter = SettingsMeter()

    var body: some View {
        let s = $store.prefs.style
        let mode = store.prefs.style.mode
        Form {
            Section {
                DescribedRow(description: mode.explanation) {
                    ModePicker(mode: s.mode)
                }
            } header: {
                Text("Scrolling Mode")
                    .onTapGesture {
                        modeTaps += 1
                        if modeTaps >= 5 {
                            modeTaps = 0
                            store.prefs.showListeningRange.toggle()
                            if !store.prefs.showListeningRange { store.prefs.listeningRange = 150 }
                        }
                    }
            }

            Section("Options") {
                if mode == .voice {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Recognition Language")
                            Footnote("Automatic works it out from the script. Missing a language? Add it under Dictation.")
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 8) {
                            Picker("", selection: $store.prefs.language) {
                                Text("Automatic (\(Languages.displayName(Languages.detect(text: model.rawText))))").tag("auto")
                                Divider()
                                ForEach(Languages.supported, id: \.identifier) { Text(Languages.displayName($0)).tag($0.identifier) }
                            }
                            .labelsHidden().fixedSize()
                            Button("Dictation Languages…") { SystemLinks.dictation() }
                        }
                    }
                    DescribedRow(description: "Repeat a few words from earlier and the script goes back to them. Off by default, so an echo of an earlier phrase can't pull you back.") {
                        Toggle("Go Back When I Repeat Myself", isOn: $store.prefs.backwardScrolling).toggleStyle(.brand)
                    }
                    if store.prefs.showListeningRange {
                        DescribedRow(description: "The number of upcoming words searched when you skip ahead. Tap the Scrolling Mode heading five times to hide this.") {
                            SliderRow(title: "Listening Range", value: $store.prefs.listeningRange, range: 20...1000, step: 10, format: { "\(Int($0))" })
                        }
                    }
                    HStack {
                        Text("Voice Commands")
                        Spacer()
                        Button("Customize...") { SettingsWindowController.shared.show(page: .voiceCommands) }
                    }
                }
                if mode != .voice {
                    DescribedRow(description: "Try 2.5 for a relaxed read and go up from there.") {
                        SliderRow(title: "Scroll Speed", leading: AnyView(Image(systemName: "tortoise")), trailing: AnyView(Image(systemName: "hare")),
                                  value: s.speed, range: 0.5...10, step: 0.1, format: { String(format: "%.1f w/s", $0) })
                    }
                }
                if mode == .sound {
                    DescribedRow(description: "Raise it if quiet speech isn't enough to keep things moving. Lower it if the room alone sets it off.") {
                        SliderRow(title: "Sound Sensitivity", leading: AnyView(Image(systemName: "waveform.low")), trailing: AnyView(Image(systemName: "waveform")),
                                  value: s.sensitivity, range: 0...100, format: { "\(Int($0))%" })
                    }
                }
                if mode != .constant {
                    Picker("Audio Input", selection: $store.prefs.audioDeviceUID) {
                        Text("System Default (\(AudioDevices.defaultInput()?.name ?? "None"))").tag("")
                        Divider()
                        ForEach(AudioDevices.inputDevices()) { Text($0.name).tag($0.uid) }
                    }
                    DescribedRow(description: "Say something. If the bar doesn't move, try another input.") {
                        HStack {
                            Text("Input Level")
                            Spacer()
                            LoudestLevelMeter(a: meter.input.meter, b: model.audio.meter).frame(width: 160)
                        }
                    }
                }
                if mode != .voice {
                    DescribedRow(description: "Rest the pointer on the prompter to hold your place.") {
                        Toggle("Hold on Hover", isOn: s.pauseOnHover).toggleStyle(.brand)
                    }
                }
            }

            if mode == .voice {
                Section("Getting a Better Read") {
                    Footnote("Being close to the mic helps more than having an expensive one. If tracking slips, look for a fan or music nearby first.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { meter.start() }
        .onDisappear { meter.stop() }
        .onChange(of: store.prefs.audioDeviceUID) { meter.start() }
    }
}

/// Shows whichever microphone session is live, without redrawing the settings page.
struct LoudestLevelMeter: View {
    @ObservedObject var a: AudioMeter
    @ObservedObject var b: AudioMeter
    var body: some View { LevelMeter(level: max(a.level, b.level)) }
}

/// Live input meter for the settings page (only when no prompter is listening).
final class SettingsMeter: ObservableObject {
    let input = AudioInput()

    func start() {
        guard !PrompterModel.shared.isPlaying else { return }
        guard PrefsStore.shared.style.mode != .constant else { return }
        SpeechPermissions.requestMic { [weak self] ok in
            guard ok, let self else { return }
            self.input.start(deviceUID: PrefsStore.shared.prefs.audioDeviceUID)
        }
    }

    func stop() {
        input.stop()
    }
}
