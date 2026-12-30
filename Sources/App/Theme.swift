import SwiftUI
import AppKit

extension Color {
    /// The app's teal, from its icon. Slightly brighter in dark mode.
    static let brand = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.05, green: 0.55, blue: 0.65, alpha: 1)
            : NSColor(srgbRed: 0.00, green: 0.50, blue: 0.60, alpha: 1)
    })

    /// Small text in the menu: quieter than a label, but a step stronger than the system's secondary gray.
    static let quiet = Color.primary.opacity(0.75)
}

/// The system switch in the app's teal. Teal marks what's on and the main action; menus and buttons stay neutral.
struct BrandToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(.brand)
    }
}
extension ToggleStyle where Self == BrandToggleStyle {
    static var brand: BrandToggleStyle { BrandToggleStyle() }
}

/// A soft rounded surface that groups related controls.
struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.05)))
    }
}

/// Voice / Sound / Constant, as three labelled segments.
struct ModePicker: View {
    @Binding var mode: ScrollingMode
    var body: some View {
        HStack(spacing: 3) {
            ForEach(ScrollingMode.allCases) { m in
                let on = m == mode
                Button { mode = m } label: {
                    Label(m.title, systemImage: m.symbol)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.white : Color.primary.opacity(0.7))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Capsule().fill(on ? Color.brand : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .help(m.explanation)
            }
        }
        .padding(3)
        .background(Capsule().fill(.primary.opacity(0.07)))
        .animation(.snappy(duration: 0.2), value: mode)
    }
}
