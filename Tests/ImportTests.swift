import XCTest
import AppKit
import CoreText

final class ImportTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func write(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    func testWordRichTextAndOpenDocument() throws {
        let doc = NSAttributedString(string: "Good morning.\nThanks for coming, José.", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        for (ext, type) in [("docx", NSAttributedString.DocumentType.officeOpenXML), ("rtf", .rtf), ("odt", .openDocument), ("doc", .docFormat)] {
            let data = try doc.data(from: NSRange(location: 0, length: doc.length), documentAttributes: [.documentType: type])
            XCTAssertEqual(try DocumentImporter.text(from: write("a.\(ext)", data)), "Good morning.\nThanks for coming, José.", ext)
        }
    }

    func testMarkdownKeepsWordsOnly() throws {
        let md = "---\ntitle: x\n---\n# Welcome\n\nThis is **really** _good_ and `simple`.\n- [Read more](https://example.com)\n- [ ] snake_case stays\n\n```\ncode\n```\n> Quote [smile]\n***\n2 * 3 * 4"
        XCTAssertEqual(try DocumentImporter.text(from: write("a.md", Data(md.utf8))),
                       "Welcome\n\nThis is really good and simple.\nRead more\nsnake_case stays\n\nQuote [smile]\n2 * 3 * 4")
    }

    func testPDFJoinsWrappedLines() throws {
        let text = "We started this project because reading from notes makes people look away from the camera, and that breaks the connection with everyone who is watching.\nThe second paragraph is short."
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 400, height: 400)
        let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        let setter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)]))
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box.insetBy(dx: 30, dy: 30), transform: nil), nil), ctx)
        ctx.endPDFPage(); ctx.closePDF()
        XCTAssertEqual(try DocumentImporter.text(from: write("a.pdf", data as Data)), text)
    }

    func testPowerPointNotesFollowSlideOrder() throws {
        let r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let ns = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:r=\"\(r)\""
        func rels(_ items: [(String, String, String)]) -> Data {
            Data(("<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
                + items.map { "<Relationship Id=\"\($0.0)\" Type=\"\(r)/\($0.1)\" Target=\"\($0.2)\"/>" }.joined() + "</Relationships>").utf8)
        }
        func notes(_ paragraphs: String) -> Data {
            Data("<?xml version=\"1.0\"?><p:notes \(ns)><p:cSld><p:spTree><p:sp><p:nvSpPr><p:nvPr><p:ph type=\"body\" idx=\"1\"/></p:nvPr></p:nvSpPr><p:txBody>\(paragraphs)</p:txBody></p:sp><p:sp><p:nvSpPr><p:nvPr><p:ph type=\"sldNum\"/></p:nvPr></p:nvSpPr><p:txBody><a:p><a:fld><a:t>7</a:t></a:fld></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:notes>".utf8)
        }
        // slide2 is shown first, slide3 has no notes, slide1 is last
        _ = try write("d/ppt/presentation.xml", Data("<?xml version=\"1.0\"?><p:presentation \(ns)><p:sldIdLst><p:sldId id=\"257\" r:id=\"rId3\"/><p:sldId id=\"258\" r:id=\"rId4\"/><p:sldId id=\"256\" r:id=\"rId2\"/></p:sldIdLst></p:presentation>".utf8))
        _ = try write("d/ppt/_rels/presentation.xml.rels", rels([("rId2", "slide", "slides/slide1.xml"), ("rId3", "slide", "slides/slide2.xml"), ("rId4", "slide", "slides/slide3.xml")]))
        _ = try write("d/ppt/slides/_rels/slide1.xml.rels", rels([("rId1", "notesSlide", "../notesSlides/notesSlide1.xml")]))
        _ = try write("d/ppt/slides/_rels/slide2.xml.rels", rels([("rId9", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId1", "notesSlide", "../notesSlides/notesSlide2.xml")]))
        _ = try write("d/ppt/slides/_rels/slide3.xml.rels", rels([]))
        _ = try write("d/ppt/notesSlides/notesSlide1.xml", notes("<a:p><a:r><a:t>Thank you.</a:t></a:r></a:p>"))
        _ = try write("d/ppt/notesSlides/notesSlide2.xml", notes("<a:p><a:r><a:t>Hello </a:t></a:r><a:r><a:t>everyone &amp; welcome.</a:t></a:r></a:p><a:p><a:r><a:t>Let's begin.</a:t></a:r></a:p>"))
        let deck = folder.appendingPathComponent("my deck.pptx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); zip.arguments = ["-qr", deck.path, "."]
        zip.currentDirectoryURL = folder.appendingPathComponent("d")
        try zip.run(); zip.waitUntilExit()
        XCTAssertEqual(try DocumentImporter.text(from: deck), "[Slide 1]\nHello everyone & welcome.\nLet's begin.\n\n[Slide 3]\nThank you.")
    }

    func testHelpfulErrors() throws {
        XCTAssertThrowsError(try DocumentImporter.text(from: write("a.key", Data("x".utf8)))) { XCTAssertTrue($0.localizedDescription.contains("Export")) }
        XCTAssertThrowsError(try DocumentImporter.text(from: write("a.png", Data("x".utf8))))
        XCTAssertThrowsError(try DocumentImporter.text(from: write("empty.txt", Data(" \n".utf8))))
        XCTAssertThrowsError(try DocumentImporter.text(from: write("bad.pptx", Data("not a zip".utf8))))
        XCTAssertThrowsError(try DocumentImporter.text(from: write("bad.pdf", Data("nope".utf8))))
    }

    func testVersions() {
        XCTAssertTrue(AppVersion("v1.10.0")! > AppVersion("1.9.9")!)
        XCTAssertTrue(AppVersion("1.1")! == AppVersion("1.1.0")!)
        XCTAssertFalse(AppVersion("1.0.0")! > AppVersion("1.1.0")!)
        XCTAssertNil(AppVersion("nightly")); XCTAssertNil(AppVersion(""))
    }
}
