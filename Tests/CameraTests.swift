import XCTest
import SwiftUI

final class CameraTests: XCTestCase {
    private let mac = NSRect(x: 0, y: 0, width: 1512, height: 993)
    private let body = CGSize(width: 480, height: 220)
    private let islandSize = CGSize(width: 59, height: 40), notchSize = CGSize(width: 185, height: 32)

    func testTellsIslandNotchAndPlainApart() {
        XCTAssertEqual(CameraArea(cutout: islandSize), .island(islandSize))
        XCTAssertEqual(CameraArea(cutout: notchSize), .notch(notchSize))                                     // 14-inch
        XCTAssertEqual(CameraArea(cutout: CGSize(width: 220, height: 38)), .notch(CGSize(width: 220, height: 38)))   // 16-inch
        XCTAssertEqual(CameraArea(cutout: nil), .none)
    }

    func testPlacements() {
        let island = CameraPlacement(screen: mac, area: .island(islandSize), menuBar: 45, body: body)
        XCTAssertEqual(island.bodyTop, 40)                              // text starts right under the island
        XCTAssertEqual(island.frame, NSRect(x: 472, y: 689, width: 568, height: 304))     // with room for the shadow
        let notch = CameraPlacement(screen: mac, area: .notch(notchSize), menuBar: 33, body: body)
        XCTAssertEqual(notch.bodyTop, 32)                               // joined to the notch
        XCTAssertEqual(notch.frame.maxY, mac.maxY)
        let plain = CameraPlacement(screen: NSRect(x: 1512, y: -87, width: 1920, height: 1080), area: .none, menuBar: 25, body: body)
        XCTAssertEqual(plain.frame.maxY, 993 - 25); XCTAssertEqual(plain.frame.midX, 1512 + 960)
        let huge = CameraPlacement(screen: mac, area: .none, menuBar: 25, body: CGSize(width: 9000, height: 9000))
        XCTAssertLessThanOrEqual(huge.frame.width, mac.width); XCTAssertGreaterThan(huge.frame.minY, 0)
    }

    private func outline(_ area: CameraArea, _ t: Double) -> (Path, CGRect) {
        let p = CameraPlacement(screen: mac, area: area, menuBar: 45, body: body)
        let r = CGRect(origin: .zero, size: p.frame.size)
        return (PrompterShape(placement: p, reveal: t, corner: 22).path(in: r), r)
    }

    func testIslandGrowsIntoTheCard() {
        let start = outline(.island(islandSize), 0).0.boundingRect
        XCTAssertGreaterThan(start.minY, 8); XCTAssertLessThan(start.maxY, 40); XCTAssertLessThan(start.width, 59)
        let end = outline(.island(islandSize), 1).0.boundingRect
        XCTAssertEqual(end, CGRect(x: 44, y: 6, width: 480, height: 254))
        for t in [0, 0.1, 0.5, 1] {         // the island is always part of it, and it stays centered
            let (path, r) = outline(.island(islandSize), t)
            XCTAssertTrue(path.contains(CGPoint(x: r.midX, y: 24)), "\(t)"); XCTAssertEqual(path.boundingRect.midX, r.midX, accuracy: 0.01)
        }
    }
    func testIslandBounceFitsInTheWindow() {
        let (path, r) = outline(.island(islandSize), 1.04)
        XCTAssertGreaterThan(path.boundingRect.width, 480); XCTAssertTrue(r.contains(path.boundingRect))
    }
    func testNotchStaysConnected() {
        for t in [0.2, 0.5, 1.0] {
            let (path, r) = outline(.notch(notchSize), t)
            XCTAssertTrue(path.contains(CGPoint(x: r.midX, y: 5))); XCTAssertTrue(path.contains(CGPoint(x: r.midX, y: 34)), "\(t)")
        }
        let (end, _) = outline(.notch(notchSize), 1)
        XCTAssertFalse(end.contains(CGPoint(x: 60, y: 15)))             // menus stay clickable
        XCTAssertTrue(end.contains(CGPoint(x: 60, y: 120)))
    }
    func testPlainUnrollsFromTheTop() {
        XCTAssertTrue(outline(.none, 0).0.isEmpty)
        let (end, r) = outline(.none, 1); XCTAssertEqual(end.boundingRect, r)
    }
    func testOutlineOnlyEverGrows() {
        for area in [CameraArea.island(islandSize), .notch(notchSize), .none] {
            var last: CGFloat = -1
            for i in 0...40 { let b = outline(area, Double(i) / 40).0.boundingRect; XCTAssertGreaterThanOrEqual(b.maxY + 0.01, last); last = b.isNull ? -1 : b.maxY }
        }
    }
}
