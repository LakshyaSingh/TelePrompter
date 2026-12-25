import SwiftUI
import AppKit

/// What surrounds the camera at the top of a screen.
enum CameraArea: Equatable {
    case island(CGSize)     // a pill floating in the menu bar, with menu bar all around it
    case notch(CGSize)      // a cutout joined to the top edge
    case none

    /// macOS only gives the size of the area to avoid. An island is compact; a notch is many times wider than tall.
    init(cutout: CGSize?) {
        guard let c = cutout, c.width > 0, c.height > 0 else { self = .none; return }
        self = c.width / c.height < 3 ? .island(c) : .notch(c)
    }

    var settingTitle: String {
        switch self {
        case .island: "Open from the Dynamic Island"
        case .notch: "Open from the Notch"
        case .none: "Hang from the Top"
        }
    }
    var tileTitle: String {
        switch self {
        case .island: "In the Island"
        case .notch: "In the Notch"
        case .none: "At the Top"
        }
    }
}

/// Where the prompter goes when it sits at the camera, and the spot it grows out of.
struct CameraPlacement: Equatable {
    let area: CameraArea
    let frame: NSRect           // the window, on screen
    let bodyTop: CGFloat        // where the prompter itself starts, measured down from the window's top
    let origin: CGSize          // size of the spot at the window's top center that it emerges from

    init(screen: NSRect, area: CameraArea, menuBar: CGFloat, body: CGSize) {
        self.area = area
        let width = min(body.width, screen.width - 40)
        let height = min(body.height, screen.height * 0.8)
        var top = screen.maxY
        switch area {
        case .island(let c):
            bodyTop = max(menuBar, c.height) + 6    // a card just below the menu bar; the island can widen above it
            origin = c
        case .notch(let c):
            bodyTop = c.height                      // joined to the notch
            origin = c
        case .none:
            bodyTop = 0
            origin = CGSize(width: width, height: 0)
            top -= menuBar
        }
        frame = NSRect(x: (screen.midX - width / 2).rounded(), y: top - bodyTop - height, width: width, height: bodyTop + height)
    }

    /// The narrowest camera area seen on each display. The island widens while the microphone is on,
    /// and shouldn't be mistaken for a notch then.
    private static var narrowest: [CGDirectDisplayID: CGSize] = [:]

    private static func area(of screen: NSScreen) -> CameraArea {
        guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
              right.minX > left.maxX else { return .none }
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        let now = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        if let seen = narrowest[id], seen.width <= now.width, seen.height == now.height { return CameraArea(cutout: seen) }
        narrowest[id] = now
        return CameraArea(cutout: now)
    }

    /// The MacBook's own screen if its camera area is known, otherwise the main one.
    private static var screen: NSScreen? {
        NSScreen.screens.first { area(of: $0) != .none } ?? NSScreen.main ?? NSScreen.screens.first
    }

    static var currentArea: CameraArea { screen.map(area(of:)) ?? .none }

    static func current(body: CGSize) -> CameraPlacement? {
        guard let s = screen else { return nil }
        return CameraPlacement(screen: s.frame, area: area(of: s), menuBar: max(0, s.frame.maxY - s.visibleFrame.maxY), body: body)
    }
}

/// The prompter's outline. Floating, it's a rounded rectangle. At the camera, `reveal` takes it from
/// hidden (0) to fully open (1), in a way that suits what's around the camera.
struct PrompterShape: Shape {
    var placement: CameraPlacement?
    var reveal: Double
    var corner: CGFloat

