import SwiftUI

struct GeneralSettings: View {
    @ObservedObject var store = PrefsStore.shared
    @State private var confirmRestore = false

    var body: some View {
        let s = $store.prefs.style
        VStack(spacing: 0) {
            StylePreview(style: store.prefs.style)      // stays put while the settings scroll
                .padding(.horizontal, 20).padding(.top, 14)
            Form {
                Section {
                    DescribedRow(description: "People watching your shared screen or a recording won't see the prompter. If you turn this off, a red dot in its corner reminds you.") {
                        Toggle("Keep Private When Sharing", isOn: $store.prefs.hideFromCapture).toggleStyle(.brand)
                    }
                }
                Section("Text") {
                    Picker("Text Direction", selection: s.textDirection) {
                        ForEach(TextDirectionChoice.allCases) { Text($0.title).tag($0) }
                    }
                    HStack {
                        Text("Text Alignment")
                        Spacer()
                        Picker("", selection: s.alignment) {
                            ForEach(AlignmentChoice.allCases) { Image(systemName: $0.symbol).help($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize().tint(.brand)
                    }
                    Picker("Font", selection: s.font) {
                        ForEach(FontChoice.allCases) { Text($0.title).tag($0) }
                    }
                    SliderRow(title: "Font Size",
                              leading: AnyView(Text("A").font(.system(size: 10))),
                              trailing: AnyView(Text("A").font(.system(size: 15))),
                              value: s.fontSize, range: 10...160, format: { "\(Int($0)) pt" })
                    SliderRow(title: "Line Spacing", leading: AnyView(Image(systemName: "arrow.up.and.down.text.horizontal")),
                              value: s.lineSpacing, range: 60...120, step: 5, format: { "\(Int($0))%" })
                    SliderRow(title: "Paragraph Spacing", leading: AnyView(Image(systemName: "text.justify.leading")),
                              value: s.paragraphSpacing, range: 0...20, step: 2, format: { "\(Int($0)) pt" })
                    SliderRow(title: "Side Margins", leading: AnyView(Image(systemName: "arrow.left.and.right.square")),
                              value: s.sideMargins, range: 0...100, format: { "\(Int($0)) pt" })
                    DescribedRow(description: "Closes up gaps between paragraphs while you read. The script itself isn't changed.") {
                        Toggle("Skip Blank Lines", isOn: $store.prefs.removeEmptyLines).toggleStyle(.brand)
                    }
                }

                Section("Reading") {
                    DescribedRow(description: "How far down the window you like to read. 0% is the very top.") {
                        SliderRow(title: "Reading Height", leading: AnyView(Image(systemName: "rectangle.topthird.inset.filled")),
                                  value: s.activeLine, range: 0...80, format: { "\(Int($0))%" })
                    }
                    DescribedRow(description: "Opens each script with its first line at your reading height, leaving space above.") {
                        Toggle("Open at Reading Height", isOn: s.startAtActiveLine).toggleStyle(.brand)
                    }
                    DescribedRow(description: "Glides a little with every word. Turn off to move once per line.") {
                        Toggle("Smooth Scrolling", isOn: s.incrementalScrolling).toggleStyle(.brand)
                    }
                }

                Section("Mirroring") {
                    DescribedRow(description: "Turns the text upside down for glass that reflects from below.") {
                        Toggle("Flip Top to Bottom", isOn: s.mirrorVertical).toggleStyle(.brand)
                    }
                    DescribedRow(description: "Reverses the text for beam-splitter glass.") {
                        Toggle("Flip Left to Right", isOn: s.mirrorHorizontal).toggleStyle(.brand)
                    }
                }

                Section("Colors") {
                    HStack {
                        Text("Font Color")
                        Spacer()
                        FontColorPicker(color: s.fontColor)
                    }
                    DescribedRow(description: store.prefs.style.solidBackground ? "A plain backdrop can be easier to read over a busy screen." : nil) {
                        Toggle("Solid Background", isOn: s.solidBackground).toggleStyle(.brand)
                    }
                    if store.prefs.style.solidBackground {
                        SliderRow(title: "Background Opacity", value: s.backgroundOpacity, range: 0...100, format: { "\(Int($0))%" })
                        HStack {
                            Text("Background Color")
                            Spacer()
                            FontColorPicker(color: s.backgroundColor)
                        }
                    }
                }

                Section("Window & Dock") {
                    DescribedRow(description: "Puts your script right under the camera, so you look almost straight into the lens. Drag the bottom or sides to resize it.") {
                        Toggle(CameraPlacement.currentArea.settingTitle, isOn: $store.prefs.inNotch).toggleStyle(.brand)
                    }
                    DescribedRow(description: "Opens where you left it. Has no effect while the prompter is following your pointer.") {
                        Toggle("Reopen in the Same Place", isOn: $store.prefs.rememberFrame).toggleStyle(.brand).disabled(store.prefs.inNotch)
                    }
                    DescribedRow(description: "Keeps the prompter just below your pointer. Hold ⌥ to freeze it, for example to reach a button. Turn on or off anywhere with \(HotKeys.followMouseDisplay).") {
                        Toggle("Follow My Pointer", isOn: $store.prefs.followMouse).toggleStyle(.brand).disabled(store.prefs.inNotch)
                    }
                    DescribedRow(description: "Shows a line that fills up as you read, and how long is left at your pace.") {
                        Toggle("Show Progress and Time Left", isOn: $store.prefs.showProgress).toggleStyle(.brand)
                    }
                    DescribedRow(description: "Adds a regular app icon alongside the one in the menu bar.") {
                        Toggle("Show Icon in Dock", isOn: $store.prefs.showDockIcon).toggleStyle(.brand)
                    }
                }

                Section {
                    HStack {
                        Button("Restore Default Settings") { confirmRestore = true }
                        Button("Reset Font & Spacing") { store.resetFontAndSpacing() }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .alert("Restore Default Settings?", isPresented: $confirmRestore) {
            Button("Restore Defaults", role: .destructive) { store.restoreDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every option goes back to how it was when you first opened the app. Scripts, presets and stats are kept.")
        }
    }
}
