import Foundation
import PDFKit
import UniformTypeIdentifiers
import ArrayReaderCore

/// Picks a reader by file type.
enum DesignImporter {
    static let readableTypes: [UTType] = [.pdf, .json, .plainText, .data]

    static func load(from url: URL) throws -> SystemDesign {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let name = url.deletingPathExtension().lastPathComponent
        var design: SystemDesign
        switch url.pathExtension.lowercased() {
        case "json":
            design = try JSONDesignReader.read(Data(contentsOf: url))
        case "pdf":
            guard let doc = PDFDocument(url: url) else { throw ImportError.unreadable("not a PDF") }
            design = try DesignReaders.read(text: PDFLayoutText.text(of: doc), name: name)
        case "txt":
            design = try DesignReaders.read(text: String(contentsOf: url, encoding: .utf8), name: name)
        case "mapp":
            design = try MAPPProjectReader.read(projectFile: Data(contentsOf: url, options: .mappedIfSafe), name: name)
        case "dbpr", "dbev":
            design = try ArrayCalcProjectReader.read(fileAt: url, name: name)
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

    static func text(of page: PDFPage) -> String {
        guard let s = page.string else { return "" }
        let ns = s as NSString
        var glyphs: [Glyph] = []
        for i in 0..<ns.length {
            let ch = ns.substring(with: NSRange(location: i, length: 1))
            if ch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let r = page.characterBounds(at: i)
            if r.isEmpty || r.height <= 0 { continue }
            glyphs.append(Glyph(char: ch, rect: r))
        }

        // Group into lines by vertical centre (PDF y grows upward, so sort descending).
        glyphs.sort { $0.rect.midY > $1.rect.midY }
        var lines: [[Glyph]] = []
        for g in glyphs {
            if let last = lines.last?.first, abs(last.rect.midY - g.rect.midY) < max(last.rect.height, g.rect.height) * 0.5 {
                lines[lines.count - 1].append(g)
            } else {
                lines.append([g])
            }
        }

        return lines.map { line in
            let sorted = line.sorted { $0.rect.minX < $1.rect.minX }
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
}
