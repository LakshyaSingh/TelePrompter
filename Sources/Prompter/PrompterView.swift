import SwiftUI
import AppKit

struct PrompterView: View {
    @ObservedObject var model: PrompterModel
    @ObservedObject var store = PrefsStore.shared
    @StateObject private var editorBox = EditorBox()
    @State private var hoveringBottom = false
    @ObservedObject var controller: PrompterWindowController

    static let cornerRadius: CGFloat = 22
    private var style: PrompterStyle { store.prefs.style }
    /// Non-nil while the prompter sits at the camera.
    private var placement: CameraPlacement? { controller.placement }
    private var shape: PrompterShape { PrompterShape(placement: placement, reveal: controller.reveal, corner: Self.cornerRadius) }
    private var islandScale: Double {
        guard isIsland, let p = placement else { return 1 }
        let start = p.island.width / (p.frame.width - p.margin * 2)
        return start + (1 - start) * controller.reveal
    }
    private var isIsland: Bool { if case .island = placement?.area { true } else { false } }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                if model.isEditing {
                    Text("Editing Script")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(height: 30)
                        .frame(maxWidth: .infinity)
                    ScriptEditor(initialText: model.rawText, caret: model.rawCaretLocation(), style: style, box: editorBox)
                        .id(model.textRevision)
                } else {
                    PrompterReader(model: model, style: style)
                        .scaleEffect(x: style.mirrorHorizontal ? -1 : 1, y: style.mirrorVertical ? -1 : 1)
                        .mask(edgeFade)
                        .padding(.top, 4)
                }
                if !store.prefs.controlsHidden {
                    PrompterDock(model: model, editorBox: editorBox, controller: controller)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            if !store.prefs.hideFromCapture {
                Circle()
                    .fill(Color(red: 1, green: 0.27, blue: 0.23))
                    .frame(width: 8, height: 8)
                    .shadow(color: .red.opacity(0.6), radius: 3)
                    .padding(.top, 13).padding(.trailing, 14)
                    .help("Visible in screen sharing and recordings")
            }

            if store.prefs.controlsHidden {
                Color.clear
                    .frame(height: 56)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottomTrailing) {
                        Button { withAnimation(.smooth) { store.prefs.controlsHidden = false } } label: {
                            Image(systemName: "eye").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .padding(10)
                        .opacity(hoveringBottom ? 1 : 0)
                        .help("Show controls")
                    }
                    .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hoveringBottom = h } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            if let err = model.errorMessage ?? model.audio.lastError {
                ErrorBanner(message: err) { model.errorMessage = nil; model.audio.clearError() }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.top, placement?.bodyTop ?? 0)
        .padding([.horizontal, .bottom], placement?.margin ?? 0)
        // Out of an island, the text arrives small and soft, as wide as the card, and sharpens as it grows
        .scaleEffect(islandScale, anchor: UnitPoint(x: 0.5, y: 0.02))
        .blur(radius: isIsland && !controller.contentShown ? 9 : 0)
        .opacity(controller.contentShown ? 1 : 0)
        .background { background }
        .clipShape(shape)
        .background { if isIsland { shape.fill(.black).shadow(color: .black.opacity(0.42 * min(1, max(0, controller.reveal))), radius: 15, y: 7) } }
        .overlay { if isIsland, let placement { IslandResizeEdges(placement: placement, controller: controller) } }
        .overlay {
            // a hairline edge, except where the panel should melt into the notch or menu bar
            if isIsland {
                // light catches the lower edge only; the top is one with the island
                shape.stroke(LinearGradient(colors: [.clear, .clear, .white.opacity(0.34)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .clipShape(shape).opacity(controller.reveal).allowsHitTesting(false)
            } else if hasEdge {
                shape.stroke(.white.opacity(0.24), lineWidth: 0.5).clipShape(shape).allowsHitTesting(false)
            }
        }
        .environment(\.colorScheme, .dark)
        .dropDestination(for: URL.self) { urls, _ in AppActions.drop(urls) }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.25), value: store.prefs.controlsHidden)
    }

    private var hasEdge: Bool {
        switch placement?.area {
        case nil: true
        case .island, .notch, .some(.none): false
        }
    }

    /// Softly fades text into the edges so lines glide in and out instead of being cut.
    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.07),
            .init(color: .black, location: 0.88),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    /// Black around the island, then a hint lighter toward the bottom, or the chosen color with a solid fill.
    private var islandFill: LinearGradient {
        guard style.solidBackground, let placement else {
            return LinearGradient(colors: [.black, .black, Color(white: 0.09)], startPoint: .top, endPoint: .bottom)
        }
        let edge = placement.bodyTop / placement.frame.height
        return LinearGradient(stops: [.init(color: .black, location: edge * 0.85), .init(color: style.backgroundColor.color, location: edge * 1.25)],
                              startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private var background: some View {
        if let placement {
            // Black, like the camera housing it comes from; with a solid fill, only the part below is colored.
            if isIsland {
                islandFill
            } else {
                Color.black
                if style.solidBackground { style.backgroundColor.color.padding(.top, placement.bodyTop).opacity(controller.contentShown ? 1 : 0) }
            }
        } else if style.solidBackground {
            style.backgroundColor.color.opacity(style.backgroundOpacity / 100)
        } else {
            ZStack {
                Color.clear.glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
                // a faint top sheen for depth
                LinearGradient(colors: [.white.opacity(0.06), .clear], startPoint: .top, endPoint: .center)
            }
        }
    }
}

/// Strips along the card's left, right and bottom edges that resize it. The window itself is larger than the card.
private struct IslandResizeEdges: View {
    let placement: CameraPlacement
    let controller: PrompterWindowController
    @State private var start: CGSize?
    @State private var grab: NSPoint?

    var body: some View {
        ZStack {
            edge(.leading, x: -2, y: 0).frame(maxWidth: .infinity, alignment: .leading)
            edge(.trailing, x: 2, y: 0).frame(maxWidth: .infinity, alignment: .trailing)
            edge(.bottom, x: 0, y: 1).frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.top, placement.bodyTop)
        .padding([.horizontal, .bottom], placement.margin)
    }

    private func edge(_ side: FrameResizePosition, x: CGFloat, y: CGFloat) -> some View {
        Color.clear
            .frame(width: x == 0 ? nil : 6, height: y == 0 ? nil : 6)
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: side))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { _ in
                    let from = start ?? controller.cameraSize
                    start = from
                    // Screen coordinates: the window moves under the pointer while it resizes
                    let now = NSEvent.mouseLocation
                    let origin = grab ?? now
                    if grab == nil { grab = now }
                    controller.resizeAtIsland(to: CGSize(width: from.width + (now.x - origin.x) * x, height: from.height - (now.y - origin.y) * y))
                }
                .onEnded { _ in start = nil; grab = nil })
    }
}

struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.system(size: 12)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Dock

struct DockButton: View {
    let symbol: String
    var help: String = ""
    var prominent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(prominent ? .white : .primary.opacity(enabled ? 0.85 : 0.3))
                .frame(width: 30, height: 30)
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .glassEffect(prominent ? .regular.tint(Color.brand).interactive() : .regular.interactive(), in: .circle)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct LevelBars: View {
    @ObservedObject var meter: AudioMeter
    var active: Bool
    private var level: Float { meter.level }
    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<4) { i in
                let lit = active && level > Float(i) * 0.2 + 0.05
                Capsule()
                    .fill(lit ? Color.green : Color.primary.opacity(0.25))
                    .frame(width: 3, height: lit ? 8 + CGFloat(i) * 1.5 : 8)
            }
        }
        .frame(height: 14)
        .animation(.easeOut(duration: 0.1), value: level)
    }
}

/// The line above the controls; it fills up as the script is read.
struct ProgressLine: View {
    @ObservedObject var progress: ReadingProgress
    let visible: Bool
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.1))
                if visible { Capsule().fill(Color.brand).frame(width: g.size.width * progress.fraction) }
            }
        }
        .frame(height: visible ? 2 : 0.5)
        .animation(.easeOut(duration: 0.4), value: progress.fraction)
        .accessibilityElement()
        .accessibilityLabel("Script progress")
        .accessibilityValue("\(Int(progress.fraction * 100)) percent")
    }
}

struct TimeLeftLabel: View {
    @ObservedObject var progress: ReadingProgress
    var body: some View {
        Text(progress.timeLeft)
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .fixedSize()
            .help("Estimated from how fast you read")
    }
}

struct PrompterDock: View {
    @ObservedObject var model: PrompterModel
    @ObservedObject var store = PrefsStore.shared
    @ObservedObject private var deviceList = AudioDeviceList.shared   // refreshes the microphone name
    @ObservedObject var editorBox: EditorBox
    @ObservedObject var controller: PrompterWindowController

    private var mode: ScrollingMode { store.prefs.style.mode }

