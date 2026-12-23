import SwiftUI
import AppKit
import Combine

enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case general, scrolling, voiceCommands, remotes, scripts, presets, menuBar, stats, help, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .scrolling: "Scrolling"
        case .voiceCommands: "Voice Commands"
        case .remotes: "Remotes"
        case .scripts: "Scripts"
        case .presets: "Presets"
        case .menuBar: "Menu Bar"
        case .stats: "Stats"
        case .help: "Help"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .scrolling: "scroll.fill"
        case .voiceCommands: "text.bubble.fill"
        case .remotes: "gamecontroller.fill"
        case .scripts: "doc.text.fill"
        case .presets: "slider.horizontal.3"
        case .menuBar: "menubar.rectangle"
        case .stats: "chart.bar.fill"
        case .help: "questionmark"
        case .about: "info"
        }
    }

    /// System Settings–style icon tint.
    var color: Color {
        switch self {
        case .general: .gray
        case .scrolling: .blue
        case .voiceCommands: .purple
        case .remotes: .orange
        case .scripts: .teal
        case .presets: .indigo
        case .menuBar: .cyan
        case .stats: .green
        case .help: .blue
        case .about: .gray
        }
    }

    /// One line under the page title.
    var summary: String {
        switch self {
        case .general: "How your script looks and where the prompter sits."
        case .scrolling: "What makes the script move."
        case .voiceCommands: "Move around your script by speaking."
        case .remotes: "Control the prompter with keys, pedals and controllers."
        case .scripts: "Everything you've prompted, ready to use again."
        case .presets: "Save a look and switch to it in one click."
        case .menuBar: "Choose what appears when you click the menu bar icon."
        case .stats: "How much you've said so far."
        case .help: "Setup, tips and tricks."
        case .about: "Version and details."
        }
    }

    /// Words used by sidebar search.
    var keywords: String {
        switch self {
        case .general: "appearance hidden screen sharing recording text direction alignment font size line spacing paragraph margins empty lines reading active line incremental mirroring mirror vertical horizontal colors background solid window dock remember follow mouse icon restore defaults"
        case .scrolling: "mode voice sound constant recognition language dictation backward speed sensitivity audio input microphone level hover pause listening range"
        case .voiceCommands: "voice commands phrases start end paragraph sentence mirroring follow mouse"
        case .remotes: "remote controller keyboard pedal clicker game button shortcuts"
        case .scripts: "scripts library clipboard delete demo search copy"
        case .presets: "presets save restore settings"
        case .menuBar: "menu bar popover quick settings controls"
        case .stats: "stats words spoken milestones usage"
        case .help: "help speech recognition dictation siri microphone menu bar icon brackets shortcuts"
        case .about: "about version license"
        }
    }

    static let groups: [[SettingsPage]] = [[.general], [.scrolling, .voiceCommands, .remotes], [.scripts, .presets, .menuBar], [.stats, .help, .about]]
}

final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage? = .general
}

final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private let nav = SettingsNavigation()
    private var titleSub: AnyCancellable?

    func show(page: SettingsPage?) {
        if let page { nav.page = page }
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(nav: nav))
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.toolbar = NSToolbar()              // empty: gives the taller title bar, so the window buttons sit inside the sidebar
            w.toolbarStyle = .unified
            w.titleVisibility = .hidden          // the page draws its own title
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none
            w.setContentSize(NSSize(width: 860, height: 620))
            w.minSize = NSSize(width: 800, height: 460)
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("SettingsWindowWide")
            window = w
            titleSub = nav.$page.sink { [weak w] p in w?.title = (p ?? .general).title }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var nav: SettingsNavigation

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(nav: nav)
                .frame(width: 224)
                .padding([.leading, .vertical], 8)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((nav.page ?? .general).title).font(.system(size: 20, weight: .bold))
                    Text((nav.page ?? .general).summary).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.leading, 30)              // lines up with the text inside the form cards
                .padding(.top, 20)
                page.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .frame(minWidth: 800, minHeight: 460)
    }

    @ViewBuilder private var page: some View {
        Group {
            switch nav.page ?? .general {
            case .general: GeneralSettings()
            case .scrolling: ScrollingSettings()
            case .voiceCommands: VoiceCommandSettings()
            case .remotes: RemoteSettings()
            case .scripts: ScriptsSettings().padding(.horizontal, 16).padding(.top, 10)
            case .presets: PresetsSettings()
            case .menuBar: MenuBarSettings()
            case .stats: StatsSettings()
            case .help: HelpSettings()
            case .about: AboutSettings()
            }
        }
        .scrollContentBackground(.hidden)
        .padding(.top, 2)
    }
}

// MARK: - Sidebar

/// A floating panel with a quiet selection. Up and down arrows move between pages.
struct SettingsSidebar: View {
    @ObservedObject var nav: SettingsNavigation
    @State private var search = ""
    @FocusState private var listFocused: Bool
    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    private var groups: [[SettingsPage]] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return SettingsPage.groups }
        return SettingsPage.groups.map { $0.filter { $0.title.lowercased().contains(q) || $0.keywords.contains(q) } }.filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
                .padding(.horizontal, 12)
                .padding(.top, 46)               // clears the window buttons
                .padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 14) {
                    if groups.isEmpty {
                        Text("No results for “\(search)”")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .padding(.top, 12)
                    }
                    ForEach(groups, id: \.self) { group in
                        VStack(spacing: 2) {
                            ForEach(group) { page in
                                SidebarRow(page: page, selected: nav.page == page) {
                                    nav.page = page
                                    listFocused = true
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            .focusable()
            .focused($listFocused)
            .focusEffectDisabled()
            .onMoveCommand(perform: move)
        }
        .background(shape.fill(.primary.opacity(0.045)))
        .overlay(shape.strokeBorder(.primary.opacity(0.07), lineWidth: 1))
        .clipShape(shape)
        .onAppear { DispatchQueue.main.async { listFocused = true } }   // otherwise Search takes the cursor
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            TextField("Search", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onSubmit { if let first = groups.first?.first { nav.page = first } }
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(.primary.opacity(0.07)))
    }

    private func move(_ direction: MoveCommandDirection) {
        let pages = groups.flatMap { $0 }
        guard !pages.isEmpty, direction == .up || direction == .down else { return }
        guard let i = pages.firstIndex(where: { $0 == nav.page }) else { nav.page = pages[0]; return }
        nav.page = pages[max(0, min(pages.count - 1, i + (direction == .down ? 1 : -1)))]
    }
}

struct SidebarRow: View {
    let page: SettingsPage
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SettingsIcon(symbol: page.symbol, color: page.color)
                Text(page.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary.opacity(selected ? 1 : 0.72))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(selected ? 0.11 : hover ? 0.05 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingsIcon: View {
    let symbol: String
    var color: Color = .blue
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
            .frame(width: 22, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.18), color.mix(with: .black, by: 0.12)],
                                         startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
    }
}

// MARK: - Reusable rows

struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct DescribedRow<Content: View>: View {
    let description: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            content
            if let description { Footnote(description) }
        }
    }
}

struct SliderRow: View {
    let title: String
    var leading: AnyView? = nil
    var trailing: AnyView? = nil
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer()
            if let leading { leading.foregroundStyle(.secondary) }
            Group {
                if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
            }
            .labelsHidden().tint(.brand).frame(width: 160)
            if let trailing { trailing.foregroundStyle(.secondary) }
            Text(format(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
    }
}

struct ProBadge: View {
    let text: String
    var color: Color = .blue
    var body: some View {
        Text(text).font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.2)))
            .foregroundStyle(color)
    }
}
