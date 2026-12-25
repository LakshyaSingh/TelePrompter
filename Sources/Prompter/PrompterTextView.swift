import AppKit
import SwiftUI
import QuartzCore

/// Non-scrollable text view: clicks jump to a word, the wheel is handled by the container.
final class ReaderTextView: NSTextView {
    var onClickCharacter: ((Int) -> Void)?
    private var downPoint: NSPoint = .zero
    private var downEvent: NSEvent?

    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        downEvent = event
    }
    override func mouseDragged(with event: NSEvent) {
        // let the window be dragged from the text area
        if let down = downEvent, window?.isMovable == true {
            downEvent = nil
            downPoint = .init(x: -9999, y: -9999)
            window?.performDrag(with: down)
        }
    }
    override func mouseUp(with event: NSEvent) {
        let p = event.locationInWindow
        guard hypot(p.x - downPoint.x, p.y - downPoint.y) < 4 else { return }
        let local = convert(p, from: nil)
        guard let lm = layoutManager, let tc = textContainer else { return }
        let containerPoint = NSPoint(x: local.x - textContainerOrigin.x, y: local.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let glyph = lm.glyphIndex(for: containerPoint, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        let ch = lm.characterIndexForGlyph(at: glyph)
        onClickCharacter?(ch)
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// NSScrollView swallows wheel events; forward them so the reader controls scrolling itself.
final class ForwardingScrollView: NSScrollView {
    var onScroll: ((NSEvent) -> Void)?
    override func scrollWheel(with event: NSEvent) {
        if let onScroll { onScroll(event) } else { super.scrollWheel(with: event) }
    }
}

final class PrompterReaderView: NSView {
    private let scrollView = ForwardingScrollView()
    private let textView: ReaderTextView
    private let layoutManager = NSLayoutManager()
    private let textStorage = NSTextStorage()
    private let container = NSTextContainer()

    private weak var model: PrompterModel?
    private var style = PrompterStyle()
    private var textRevision = -1
    private var snapRevision = -1
    private var currentOffset: CGFloat = 0
    private var velocity: CGFloat = 0           // scroll speed (pt/s) carried between frames
    private var manualOffset: CGFloat?
    private var scrollIdleWork: DispatchWorkItem?
    private var lastFrameTime: CFTimeInterval = 0
    private var displayLink: CADisplayLink?
    private var highlightedUpTo = 0      // tokens [0, highlightedUpTo) are drawn as "read"
    private var fades: [Int: CFTimeInterval] = [:]   // token index -> fade start time
    private let fadeDuration: CFTimeInterval = 0.9
    private var lastFadeStep: CFTimeInterval = 0
    private let readAlpha: CGFloat = 0.38
    private let commentAlpha: CGFloat = 0.42
    private let readCommentAlpha: CGFloat = 0.2
    private var lastLayoutWidth: CGFloat = -1
    private var lastHeight: CGFloat = -1
    private var textSize: NSSize = .zero      // what relayoutIfNeeded last set

    // Per-token geometry (in text container coordinates)
    private var tokenLineY: [CGFloat] = []
    private var tokenLineH: [CGFloat] = []
    private var tokenInLine: [CGFloat] = []   // fraction of the line already passed when this token is active
    private var geometryValid = false

    init(model: PrompterModel) {
        self.model = model
        layoutManager.addTextContainer(container)
        textStorage.addLayoutManager(layoutManager)
        textView = ReaderTextView(frame: .zero, textContainer: container)
        super.init(frame: .zero)

        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = []      // sized only in relayoutIfNeeded
        textView.textContainerInset = .zero
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        layoutManager.allowsNonContiguousLayout = true
        textView.onClickCharacter = { [weak self] ch in self?.clicked(character: ch) }

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.documentView = textView
        scrollView.onScroll = { [weak self] e in self?.handleScroll(e) }
        scrollView.contentView.postsBoundsChangedNotifications = false
        addSubview(scrollView)

        let link = displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { displayLink?.invalidate() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        relayoutIfNeeded(force: false)
    }

    // MARK: Updates from SwiftUI

    func update(style newStyle: PrompterStyle) {
        let needsText = newStyle.font != style.font || newStyle.fontSize != style.fontSize
            || newStyle.lineSpacing != style.lineSpacing || newStyle.paragraphSpacing != style.paragraphSpacing
            || newStyle.alignment != style.alignment || newStyle.textDirection != style.textDirection
            || newStyle.fontColor != style.fontColor || newStyle.sideMargins != style.sideMargins
        style = newStyle
        if needsText { rebuildText() }
    }

    private func rebuildText() {
        guard let model else { return }
        textRevision = model.textRevision
        let para = NSMutableParagraphStyle()
        para.alignment = style.alignment.nsAlignment
        para.lineHeightMultiple = style.lineSpacing / 100
        para.paragraphSpacing = style.paragraphSpacing
        para.baseWritingDirection = style.textDirection == .rightToLeft ? .rightToLeft : .leftToRight
        let font = style.font.nsFont(size: style.fontSize)
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.fontColor.nsColor, .paragraphStyle: para]
        let attr = NSMutableAttributedString(string: model.text, attributes: base)
        let commentColor = style.fontColor.nsColor.withAlphaComponent(commentAlpha)
        for t in model.tokens where t.isComment {
            attr.addAttribute(.foregroundColor, value: commentColor, range: t.range)
        }
        textStorage.setAttributedString(attr)
        highlightedUpTo = 0
        geometryValid = false
        relayoutIfNeeded(force: true)
        applyHighlight(force: true)
    }

    private func relayoutIfNeeded(force: Bool) {
        let width = max(40, bounds.width - 2 * style.sideMargins)
        guard force || width != lastLayoutWidth || bounds.height != lastHeight || textView.frame.size != textSize else { return }
        lastLayoutWidth = width
        lastHeight = bounds.height
        container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container)
        let pad = bounds.height
        // The padding above the text depends on the window height. Shift by the difference, or the text
        // would be out of view until it glided back after a resize.
        let shift = pad - textView.textContainerInset.height
        currentOffset += shift
        manualOffset = manualOffset.map { $0 + shift }
        textView.textContainerInset = NSSize(width: style.sideMargins, height: pad)
        textView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: used.height + pad * 2)
        textSize = textView.frame.size
        computeGeometry()
        applyOffset()
    }

    private func computeGeometry() {
        guard let model else { return }
        let tokens = model.tokens
        tokenLineY = Array(repeating: 0, count: tokens.count)
        tokenLineH = Array(repeating: 0, count: tokens.count)
        tokenInLine = Array(repeating: 0, count: tokens.count)
        var lineStart = 0
        var currentLineY: CGFloat = -1
        func finishLine(_ end: Int) {
            let n = end - lineStart
            guard n > 0 else { return }
            for k in 0..<n { tokenInLine[lineStart + k] = CGFloat(k) / CGFloat(n) }
        }
        for (i, t) in tokens.enumerated() {
            guard t.range.location < textStorage.length else { continue }
            let glyph = layoutManager.glyphIndexForCharacter(at: t.range.location)
            let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            if rect.minY != currentLineY {
                finishLine(i)
                lineStart = i
                currentLineY = rect.minY
            }
            tokenLineY[i] = rect.minY
            tokenLineH[i] = rect.height
        }
        finishLine(tokens.count)
        geometryValid = true
    }

    // MARK: Frame loop

    @objc private func step(_ link: CADisplayLink) {
        guard let model else { return }
        let now = link.timestamp
        let dt = lastFrameTime == 0 ? 1.0 / 60 : min(0.1, now - lastFrameTime)
        lastFrameTime = now

        if model.textRevision != textRevision { rebuildText() }
        model.tick(dt: dt)
        guard geometryValid, !model.tokens.isEmpty, bounds.height > 0 else { return }

        let target: CGFloat
        if let manual = manualOffset {
            target = manual
        } else {
            target = targetOffset(model: model)
        }
        applyHighlight(force: false)
        if model.snapRevision != snapRevision {
            snapRevision = model.snapRevision
            currentOffset = target
            velocity = 0
        } else if manualOffset != nil {
            // the user's own scrolling follows the fingers directly
            currentOffset += (target - currentOffset) * (1 - exp(-CGFloat(dt) * 30))
            velocity = 0
        } else {
            stepSpring(toward: target, dt: CGFloat(dt))
        }
        applyOffset()
        updateFades()
    }

    private func applyOffset() {
        // align to whole device pixels so glyphs don't shimmer while moving
        let scale = window?.backingScaleFactor ?? 2
        let y = (currentOffset * scale).rounded() / scale
        if scrollView.contentView.bounds.origin.y != y {
            scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: y))
        }
    }

    /// Critically damped spring: keeps momentum between word updates, so motion is one continuous glide
    /// instead of a kick per word. Speed is capped so skipping ahead glides calmly rather than lurching.
    private func stepSpring(toward target: CGFloat, dt: CGFloat) {
        let omega: CGFloat = style.mode == .voice ? 3.6 : 6.0
        let maxSpeed = min(900, max(260, bounds.height * 1.1))
        let steps = 4
        let h = dt / CGFloat(steps)
        for _ in 0..<steps {
            let accel = omega * omega * (target - currentOffset) - 2 * omega * velocity
            velocity += accel * h
            velocity = max(-maxSpeed, min(maxSpeed, velocity))
            currentOffset += velocity * h
        }
        if abs(target - currentOffset) < 0.05 && abs(velocity) < 0.5 {
            currentOffset = target
            velocity = 0
        }
    }

    private func yForToken(_ i: Int) -> CGFloat {
        guard i < tokenLineY.count else { return tokenLineY.last ?? 0 }
        if style.incrementalScrolling {
            return tokenLineY[i] + tokenInLine[i] * tokenLineH[i]
        }
        return tokenLineY[i]
    }

    private func targetOffset(model: PrompterModel) -> CGFloat {
        let tp = model.tokenPosition(at: model.scrollPosition)
        var y = yForToken(tp.token)
        if style.incrementalScrolling, tp.frac > 0 {
            y += (yForToken(tp.next) - y) * tp.frac
        }
        let lineH = tp.token < tokenLineH.count ? tokenLineH[tp.token] : 0
        let pad = textView.textContainerInset.height
        let activeY = bounds.height * style.activeLine / 100
        var offset = pad + y + lineH / 2 - activeY
        if !style.startAtActiveLine {
            // Before the first word is read, show the script from its top (including leading [comments]).
            if model.wordPos <= 0.001 { offset = pad - 6 }
            offset = max(offset, pad - 6)
        }
        return offset
    }

    /// Words you have spoken fade out gradually, one after another, instead of switching color at once.
    private func applyHighlight(force: Bool) {
        guard let model, !model.tokens.isEmpty else { return }
        let tokens = model.tokens
        let active = min(model.tokenPosition().token, tokens.count)
        guard force || active != highlightedUpTo else { return }
        let now = CACurrentMediaTime()
        let jump = force || abs(active - highlightedUpTo) > 24 || model.snapRevision != snapRevision
        if active > highlightedUpTo && !jump {
            // stagger new words so the fade sweeps across them
            let count = active - highlightedUpTo
            let step = min(0.06, 0.35 / Double(max(1, count)))
            for (k, i) in (highlightedUpTo..<active).enumerated() { fades[i] = now + Double(k) * step }
        } else {
            let lo = jump ? 0 : active
            let hi = jump ? tokens.count : highlightedUpTo
            for i in lo..<min(hi, tokens.count) {
                fades[i] = nil
                let t = tokens[i]
                if i < active {
                    layoutManager.addTemporaryAttribute(.foregroundColor, value: color(for: t, progress: 1), forCharacterRange: t.range)
                } else {
                    layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: t.range)
                }
            }
        }
        highlightedUpTo = active
    }

    private func color(for t: Token, progress p: CGFloat) -> NSColor {
        let from: CGFloat = t.isComment ? commentAlpha : 1
        let to: CGFloat = t.isComment ? readCommentAlpha : readAlpha
        let eased = 1 - pow(1 - p, 3)
        return style.fontColor.nsColor.withAlphaComponent(from + (to - from) * eased)
    }

    private func updateFades() {
        guard !fades.isEmpty, let tokens = model?.tokens else { return }
        let now = CACurrentMediaTime()
        // Each step repaints text, the costliest thing here; 30 steps a second is plenty for a slow fade.
        guard now - lastFadeStep >= 1.0 / 31 else { return }
        lastFadeStep = now
        for (i, start) in fades {
            guard i < tokens.count else { fades[i] = nil; continue }
            let p = (now - start) / fadeDuration
            if p < 0 { continue }
            let t = tokens[i]
            layoutManager.addTemporaryAttribute(.foregroundColor, value: color(for: t, progress: CGFloat(min(1, p))), forCharacterRange: t.range)
            if p >= 1 { fades[i] = nil }
        }
    }

    // MARK: Interaction

    private func tokenIndex(forCharacter ch: Int) -> Int? {
        guard let tokens = model?.tokens, !tokens.isEmpty else { return nil }
        var lo = 0, hi = tokens.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if tokens[mid].range.location <= ch { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    private func clicked(character ch: Int) {
        guard let model, let t = tokenIndex(forCharacter: ch) else { return }
        manualOffset = nil
        model.userScrolling = false
        model.jump(toToken: t)
    }

    override func scrollWheel(with event: NSEvent) { handleScroll(event) }

    /// Scrolling stays within the script: from its first line at the top to its last line on the active line.
    private func scrollRange() -> ClosedRange<CGFloat> {
        let pad = textView.textContainerInset.height
        let activeY = bounds.height * style.activeLine / 100
        let firstH = tokenLineH.first ?? 0
        let lo = style.startAtActiveLine ? pad + firstH / 2 - activeY : pad - 6
        let lastY = tokenLineY.last ?? 0
        let lastH = tokenLineH.last ?? 0
        let hi = max(lo, pad + lastY + lastH / 2 - activeY)
        return lo...hi
    }

    private func handleScroll(_ event: NSEvent) {
        guard let model, geometryValid else { return }
        var delta = event.scrollingDeltaY
        if style.mirrorVertical { delta = -delta }
        if !event.hasPreciseScrollingDeltas { delta *= 12 }
        let base = manualOffset ?? currentOffset
        let r = scrollRange()
        manualOffset = min(max(r.lowerBound, base - delta), r.upperBound)
        model.userScrolling = true
        scrollIdleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finishManualScroll() }
        scrollIdleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// The line at the active line position becomes the place you continue reading.
    private func finishManualScroll() {
        guard let model, let offset = manualOffset else { return }
        let pad = textView.textContainerInset.height
        let y = offset + bounds.height * style.activeLine / 100 - pad
        var best = 0
        for (i, ly) in tokenLineY.enumerated() {
            if ly + tokenLineH[i] / 2 <= y || i == 0 { best = i } else { break }
        }
        // first token of that line
        let lineY = tokenLineY.isEmpty ? 0 : tokenLineY[best]
        while best > 0 && tokenLineY[best - 1] == lineY { best -= 1 }
        model.pickUp(atToken: best)
        currentOffset = offset
        manualOffset = nil
        model.userScrolling = false
    }

    // Hover tracking for "Pause Scrolling on Hover"
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }
    override func mouseEntered(with event: NSEvent) { model?.isHovering = true }
    override func mouseExited(with event: NSEvent) { model?.isHovering = false }
}

