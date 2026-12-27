import SwiftUI
import AppKit

private extension Color {
    static let glow = Color(red: 0.36, green: 0.85, blue: 0.94)
    static let deep = Color(red: 0.012, green: 0.055, blue: 0.07)
}

struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel
    let screen: CGRect
    /// The menu bar icon in this view's coordinates, once the card points at it.
    @State private var icon: CGRect?
    @State private var arrived = false
    @State private var drag = CGSize.zero
    @State private var moved = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pointing: Bool { model.step == .home && icon != nil }
    private var size: CGSize {
        switch model.step {
        case .hello, .listen, .read: CGSize(width: 700, height: 460)
        case .home: icon == nil ? CGSize(width: 460, height: 400) : CGSize(width: 372, height: 304)
        }
    }
    private var center: CGPoint {
        guard pointing, let icon else { return CGPoint(x: screen.width / 2 + moved.width + drag.width, y: screen.height * 0.47 + moved.height + drag.height) }
        let x = min(max(icon.midX, size.width / 2 + 12), screen.width - size.width / 2 - 12)
        return CGPoint(x: x, y: icon.maxY + 16 + size.height / 2)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if pointing, let icon { IconBeacon(still: reduceMotion).position(x: icon.midX, y: icon.midY) }
            card
                .frame(width: size.width, height: size.height)
                .scaleEffect(arrived || reduceMotion ? 1 : 0.92)
                .opacity(arrived ? 1 : 0)
                .position(center)
        }
        .frame(width: screen.width, height: screen.height)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { arrived = true } }
        .onChange(of: model.step) { _, step in
            guard step == .home else { return }
            icon = StatusController.shared.iconFrame.map {
                CGRect(x: $0.minX - screen.minX, y: screen.maxY - $0.maxY, width: $0.width, height: $0.height)
            }
            WelcomeWindowController.shared.pointAtIcon(icon != nil)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.62, dampingFraction: 0.84), value: model.step)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.62, dampingFraction: 0.84), value: icon)
    }

    private var card: some View {
        let shape = CalloutShape(corner: pointing ? 24 : 32, tail: pointing ? 1 : 0,
                                 tailX: pointing ? (icon?.midX ?? 0) - (center.x - size.width / 2) : size.width / 2)
        return ZStack(alignment: .topLeading) {
            Backdrop(meter: model.audio.meter, listening: model.step == .read && !model.finishedReading)
                .padding(.top, -20)             // reaches into the tail
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .onChanged { if !pointing { drag = $0.translation } }
                    .onEnded { _ in moved.width += drag.width; moved.height += drag.height; drag = .zero })
            mark
            Group {
                switch model.step {
                case .hello: HelloStep(model: model)
                case .listen: ListenStep(model: model)
                case .read: ReadStep(model: model)
                case .home: HomeStep(iconVisible: icon != nil)
                }
            }
            .frame(width: size.width, height: size.height)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 14)).animation(.spring(response: 0.5, dampingFraction: 0.9).delay(0.12)),
                removal: .opacity.animation(.easeOut(duration: 0.14))))
            // Nothing but one button while macOS is about to ask
            if model.step != .listen { CloseButton() }
        }
        .clipShape(shape)
        .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .background(shape.fill(Color.deep).shadow(color: .black.opacity(0.45), radius: 34, y: 18))
        .contentShape(shape)
    }

    /// One mark for the whole welcome: it settles into each step instead of being redrawn.
    private var mark: some View {
        let (width, x, y): (CGFloat, CGFloat, CGFloat) = switch model.step {
            case .hello: (236, 48, 42)
            case .listen: (112, 48, 34)
            case .read: (112, 48, 34)
            case .home: (76, icon == nil ? 40 : 28, icon == nil ? 34 : 22)
        }
        // The picture has a soft glow around the glass; line the glass itself up with the text
        return Image(nsImage: Self.markImage).resizable().scaledToFit().frame(width: width)
            .offset(x: x - width * 0.157, y: y - width * 0.135)
            .accessibilityHidden(true)
    }

    private static let markImage = Bundle.main.url(forResource: "QuotationMark", withExtension: "heic").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
}

