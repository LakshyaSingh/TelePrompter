import SwiftUI
import AppKit

/// A miniature prompter showing the current text settings.
struct StylePreview: View {
    let style: PrompterStyle

    var body: some View {
        SampleText(style: style)
            .padding(.horizontal, min(style.sideMargins, 100) + 4)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 104, alignment: .top)
            .scaleEffect(x: style.mirrorHorizontal ? -1 : 1, y: style.mirrorVertical ? -1 : 1)
            .background(style.solidBackground
                        ? AnyShapeStyle(style.backgroundColor.color.opacity(style.backgroundOpacity / 100))
                        : AnyShapeStyle(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.11)], startPoint: .top, endPoint: .bottom)))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.1)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of the prompter text")
    }
}

/// AppKit text, so line spacing and fonts match the real prompter exactly.
private struct SampleText: NSViewRepresentable {
    let style: PrompterStyle

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.isSelectable = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let para = NSMutableParagraphStyle()
        para.alignment = style.alignment.nsAlignment
        para.lineHeightMultiple = style.lineSpacing / 100
        para.paragraphSpacing = style.paragraphSpacing
        para.baseWritingDirection = style.textDirection == .rightToLeft ? .rightToLeft : .leftToRight
        let color = style.fontColor.nsColor
        func part(_ s: String, _ alpha: CGFloat) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: style.font.nsFont(size: style.fontSize), .paragraphStyle: para,
                                                       .foregroundColor: color.withAlphaComponent(alpha)])
        }
        let text = NSMutableAttributedString(attributedString: part("Words you've read fade away, ", 0.38))
        text.append(part("and the next ones stay bright.\nThis is how your script will look.", 1))
        field.attributedStringValue = text
    }
}