struct PrompterReader: NSViewRepresentable {
    @ObservedObject var model: PrompterModel
    var style: PrompterStyle

    func makeNSView(context: Context) -> PrompterReaderView {
        let v = PrompterReaderView(model: model)
        v.update(style: style)
        return v
    }
    func updateNSView(_ nsView: PrompterReaderView, context: Context) {
        nsView.update(style: style)
    }
}

// MARK: - Inline editor

final class EditorBox: ObservableObject {
    weak var textView: NSTextView?
}

struct ScriptEditor: NSViewRepresentable {
    let initialText: String
    let caret: Int
    let style: PrompterStyle
    let box: EditorBox

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        let tv = scroll.documentView as! NSTextView
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.font = style.font.nsFont(size: style.fontSize)
        tv.textColor = style.fontColor.nsColor
        tv.insertionPointColor = style.fontColor.nsColor
        tv.textContainerInset = NSSize(width: max(4, style.sideMargins - 5), height: 8)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        let para = NSMutableParagraphStyle()
        para.lineHeightMultiple = style.lineSpacing / 100
        para.paragraphSpacing = style.paragraphSpacing
        para.alignment = style.alignment.nsAlignment
        tv.defaultParagraphStyle = para
        tv.typingAttributes[.paragraphStyle] = para
        tv.string = initialText
        tv.textStorage?.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: (initialText as NSString).length))
        let loc = min(caret, (initialText as NSString).length)
        tv.setSelectedRange(NSRange(location: loc, length: 0))
        box.textView = tv
        DispatchQueue.main.async {
            tv.window?.makeKeyAndOrderFront(nil)
            tv.window?.makeFirstResponder(tv)
            tv.scrollRangeToVisible(NSRange(location: loc, length: 0))
        }
        return scroll
    }
    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}