// MARK: - Steps

private struct HelloStep: View {
    let model: WelcomeModel
    private let words = "You talk. I keep your place.".split(separator: " ").map(String.init)
    @State private var said = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StepLayout(top: 202) {
            ScriptLine(words: words, said: said, size: 58, breakAfter: 2)
            Text("TelePrompter follows your voice. Words dim as you say them, and everything waits when you stop.")
                .modifier(Supporting()).frame(maxWidth: 440, alignment: .leading).padding(.top, 4)
        } footer: {
            Spacer()
            MainButton("Continue") { model.next() }
        }
        .task {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(1.1))
            for (i, pause) in [0.34, 0.75, 0.24, 0.32, 0.26, 1.1].enumerated() {
                said = i + 1
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { return }
            }
            said = 0        // back to bright: the line is there to be read
        }
    }
}

private struct ListenStep: View {
    @ObservedObject var model: WelcomeModel

    var body: some View {
        StepLayout(top: 132) {
            Text(model.refused ? "I can’t hear you yet." : "First, let me hear you.").modifier(Heading())
            Text(model.refused ? "Turn on what’s missing in System Settings, then come back here."
                               : "macOS will ask you about two things.").modifier(Supporting())
            VStack(spacing: 0) {
                AccessRow(symbol: "mic.fill", title: "Microphone", reason: "To hear you read.",
                          access: model.microphone, settings: SystemLinks.microphonePrivacy)
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 58).padding(.trailing, 16)
                AccessRow(symbol: "waveform", title: "Speech Recognition", reason: "To match what you say to your script.",
                          access: model.speech, settings: SystemLinks.speechPrivacy)
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.07)))
            .padding(.top, 10)
        } footer: {
            Label("Your voice is never recorded or saved.", systemImage: "lock.fill")
                .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6))
            Spacer()
            if model.refused {
                QuietButton("Not Now") { model.skip() }
            } else {
                MainButton("Continue") { model.next() }.disabled(model.asking || model.allowed)
            }
        }
    }
}

private struct AccessRow: View {
    let symbol: String, title: String, reason: String
    let access: WelcomeModel.Access
    let settings: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.glow).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(reason).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.62))
            }
            Spacer()
            switch access {
            case .on:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Color.deep, Color.glow)
                    .transition(.scale(scale: 0.4).combined(with: .opacity)).accessibilityLabel("On")
            case .off: Button("Open Settings", action: settings).buttonStyle(.glass)
            case .unknown: EmptyView()
            }
        }
        .padding(.horizontal, 16).frame(height: 62)
        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: access)
        .accessibilityElement(children: .combine)
    }
}

private struct ReadStep: View {
    @ObservedObject var model: WelcomeModel
    @ObservedObject private var devices = AudioDeviceList.shared
    @ObservedObject private var store = PrefsStore.shared

    var body: some View {
        StepLayout(top: 132) {
            Text(model.finishedReading ? "That’s it. You’re prompting." : "Read this out loud.")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.glow)
                .contentTransition(.opacity).animation(.easeInOut(duration: 0.3), value: model.finishedReading)
            ScriptLine(words: WelcomeModel.practiceWords, said: model.spoken, size: 52, breakAfter: nil, celebrating: model.finishedReading)
            Spacer(minLength: 0)
            if let hint = model.hint, !model.finishedReading {
                Text(hint).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).transition(.opacity)
            }
        } footer: {
            if !model.finishedReading { microphone }
            Spacer(minLength: 12)
            if model.finishedReading { MainButton("Continue") { model.next() } } else { QuietButton("Skip") { model.skip() } }
        }
        .animation(.easeInOut(duration: 0.25), value: model.hint)
        .animation(.easeInOut(duration: 0.3), value: model.finishedReading)
    }

    private var microphone: some View {
        Menu { MicrophoneMenuItems() } label: {
            HStack(spacing: 8) {
                LevelBars(meter: model.audio.meter, active: true)
                Text((AudioDevices.device(uid: store.prefs.audioDeviceUID) ?? devices.defaultInput)?.name ?? "No Microphone")
                    .font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.6)
            }
            .foregroundStyle(.white.opacity(0.7)).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Microphone")
    }
}

