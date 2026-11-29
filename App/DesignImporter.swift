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
        switch url.pathExtension.lowercased() {
        case "json":
            var design = try JSONDesignReader.read(Data(contentsOf: url))
            design.source = url.lastPathComponent
            return design
        case "pdf":
            guard let doc = PDFDocument(url: url), let text = doc.string else {
                throw ImportError.unreadable("no text in PDF")
            }
            var design = try ReportTextParser.parse(text, name: name)
            design.source = url.lastPathComponent
            return design
        case "txt":
            var design = try ReportTextParser.parse(String(contentsOf: url, encoding: .utf8), name: name)
            design.source = url.lastPathComponent
            return design
        default:
            // Native Soundvision project files: reader pending a sample file.
            throw ImportError.unsupportedFile(url.pathExtension)
        }
    }
}