    var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    func path(in r: CGRect) -> Path {
        guard let placement else { return RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: r) }
        let t = min(1, max(0, reveal))
        switch placement.area {
        case .island: return drop(placement, t, r)
        case .notch: return spill(placement, t, r)
        case .none: return unroll(t, r)
        }
    }

    private func mix(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * t }
    /// Progress through one part of the animation, eased at both ends.
    private func stage(_ t: Double, _ from: Double, _ to: Double) -> Double {
        let x = min(1, max(0, (t - from) / (to - from)))
        return x * x * (3 - 2 * x)
    }

    /// Island: a drop stretches down, its thread thins and lets go, and it spreads into a card.
    private func drop(_ p: CameraPlacement, _ t: Double, _ r: CGRect) -> Path {
        // Starts slightly inside the island, so nothing shows until it moves
        let pill = CGRect(x: r.midX - p.origin.width / 2, y: r.minY, width: p.origin.width, height: p.origin.height).insetBy(dx: 8, dy: 8)
        let top = mix(pill.minY, r.minY + p.bodyTop, stage(t, 0, 0.5))
        let bottom = max(top + pill.height * 0.9, mix(pill.maxY, r.maxY, stage(t, 0.05, 1)))
        let width = mix(pill.width, r.width, stage(t, 0.2, 1))
        let card = CGRect(x: r.midX - width / 2, y: top, width: width, height: bottom - top)
        var path = RoundedRectangle(cornerRadius: min(mix(pill.height / 2, corner, stage(t, 0.3, 1)), card.height / 2), style: .continuous).path(in: card)

        let hold = 1 - stage(t, 0.35, 0.65)         // how much the thread still holds on
        if hold > 0.02, card.minY > pill.midY {
            let y0 = pill.midY, y1 = card.minY + 10, waist = pill.width / 2 * hold
            let wide = pill.width / 2, foot = min(card.width / 2, wide + 14 * hold), mid = (pill.maxY + card.minY) / 2
            var thread = Path()
            thread.move(to: CGPoint(x: r.midX - wide, y: y0))
            thread.addQuadCurve(to: CGPoint(x: r.midX - waist, y: mid), control: CGPoint(x: r.midX - waist, y: pill.maxY))
            thread.addQuadCurve(to: CGPoint(x: r.midX - foot, y: y1), control: CGPoint(x: r.midX - waist, y: card.minY))
            thread.addLine(to: CGPoint(x: r.midX + foot, y: y1))
            thread.addQuadCurve(to: CGPoint(x: r.midX + waist, y: mid), control: CGPoint(x: r.midX + waist, y: card.minY))
            thread.addQuadCurve(to: CGPoint(x: r.midX + wide, y: y0), control: CGPoint(x: r.midX + waist, y: pill.maxY))
            thread.closeSubpath()
            path = path.union(thread).union(Capsule().path(in: pill))
        }
        return path
    }

    /// Notch: it lengthens, then widens into the panel, staying one piece.
    private func spill(_ p: CameraPlacement, _ t: Double, _ r: CGRect) -> Path {
        let half = min(p.origin.width, r.width) / 2
        let shoulder = r.minY + p.bodyTop
        let bottom = mix(shoulder, r.maxY, stage(t, 0, 0.9))
        let reach = mix(half, r.width / 2, stage(t, 0.15, 1))           // half the body's current width
        let step = reach - half
        let round = min(corner, max(0, bottom - shoulder) / 2)
        let flare = min(10, step / 2), top = min(18, step / 2, round)
        var path = Path()
        path.move(to: CGPoint(x: r.midX - half, y: r.minY))
        path.addLine(to: CGPoint(x: r.midX + half, y: r.minY))
        path.addLine(to: CGPoint(x: r.midX + half, y: shoulder - flare))
        path.addQuadCurve(to: CGPoint(x: r.midX + half + flare, y: shoulder), control: CGPoint(x: r.midX + half, y: shoulder))
        path.addArc(tangent1End: CGPoint(x: r.midX + reach, y: shoulder), tangent2End: CGPoint(x: r.midX + reach, y: bottom), radius: top)
        path.addArc(tangent1End: CGPoint(x: r.midX + reach, y: bottom), tangent2End: CGPoint(x: r.midX, y: bottom), radius: round)
        path.addArc(tangent1End: CGPoint(x: r.midX - reach, y: bottom), tangent2End: CGPoint(x: r.midX - reach, y: shoulder), radius: round)
        path.addArc(tangent1End: CGPoint(x: r.midX - reach, y: shoulder), tangent2End: CGPoint(x: r.midX, y: shoulder), radius: top)
        path.addLine(to: CGPoint(x: r.midX - half - flare, y: shoulder))
        path.addQuadCurve(to: CGPoint(x: r.midX - half, y: shoulder - flare), control: CGPoint(x: r.midX - half, y: shoulder))
        path.closeSubpath()
        return path
    }

    /// No camera area: it unrolls from under the menu bar.
    private func unroll(_ t: Double, _ r: CGRect) -> Path {
        let width = mix(r.width * 0.9, r.width, stage(t, 0, 1)), height = r.height * stage(t, 0, 1)
        guard height > 0.5 else { return Path() }
        return UnevenRoundedRectangle(cornerRadii: .init(bottomLeading: min(corner, height / 2), bottomTrailing: min(corner, height / 2)), style: .continuous)
            .path(in: CGRect(x: r.midX - width / 2, y: r.minY, width: width, height: height))
    }
}