private struct HomeStep: View {
    let iconVisible: Bool
    @ObservedObject private var store = PrefsStore.shared
    private var inset: CGFloat { iconVisible ? 28 : 40 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(iconVisible ? "I live up here." : "I live in the menu bar.")
                .font(.system(size: 26, weight: .bold)).tracking(-0.5)
                .accessibilityAddTraits(.isHeader)
            if !iconVisible {
                Text("Yours looks full, so my icon is hidden. Hold ⌘ and drag other icons away to make room, or keep me in the Dock.")
                    .modifier(Supporting()).padding(.top, 6)
                Toggle("Show in the Dock", isOn: $store.prefs.showDockIcon).toggleStyle(.brand).padding(.top, 12)
            }
            VStack(alignment: .leading, spacing: 11) {
                row("doc.on.doc", "Copy any text")
                row("quote.opening", "Click the quotation mark")
                row("play.fill", "Press Start from Clipboard")
            }
            .padding(.top, 16)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                QuietButton("Done") { WelcomeWindowController.shared.finish() }
                Spacer()
                MainButton("Read the Tour") {
                    WelcomeWindowController.shared.finish { PrompterWindowController.shared.open(script: DemoScript.script) }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.top, iconVisible ? 84 : 104).padding(.horizontal, inset).padding(.bottom, iconVisible ? 22 : 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.glow).frame(width: 20)
            Text(text).font(.system(size: 14, weight: .medium))
        }
    }
}

// MARK: - Pieces

private struct StepLayout<Content: View, Footer: View>: View {
    let top: CGFloat
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
            Spacer(minLength: 0)
            HStack(spacing: 14) { footer }.frame(height: 44)
        }
        .foregroundStyle(.white)
        .padding(EdgeInsets(top: top, leading: 48, bottom: 34, trailing: 48))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Big script text whose words dim as they're spoken, like the prompter's.
private struct ScriptLine: View {
    let words: [String]
    let said: Int
    let size: CGFloat
    let breakAfter: Int?
    var celebrating = false

    var body: some View {
        WordFlow(spacing: size * 0.225, lineHeight: size * 1.12, breakAfter: breakAfter) {
            ForEach(words.indices, id: \.self) { i in
                Text(words[i])
                    .font(.system(size: size, weight: .bold)).tracking(size * -0.032)
                    .foregroundStyle(.white.opacity(i < said && !celebrating ? 0.3 : 1))
                    .shadow(color: .glow.opacity(celebrating ? 0.55 : 0), radius: 16)
                    .animation(.easeOut(duration: 0.4).delay(celebrating ? 0.45 + Double(i) * 0.045 : 0), value: i < said && !celebrating)
                    .animation(.easeOut(duration: 0.6).delay(0.45 + Double(i) * 0.045), value: celebrating)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.joined(separator: " "))
        .accessibilityAddTraits(.isHeader)
    }
}

private struct WordFlow: Layout {
    let spacing: CGFloat, lineHeight: CGFloat
    let breakAfter: Int?

    private func places(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for (i, v) in subviews.enumerated() {
            let w = v.sizeThatFits(.unspecified).width
            if x > 0, x + w > width || i == breakAfter { x = 0; y += lineHeight }
            points.append(CGPoint(x: x, y: y))
            widest = max(widest, x + w)
            x += w + spacing
        }
        return (points, CGSize(width: widest, height: y + lineHeight))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(subviews, width: proposal.width ?? .infinity).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, places(subviews, width: bounds.width + 1).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
}

/// Dark teal with a light in it that brightens with the reader's voice.
private struct Backdrop: View {
    @ObservedObject var meter: AudioMeter
    let listening: Bool

