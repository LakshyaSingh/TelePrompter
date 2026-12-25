import AppKit
import PDFKit
import UniformTypeIdentifiers

/// Turns a document into script text.
enum DocumentImporter {
    struct ImportError: LocalizedError { let errorDescription: String? }

    static let extensions = ["txt", "text", "md", "markdown", "rtf", "rtfd", "doc", "docx", "odt", "pdf", "pptx"]
    static var contentTypes: [UTType] { extensions.compactMap { UTType(filenameExtension: $0) } }
    private static let maxBytes = 100_000_000

    static func canOpen(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    static func text(from url: URL) throws -> String {
        let name = url.lastPathComponent
        guard canOpen(url) else {
            throw ImportError(errorDescription: url.pathExtension.lowercased() == "key"
                ? "Keynote files can't be read directly. In Keynote, choose File > Export To > PowerPoint, then open that."
                : "TelePrompter can't open “\(name)”. Try Word, PDF, PowerPoint, Markdown, RTF or plain text.")
        }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
            throw ImportError(errorDescription: "“\(name)” is too large to open as a script.")
        }
        let raw: String
        switch url.pathExtension.lowercased() {
        case "txt", "text": raw = try plainText(url)
        case "md", "markdown": raw = markdown(try plainText(url))
        case "pdf": raw = try pdf(url)
        case "pptx": raw = try speakerNotes(url)
        default:
            // Word, RTF and OpenDocument, through the system's own readers
            raw = try NSAttributedString(url: url, options: [:], documentAttributes: nil).string
        }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{FFFC}", with: "")          // embedded pictures
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ImportError(errorDescription: "There's no text in “\(name)”.") }
        return text
    }

    private static func plainText(_ url: URL) throws -> String {
        var encoding = String.Encoding.utf8
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        return try String(contentsOf: url, usedEncoding: &encoding)
    }

    // MARK: Markdown

    /// Keeps the words and drops the formatting marks. Link addresses, code blocks and front matter go too.
    static func markdown(_ source: String) -> String {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines.removeSubrange(0...end) }
        var inCode = false
        let kept: [String] = lines.compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inCode.toggle(); return nil }
            if inCode || trimmed.range(of: "^([-*_] ?){3,}$", options: .regularExpression) != nil { return nil }
            var s = trimmed
            for (pattern, replacement) in [
                ("^#{1,6}\\s+", ""), ("^>\\s?", ""), ("^[-*+]\\s+(\\[[ xX]\\]\\s+)?", ""),
                ("!\\[[^\\]]*\\]\\([^)]*\\)", ""), ("\\[([^\\]]+)\\]\\([^)]*\\)", "$1"),
                ("(\\*\\*|__)(.+?)\\1", "$2"), ("(?<![\\w*])\\*([^*\\s][^*]*)\\*(?![\\w*])", "$1"),
                ("(?<!\\w)_([^_\\s][^_]*)_(?!\\w)", "$1"), ("`([^`]+)`", "$1"),
            ] { s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression) }
            return s
        }
        return kept.joined(separator: "\n")
    }

    // MARK: PDF

    private static func pdf(_ url: URL) throws -> String {
        guard let doc = PDFDocument(url: url) else { throw ImportError(errorDescription: "This PDF couldn't be opened.") }
        guard !doc.isLocked else { throw ImportError(errorDescription: "This PDF is locked with a password.") }
        let text = (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
        guard text.contains(where: \.isLetter) else {
            throw ImportError(errorDescription: "This PDF only contains pictures of text, so there's nothing to read.")
        }
        return joinWrappedLines(text)
    }

    /// PDFs break every line where the page did. A line that nearly fills the page and doesn't end a
    /// sentence continues on the next one.
    static func joinWrappedLines(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let full = lines.map(\.count).max() ?? 0
        var out = ""
        for (i, line) in lines.enumerated() {
            out += line
            guard i < lines.count - 1 else { break }
            let next = lines[i + 1]
            let ends = line.last.map { ".!?:…”\"".contains($0) } ?? true
            if line.isEmpty || next.isEmpty || (Double(line.count) < Double(full) * 0.6) || (ends && next.first?.isLowercase != true && Double(line.count) < Double(full) * 0.85) {
                out += "\n"
            } else if line.hasSuffix("-"), next.first?.isLowercase == true {
                out.removeLast()                        // "tele-" + "prompter"
            } else {
                out += " "
            }
        }
        return out
    }

    // MARK: PowerPoint

    /// Reads speaker notes in the order the slides are shown. Slide numbers are added as [notes to the reader].
    private static func speakerNotes(_ url: URL) throws -> String {
        let presentation = try part("ppt/presentation.xml", in: url)
        let slides = relationships(try part("ppt/_rels/presentation.xml.rels", in: url))
        let order = try presentation.nodes(forXPath: "//*[local-name()='sldId']").compactMap { node in
            (node as? XMLElement)?.attributes?.first { $0.name?.hasSuffix(":id") == true }?.stringValue
        }
        var sections: [String] = []
        for (i, id) in order.enumerated() {
            guard let slide = slides[id]?.target.components(separatedBy: "/").last,
                  let rels = try? part("ppt/slides/_rels/\(slide).rels", in: url),
                  let notes = relationships(rels).values.first(where: { $0.type.hasSuffix("/notesSlide") }),
                  let file = notes.target.components(separatedBy: "/").last,
                  let xml = try? part("ppt/notesSlides/\(file)", in: url) else { continue }
            let text = notesText(xml)
            if !text.isEmpty { sections.append("[Slide \(i + 1)]\n\(text)") }
        }
        guard !sections.isEmpty else {
            throw ImportError(errorDescription: "This presentation has no speaker notes. Add some under your slides in PowerPoint, then open it again.")
        }
        return sections.joined(separator: "\n\n")
    }

    /// The text of the notes box only; the page also has boxes for the slide picture and number.
    static func notesText(_ xml: XMLDocument) -> String {
        func all(_ name: String, in node: XMLNode) -> [XMLNode] {
            (node.children ?? []).flatMap { $0.localName == name ? [$0] : all(name, in: $0) }
        }
        func text(_ node: XMLNode) -> String {
            switch node.localName {
            case "t": node.stringValue ?? ""
            case "br": "\n"
            default: (node.children ?? []).map(text).joined()
            }
        }
        let boxes = all("sp", in: xml).filter { box in
            all("ph", in: box).contains { ($0 as? XMLElement)?.attribute(forName: "type")?.stringValue == "body" }
        }
        return boxes.flatMap { all("p", in: $0) }.map(text)
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func relationships(_ xml: XMLDocument) -> [String: (type: String, target: String)] {
        var out: [String: (type: String, target: String)] = [:]
        for case let e as XMLElement in (try? xml.nodes(forXPath: "//*[local-name()='Relationship']")) ?? [] {
            guard let id = e.attribute(forName: "Id")?.stringValue, let target = e.attribute(forName: "Target")?.stringValue else { continue }
            out[id] = (e.attribute(forName: "Type")?.stringValue ?? "", target)
        }
        return out
    }

    /// Reads one file out of the .pptx (a zip) straight into memory; nothing is written to disk.
    private static func part(_ path: String, in archive: URL) throws -> XMLDocument {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", archive.path, path]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, !data.isEmpty else {
            throw ImportError(errorDescription: "This presentation couldn't be read. It may be damaged or password-protected.")
        }
        return try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace])
    }
}
