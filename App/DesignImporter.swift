import Foundation
import PDFKit
import UniformTypeIdentifiers
import ArrayReaderCore

/// Picks a reader by file type.
enum DesignImporter {
    /// Matches the document types declared in Info.plist, so AirDrop and "Open with" offer the app.
    static let readableTypes: [UTType] = [
        .arrayReaderProject,
        .pdf,
        UTType(importedAs: "com.dbaudio.arraycalc.dbpr"),
        UTType(importedAs: "com.dbaudio.arraycalc.dbev"),
        UTType(importedAs: "com.meyersound.mapp3d.project"),
        .json, .plainText, .data,
    ]

    static func load(from url: URL) throws -> SystemDesign {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let name = url.deletingPathExtension().lastPathComponent
        var design: SystemDesign
        switch url.pathExtension.lowercased() {
        case "json":
            design = try JSONDesignReader.read(Data(contentsOf: url))
        case "arrayreader":
            // Sent from another phone: keep the name of the file it was first read from.
            design = try JSONDesignReader.read(Data(contentsOf: url))
            if design.source != nil { return design }
        case "pdf":
            guard let doc = PDFDocument(url: url) else { throw ImportError.unreadable("not a PDF") }
            // Some reports (Soundvision's) carry a broken character map, so PDFKit's text
            // comes out empty or garbled. Read the page contents directly as well and use
            // whichever text a reader recognises.
            // Clair Bros reports put arrays side by side, so they're read from positioned runs.
            design = try DesignReaders.read(texts: [PDFLayoutText.text(of: doc), PDFContentText.text(of: doc)],
                                            runs: PDFLayoutText.runs(of: doc), name: name)
        case "txt":
            design = try DesignReaders.read(text: String(contentsOf: url, encoding: .utf8), name: name)
        case "mapp":
            design = try MAPPProjectReader.read(projectFile: Data(contentsOf: url, options: .mappedIfSafe), name: name)
        case "dbpr", "dbev":
            design = try ArrayCalcProjectReader.read(fileAt: url, name: name)
        case "can":
            throw ImportError.encrypted("In Clair Bros Canvas, print the speaker report to PDF and open that instead.")
        case "xmlp", "xmlc", "nwm":
            throw ImportError.encrypted("In Soundvision, export the report as a PDF and open that instead.")
        default:
            throw ImportError.unsupportedFile(url.pathExtension)
        }
        design.source = url.lastPathComponent
        return design
    }
}

/// Rebuilds a PDF page's text line by line from glyph positions, so table
/// columns come out on one line separated by two or more spaces
/// (PDFKit's own `string` can scramble table cells).
enum PDFLayoutText {
    private struct Glyph { var char: String; var rect: CGRect }

    static func text(of doc: PDFDocument) -> String {
        (0..<doc.pageCount).compactMap { doc.page(at: $0) }.map(text(of:)).joined(separator: "\n")
    }

    /// Text runs with their positions: each line split wherever the gap between glyphs is wider
    /// than half the text size. Pages are stacked downward (page n is offset by n × 10000 in y).
    static func runs(of doc: PDFDocument) -> [PDFContentText.Run] {
        (0..<doc.pageCount).flatMap { i -> [PDFContentText.Run] in
            guard let page = doc.page(at: i) else { return [] }
            return lines(of: page).flatMap { line -> [PDFContentText.Run] in
                var out: [PDFContentText.Run] = []
                var current: [Glyph] = []
                func flush() {
                    guard let first = current.first, let last = current.last else { return }
                    var text = ""
                    var prev: Glyph?
                    for g in current {
                        if let p = prev, g.rect.minX - p.rect.maxX > max(p.rect.height, g.rect.height) * 0.15 { text += " " }
                        text += g.char
                        prev = g
                    }
                    let midY = Double(current.map(\.rect.midY).reduce(0, +)) / Double(current.count)
                    out.append(PDFContentText.Run(x: Double(first.rect.minX), y: midY - Double(i) * 10000,
                                                  size: Double(current.map(\.rect.height).max() ?? 0), text: text,
                                                  width: Double(last.rect.maxX - first.rect.minX)))
                    current = []
                }
                for g in line {
                    if let p = current.last, g.rect.minX - p.rect.maxX > max(p.rect.height, g.rect.height) * 0.5 { flush() }
                    current.append(g)
                }
                flush()
                return out
            }
        }
    }

    static func text(of page: PDFPage) -> String {
        lines(of: page).map { sorted in
            var out = ""
            var prev: Glyph?
            for g in sorted {
                if let p = prev {
                    let size = max(p.rect.height, g.rect.height)
                    let gap = g.rect.minX - p.rect.maxX
                    if gap > size * 1.0 { out += "    " }       // column break
                    else if gap > size * 0.15 { out += " " }    // word break
                }
                out += g.char
                prev = g
            }
            return out
        }.joined(separator: "\n")
    }

    /// Glyphs grouped into lines, top to bottom, each line sorted left to right.
    private static func lines(of page: PDFPage) -> [[Glyph]] {
        guard let s = page.string else { return [] }
        let ns = s as NSString
        var glyphs: [Glyph] = []
        // In some PDFs (Chrome/Skia prints) characterBounds(at:) doesn't count the line breaks
        // PDFKit inserts into `string`, so its index drifts one more per line. Track that drift by
        // checking each glyph's box against the selection of the same character, which is
        // always placed right.
        var drift = 0
        for i in 0..<ns.length {
            let ch = ns.substring(with: NSRange(location: i, length: 1))
            if ch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            // U+FFFC stands in for an embedded image (iOS puts it in page.string, macOS doesn't):
            // not text, and its box can cover half the page.
            if ch == "\u{FFFC}" { continue }
            guard let r = bounds(ofCharacter: i, on: page, drift: &drift) else { continue }
            if r.isEmpty || r.height <= 0 { continue }
            glyphs.append(Glyph(char: ch, rect: r))
        }

        // Group into lines by vertical centre (PDF y grows upward, so sort descending). Each glyph
        // is compared with the one just above it, so a cell sitting a little off its row's centre
        // (HTML reports printed to PDF) doesn't split the row in two.
        glyphs.sort { $0.rect.midY > $1.rect.midY }
        var lines: [[Glyph]] = []
        for g in glyphs {
            if let last = lines.last?.last, abs(last.rect.midY - g.rect.midY) < max(last.rect.height, g.rect.height) * 0.5 {
                lines[lines.count - 1].append(g)
            } else {
                lines.append([g])
            }
        }

        return lines.map { line in line.sorted { $0.rect.minX < $1.rect.minX } }
    }