    var body: some View {
        let voice = listening ? Double(meter.level) : 0
        ZStack {
            Color.deep
            // Stops follow a bell curve, so the light has no visible center or edge
            RadialGradient(stops: (0...10).map { i in
                let d = Double(i) / 10
                return .init(color: Color(red: 0.045, green: 0.39, blue: 0.47).opacity(0.92 * (exp(-4.2 * d * d) - exp(-4.2)) / (1 - exp(-4.2))), location: d)
            }, center: UnitPoint(x: 0.4, y: 0.42), startRadius: 0, endRadius: 620)
            RadialGradient(colors: [Color.glow.opacity(0.42), .clear], center: UnitPoint(x: 0.42, y: 1.08), startRadius: 0, endRadius: 330)
                .scaleEffect(x: 1.25, y: 0.75 + voice * 0.6, anchor: .bottom)
                .opacity(voice)
                .animation(.easeOut(duration: 0.16), value: voice)
        }
        .accessibilityHidden(true)
    }
}

/// A rounded card that can grow a tail pointing up.
private struct CalloutShape: Shape {
    var corner: CGFloat, tail: CGFloat, tailX: CGFloat
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(corner, .init(tail, tailX)) }
        set { corner = newValue.first; tail = newValue.second.first; tailX = newValue.second.second }
    }
    func path(in r: CGRect) -> Path {
        let card = RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: r)
        guard tail > 0.02 else { return card }
        let h = 11 * tail, w: CGFloat = 15, x = min(max(r.minX + tailX, r.minX + corner + w), r.maxX - corner - w)
        var t = Path()
        t.move(to: CGPoint(x: x - w - 5, y: r.minY + 1))
        t.addQuadCurve(to: CGPoint(x: x - 8, y: r.minY - h * 0.45), control: CGPoint(x: x - w, y: r.minY + 1))
        t.addQuadCurve(to: CGPoint(x: x + 8, y: r.minY - h * 0.45), control: CGPoint(x: x, y: r.minY - h * 1.5))
        t.addQuadCurve(to: CGPoint(x: x + w + 5, y: r.minY + 1), control: CGPoint(x: x + w, y: r.minY + 1))
        t.closeSubpath()
        return card.union(t)
    }
}

/// Rings going out from the menu bar icon. Lines only, so the icon stays clickable.
private struct IconBeacon: View {
    let still: Bool
    @State private var out = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.glow, lineWidth: 2).frame(width: 34, height: 25)
            if !still {
                RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.glow, lineWidth: 1.5).frame(width: 34, height: 25)
                    .scaleEffect(out ? 1.75 : 1).opacity(out ? 0 : 0.9)
                    .animation(.easeOut(duration: 1.5).repeatCount(6, autoreverses: false).delay(0.6), value: out)
            }
        }
        .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.45)))
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { out = true }
    }
}

private struct CloseButton: View {
    @State private var hover = false
    var body: some View {
        HStack {
            Spacer()
            Button { WelcomeWindowController.shared.finish() } label: {
                Image(systemName: "xmark").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white.opacity(hover ? 0.95 : 0.5))
                    .frame(width: 26, height: 26).background(Circle().fill(.white.opacity(hover ? 0.16 : 0.08)))
            }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).onHover { hover = $0 }
            .accessibilityLabel("Close welcome")
        }
        .padding(16)
    }
}

private struct MainButton: View {
    let title: String, action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 10) }
            .buttonStyle(.glassProminent).tint(.brand).controlSize(.extraLarge).keyboardShortcut(.defaultAction)
    }
}

private struct QuietButton: View {
    let title: String, action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 14, weight: .medium)).padding(.horizontal, 6) }
            .buttonStyle(.glass).controlSize(.extraLarge)
    }
}

private struct Heading: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 36, weight: .bold)).tracking(-0.9).accessibilityAddTraits(.isHeader)
    }
}
private struct Supporting: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 14.5)).lineSpacing(2).foregroundStyle(.white.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
    }
}
