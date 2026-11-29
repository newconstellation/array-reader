import Foundation

public enum ImportError: LocalizedError, Equatable {
    case unsupportedFile(String)
    case noArraysFound
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile(let ext): return "Files of type .\(ext) aren't supported yet."
        case .noArraysFound: return "No arrays were found in this file."
        case .unreadable(let why): return "The file couldn't be read: \(why)"
        }
    }
}

/// App-native JSON format (also what the app saves). Lets us test the UI before
/// the Soundvision readers are finished.
public enum JSONDesignReader {
    public static func read(_ data: Data) throws -> SystemDesign {
        do { return try JSONDecoder().decode(SystemDesign.self, from: data) }
        catch { throw ImportError.unreadable(error.localizedDescription) }
    }

    public static func write(_ design: SystemDesign) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(design)
    }
}

/// Reads the plain text of a Soundvision installation/mechanical report
/// (the app extracts it from the PDF with PDFKit).
///
/// PROVISIONAL: the patterns below are a best guess until we have a real
/// report to test against. They look for:
///   - an array header line containing a source name (e.g. "Source: Main L" / "Array Main L")
///   - frame / pick point / site angle lines
///   - element rows: "<n>  <model>  <angle>°"
public enum ReportTextParser {
    public static func parse(_ text: String, name: String) throws -> SystemDesign {
        var arrays: [LineArray] = []
        var current: LineArray?

        func flush() {
            if let a = current, !a.elements.isEmpty { arrays.append(a) }
            current = nil
        }

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if let arrayName = match(line, #"^(?:Source|Array|Line source)\s*[:\-]?\s+(.+)$"#, options: .caseInsensitive)?.first {
                flush()
                current = LineArray(name: arrayName.trimmingCharacters(in: .whitespaces), elements: [])
                continue
            }
            guard current != nil else { continue }

            if let v = match(line, #"^(?:Rigging element|Frame|Bumper)\s*[:\-]?\s+(.+)$"#, options: .caseInsensitive)?.first {
                current?.frame = v
            } else if let v = match(line, #"^(?:Pick[- ]?up point|Pickpoint|Rigging point|Hole)\s*[:\-]?\s+(.+)$"#, options: .caseInsensitive)?.first {
                current?.pickPoint = v
            } else if let v = match(line, #"^Site angle\s*[:\-]?\s*(-?\d+(?:[.,]\d+)?)"#, options: .caseInsensitive)?.first {
                current?.siteAngle = number(v)
            } else if let v = match(line, #"^(?:Total weight|Weight)\s*[:\-]?\s*(\d+(?:[.,]\d+)?)\s*kg"#, options: .caseInsensitive)?.first {
                current?.totalWeight = number(v)
            } else if let v = match(line, #"^Stacked"#, options: .caseInsensitive), v.isEmpty {
                current?.deployment = .stacked
            } else if let g = match(line, #"^#?(\d{1,2})\s+([A-Z][A-Za-z0-9\-]*(?:\s?[A-Z0-9]+)?)\s+(-?\d+(?:[.,]\d+)?)\s*°?(?:\s+(.+))?$"#),
                      let idx = Int(g[0]), let angle = number(g[2]) {
                let pin = g.count > 3 && !g[3].isEmpty ? g[3] : nil
                current?.elements.append(Enclosure(index: idx, model: g[1], splay: angle, pin: pin))
            }
        }
        flush()

        guard !arrays.isEmpty else { throw ImportError.noArraysFound }
        return SystemDesign(name: name, arrays: arrays)
    }

    static func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    /// Returns capture groups (missing optional groups become "").
    static func match(_ s: String, _ pattern: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<max(m.numberOfRanges, 1)).map { i in
            guard let r = Range(m.range(at: i), in: s) else { return "" }
            return String(s[r])
        }
    }
}
