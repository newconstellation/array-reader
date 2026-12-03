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
            return "This PDF doesn't look like a Soundvision or MAPP 3D report. Export the report from the design software and open that."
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

public enum DesignReaders {
    public static let textReaders: [any DesignTextReader.Type] = [SoundvisionReportReader.self, MAPPReportReader.self]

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

    /// "-7 °" -> -7
    static func leadingNumber(_ s: String) -> Double? {
        number(s.components(separatedBy: " ").first ?? s)
    }
}
