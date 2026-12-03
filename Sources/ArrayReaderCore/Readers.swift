import Foundation

public enum ImportError: LocalizedError, Equatable {
    case unsupportedFile(String)
    case encrypted(String)
    case noArraysFound
    case unreadable(String)
    case unrecognisedReport

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile(let ext): return "Files of type .\(ext) aren't supported yet."
        case .encrypted(let hint): return "This file is encrypted by the design software. \(hint)"
        case .noArraysFound: return "No arrays were found in this file."
        case .unreadable(let why): return "The file couldn't be read: \(why)"
        case .unrecognisedReport:
            return "This PDF doesn't look like a report the app can read (Soundvision, MAPP 3D, Clair Bros Canvas or Martin Audio DISPLAY). Export the report from the design software and open that."
        }
    }
}

/// A reader for one vendor export. Text-based readers get the PDF's text laid out
/// in lines, with columns separated by two or more spaces.
public protocol DesignTextReader {
    /// 0 = not this format, 1 = certain.
    static func confidence(for text: String) -> Double
    static func read(_ text: String, name: String) throws -> SystemDesign
}

/// A reader for reports whose columns only make sense by position on the page
/// (several arrays side by side). Gets the PDF's text runs with their positions.
public protocol DesignLayoutReader {
    static func confidence(for runs: [PDFContentText.Run]) -> Double
    static func read(_ runs: [PDFContentText.Run], name: String) throws -> SystemDesign
}

public enum DesignReaders {
    public static let textReaders: [any DesignTextReader.Type] = [
        SoundvisionReportReader.self, MAPPReportReader.self, MartinRiggingReportReader.self,
    ]
    public static let layoutReaders: [any DesignLayoutReader.Type] = [ClairCanvasReportReader.self]

    /// How sure the best text reader is that it can read this text.
    public static func confidence(for text: String) -> Double {
        textReaders.map { $0.confidence(for: text) }.max() ?? 0
    }

    public static func read(text: String, name: String) throws -> SystemDesign {
        let best = textReaders
            .map { ($0, $0.confidence(for: text)) }
            .filter { $0.1 > 0.2 }
            .max { $0.1 < $1.1 }
        guard let reader = best?.0 else { throw ImportError.unrecognisedReport }
        return try reader.read(text, name: name)
    }

    /// Reads a PDF given both its laid-out text (one or more extractions) and its positioned
    /// runs, with whichever reader is surest. Ties go to the text readers.
    public static func read(texts: [String], runs: [PDFContentText.Run], name: String) throws -> SystemDesign {
        let layout = layoutReaders.map { ($0, $0.confidence(for: runs)) }.max { $0.1 < $1.1 }
        let textScore = texts.map(confidence(for:)).max() ?? 0
        if let best = layout, best.1 > 0.2, best.1 > textScore {
            return try best.0.read(runs, name: name)
        }
        return try read(texts: texts, name: name)
    }

    /// Reads whichever of several extractions of the same PDF a reader is surest of.
    /// Ties go to the earlier text.
    public static func read(texts: [String], name: String) throws -> SystemDesign {
        var best: (text: String, score: Double)?
        for t in texts {
            let score = confidence(for: t)
            if score > (best?.score ?? -1) { best = (t, score) }
        }
        return try read(text: best?.text ?? "", name: name)
    }
}

/// App-native JSON format.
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

enum TextMatch {
    static func groups(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            guard let r = Range(m.range(at: i), in: s) else { return "" }
            return String(s[r])
        }
    }

    static func split(_ s: String, _ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [s] }
        let ns = s as NSString
        var out: [String] = []
        var start = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        out.append(ns.substring(from: start))
        return out.filter { !$0.isEmpty }
    }

    static func number(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    /// "6 (57.00; 6.11; 19.07)" -> "6"
    static func label(beforeParen s: String) -> String {
        s.components(separatedBy: " (").first?.trimmingCharacters(in: .whitespaces) ?? s
    }

    /// First signed number anywhere in the text: "+/- 78.97°" -> 78.97, "-71.96°" -> -71.96.
    static func firstNumber(_ s: String) -> Double? {
        groups(s, #"(-?\d+(?:\.\d+)?)"#).flatMap { Double($0[1]) }
    }

    /// "-7 °" -> -7
    static func leadingNumber(_ s: String) -> Double? {
        number(s.components(separatedBy: " ").first ?? s)
    }
}