    var body: some View {
        HStack(spacing: 10) {
            leftSide.frame(maxWidth: .infinity, alignment: .leading)
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) { centerButtons }
            }
            .fixedSize()
            rightSide.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(alignment: .top) {
            ProgressLine(progress: model.progress, visible: store.prefs.showProgress && !model.isEditing)
                .padding(.horizontal, 12)
        }
    }

    @ViewBuilder private var leftSide: some View {
        if model.isEditing {
            Color.clear.frame(height: 1)
        } else if mode == .constant {
            Menu {
                ForEach([1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 5.0, 6.0, 8.0], id: \.self) { s in
                    Button(String(format: "%.1f words per second", s)) { store.prefs.style.speed = s }
                }
            } label: {
                Label(String(format: "%.1f w/s", store.prefs.style.speed), systemImage: "speedometer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help("Scroll speed")
        } else {
            Menu {
                MicrophoneMenuItems()
            } label: {
                HStack(spacing: 7) {
                    LevelBars(meter: model.audio.meter, active: model.isPlaying)
                    Text(currentDeviceName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help("Choose microphone")
            .accessibilityLabel("Microphone")
        }
    }

    private var currentDeviceName: String {
        if let d = AudioDevices.device(uid: store.prefs.audioDeviceUID) { return d.name }
        return AudioDevices.defaultInput()?.name ?? "No Microphone"
    }

    @ViewBuilder private var centerButtons: some View {
        DockButton(symbol: "xmark", help: "Close prompter") { controller.close() }
        DockButton(symbol: "eye.slash", help: "Hide controls") { store.prefs.controlsHidden = true }
        DockButton(symbol: controller.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                   help: controller.isFullScreen ? "Exit full screen" : "Enter full screen") { controller.toggleFullScreen() }
        if model.isEditing {
            DockButton(symbol: "checkmark", help: "Save changes", prominent: true) { saveEdit() }
        } else {
            DockButton(symbol: "square.and.pencil", help: "Edit script") { model.beginEditing() }
        }
        DockButton(symbol: "arrow.counterclockwise", help: "Restart script", enabled: !model.isEditing) { model.restart() }
        DockButton(symbol: model.isPlaying ? "pause.fill" : (mode == .constant ? "play.fill" : "mic.fill"),
                   help: model.isPlaying ? "Pause prompting" : "Start prompting",
                   prominent: model.isPlaying,
                   enabled: !model.isEditing) { model.toggle() }
    }

    @ViewBuilder private var rightSide: some View {
        if model.isEditing {
            Color.clear.frame(height: 1)     // keeps the buttons centered
        } else {
            HStack(spacing: 6) {
                VStack(alignment: .trailing, spacing: 1) {
                    // While listening, show the words being heard (like a live caption).
                    Text(model.isPlaying && mode == .voice && !model.heardWords.isEmpty ? "…" + model.heardWords : model.statusText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .animation(.default, value: model.heardWords)
                    if store.prefs.showProgress { TimeLeftLabel(progress: model.progress) }
                }
                if mode == .voice {
                    Menu {
                        LanguageMenuItems(model: model)
                    } label: {
                        Text(Languages.shortCode(model.locale))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Capsule().strokeBorder(.secondary.opacity(0.5), lineWidth: 1))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help("Recognition language")
                    .accessibilityLabel("Recognition language")
                }
            }
        }
    }

    private func saveEdit() {
        guard let tv = editorBox.textView else { model.cancelEditing(); return }
        model.saveEditing(newText: tv.string, caret: tv.selectedRange().location)
    }
}

struct MicrophoneMenuItems: View {
    @ObservedObject var store = PrefsStore.shared
    var body: some View {
        let def = AudioDevices.defaultInput()
        Picker("Microphone", selection: $store.prefs.audioDeviceUID) {
            Text("System Default (\(def?.name ?? "None"))").tag("")
            Divider()
            ForEach(AudioDevices.inputDevices()) { Text($0.name).tag($0.uid) }
        }
        .pickerStyle(.inline)
    }
}

struct LanguageMenuItems: View {
    @ObservedObject var model: PrompterModel
    @ObservedObject var store = PrefsStore.shared
    var body: some View {
        Picker("Recognition Language", selection: Binding(get: { store.prefs.language }, set: { model.setLanguage($0) })) {
            Text("Automatic Detection").tag("auto")
            Divider()
            ForEach(Languages.supported, id: \.identifier) { Text(Languages.displayName($0)).tag($0.identifier) }
        }
        .pickerStyle(.inline)
    }
}