    /// The glyph box of `page.string`'s character at `index`, from characterBounds(at: index - drift),
    /// adjusting `drift` when that box doesn't sit where the character's selection does.
    /// The box is centred vertically on the character's line (its selection), because some PDFs give
    /// tight ink boxes: "rame" in "Frame" would otherwise sit lower than the "F" and split off.
    private static func bounds(ofCharacter index: Int, on page: PDFPage, drift: inout Int) -> CGRect? {
        let glyph = glyphBounds(ofCharacter: index, on: page, drift: &drift)
        guard let glyph, !glyph.isEmpty,
              let line = page.selection(for: NSRange(location: index, length: 1))?.bounds(for: page),
              !line.isEmpty, glyph.height < line.height else { return glyph }
        // Tight ink boxes also make lowercase letters far shorter than the text size, which the
        // spacing rules are based on, so give each glyph at least most of its line's height.
        let height = max(glyph.height, line.height * 0.85)
        return CGRect(x: glyph.minX, y: line.midY - height / 2, width: glyph.width, height: height)
    }

    private static func glyphBounds(ofCharacter index: Int, on page: PDFPage, drift: inout Int) -> CGRect? {
        let direct = page.characterBounds(at: index - drift)
        guard let selection = page.selection(for: NSRange(location: index, length: 1)) else { return direct }
        let target = selection.bounds(for: page)
        guard !target.isEmpty else { return direct }
        func matches(_ r: CGRect) -> Bool {
            !r.isEmpty && abs(r.midX - target.midX) <= max(2, target.width * 0.6)
                && r.midY >= target.minY - 1 && r.midY <= target.maxY + 1
        }
        if matches(direct) { return direct }
        let candidates = [drift + 1, drift + 2, drift - 1, 0]
            .filter { $0 != drift && index - $0 >= 0 && index - $0 < page.numberOfCharacters }
            .map { ($0, page.characterBounds(at: index - $0)) }
            .filter { matches($0.1) }
        if let best = candidates.min(by: { abs($0.1.midX - target.midX) < abs($1.1.midX - target.midX) }) {
            drift = best.0
            return best.1
        }
        // Zero-size boxes (some punctuation) are skipped by the caller.
        if direct.isEmpty { return direct }
        // No glyph box lines up (the order can be far off): use the selection's box, a little
        // shorter than the full line, like the glyph boxes above.
        let height = target.height * 0.85
        return CGRect(x: target.minX, y: target.midY - height / 2, width: target.width, height: height)
    }
}

extension PDFContentText {
    /// Every page's text, read from its content streams rather than through PDFKit.
    static func text(of doc: PDFDocument) -> String {
        (0..<doc.pageCount).compactMap { doc.page(at: $0)?.pageRef }.map(text(of:)).joined(separator: "\n")
    }

    static func text(of page: CGPDFPage) -> String {
        guard let dict = page.dictionary else { return "" }
        var content = Data()
        var stream: CGPDFStreamRef?
        var array: CGPDFArrayRef?
        if CGPDFDictionaryGetStream(dict, "Contents", &stream), let stream {
            content.append(data(of: stream))
        } else if CGPDFDictionaryGetArray(dict, "Contents", &array), let array {
            for i in 0..<CGPDFArrayGetCount(array) {
                var part: CGPDFStreamRef?
                if CGPDFArrayGetStream(array, i, &part), let part {
                    content.append(data(of: part))
                    content.append(0x0A)
                }
            }
        }
        return text(content: content, twoByteFonts: twoByteFonts(of: dict))
    }

    private static func data(of stream: CGPDFStreamRef) -> Data {
        var format = CGPDFDataFormat.raw
        guard let cf = CGPDFStreamCopyData(stream, &format) else { return Data() }
        return cf as Data
    }

    /// Names of the page's Type0 (2-byte) fonts. Resources can be inherited from the page tree.
    private static func twoByteFonts(of page: CGPDFDictionaryRef) -> Set<String> {
        var node: CGPDFDictionaryRef? = page
        while let current = node {
            var resources: CGPDFDictionaryRef?
            var fonts: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(current, "Resources", &resources), let resources,
               CGPDFDictionaryGetDictionary(resources, "Font", &fonts), let fonts {
                var names = Set<String>()
                CGPDFDictionaryApplyBlock(fonts, { key, value, _ in
                    var font: CGPDFDictionaryRef?
                    var subtype: UnsafePointer<CChar>?
                    if CGPDFObjectGetValue(value, .dictionary, &font), let font,
                       CGPDFDictionaryGetName(font, "Subtype", &subtype), let subtype,
                       String(cString: subtype) == "Type0" {
                        names.insert(String(cString: key))
                    }
                    return true
                }, nil)
                return names
            }
            var parent: CGPDFDictionaryRef?
            node = CGPDFDictionaryGetDictionary(current, "Parent", &parent) ? parent : nil
        }
        return []
    }
}
