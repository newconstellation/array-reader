import Foundation

/// Rebuilds page text straight from a PDF content stream, for reports whose fonts
/// carry a broken ToUnicode map (Soundvision's Haru-made reports map every code to
/// CID 0, so the system PDF reader returns no usable text). Those reports use a
/// Type0 font with Identity-H codes equal to UTF-16, so the codes are the text.
///
/// Each show operation becomes a run at its text position; runs on the same
/// baseline are joined left to right with four spaces, which is how the text
/// readers expect table columns.
public enum PDFContentText {
    public struct Run: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var size: Double
        public var text: String
        /// Width on the page; 0 when unknown.
        public var width: Double
        public init(x: Double, y: Double, size: Double, text: String, width: Double = 0) {
            self.x = x; self.y = y; self.size = size; self.text = text; self.width = width
        }
        /// Left edge of the word starting at `offset` characters in, estimated from the width.
        public func x(ofCharacter offset: Int) -> Double {
            let count = max(text.count, 1)
            let w = width > 0 ? width : size * 0.5 * Double(count)
            return x + w * Double(offset) / Double(count)
        }
    }

    /// Lays out one page's content stream. `twoByteFonts` names the page's font
    /// resources (without the slash) whose strings are 2-byte codes.
    public static func text(content: Data, twoByteFonts: Set<String>) -> String {
        layout(runs(content: content, twoByteFonts: twoByteFonts))
    }

    public static func layout(_ runs: [Run]) -> String {
        let sorted = runs.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.y != $1.y ? $0.y > $1.y : $0.x < $1.x }
        var lines: [[Run]] = []
        for r in sorted {
            if let first = lines.last?.first, abs(first.y - r.y) < max(first.size, r.size, 1) * 0.5 {
                lines[lines.count - 1].append(r)
            } else {
                lines.append([r])
            }
        }
        return lines.map { line in
            line.sorted { $0.x < $1.x }.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: "    ")
        }.joined(separator: "\n")
    }

    // MARK: - Content stream interpreter

    private enum Token {
        case number(Double), string(Data), name(String), op(String), arrayStart, arrayEnd
        /// A TJ array, already decoded.
        case text(String)
    }

    private typealias Matrix = (a: Double, b: Double, c: Double, d: Double, e: Double, f: Double)
    private static let identity: Matrix = (1, 0, 0, 1, 0, 0)
    private static func multiply(_ m: Matrix, _ n: Matrix) -> Matrix {
        (m.a * n.a + m.b * n.c, m.a * n.b + m.b * n.d,
         m.c * n.a + m.d * n.c, m.c * n.b + m.d * n.d,
         m.e * n.a + m.f * n.c + n.e, m.e * n.b + m.f * n.d + n.f)
    }

    public static func runs(content: Data, twoByteFonts: Set<String>) -> [Run] {
        var runs: [Run] = []
        var operands: [Token] = []
        var array: [Token]?
        var ctm = identity, ctmStack: [Matrix] = []
        var tm = identity, tlm = identity
        var leading = 0.0, size = 12.0, font = ""

        func decode(_ bytes: Data) -> String {
            if twoByteFonts.contains(font) {
                var scalars = String.UnicodeScalarView()
                var i = bytes.startIndex
                var units: [UInt16] = []
                while i + 1 < bytes.endIndex {
                    units.append(UInt16(bytes[i]) << 8 | UInt16(bytes[i + 1]))
                    i += 2
                }
                for s in String(decoding: units, as: UTF16.self).unicodeScalars where s.value >= 0x20 { scalars.append(s) }
                return String(scalars)
            }
            return String(bytes.compactMap { $0 >= 0x20 ? Character(Unicode.Scalar($0)) : nil })
        }
        func show(_ text: String) {
            let m = multiply(tm, ctm)
            let scale = (m.c * m.c + m.d * m.d).squareRoot()
            runs.append(Run(x: m.e, y: m.f, size: size * (scale > 0 ? scale : 1), text: text))
        }
        func nextLine() {
            tlm = multiply((1, 0, 0, 1, 0, -leading), tlm); tm = tlm
        }
        func nums() -> [Double] { operands.compactMap { if case .number(let v) = $0 { return v } else { return nil } } }

        var scanner = Scanner(data: content)
        while let token = scanner.next() {
            switch token {
            case .arrayStart: array = []
            case .arrayEnd:
                if let a = array {
                    // TJ: join the strings; a big negative adjustment is a space.
                    var text = ""
                    for t in a {
                        if case .string(let s) = t { text += decode(s) }
                        else if case .number(let n) = t, n < -200 { text += " " }
                    }
                    operands.append(.text(text))
                }
                array = nil
            case .op(let op) where array == nil:
                let n = nums()
                switch op {
                case "BT": tm = identity; tlm = identity
                case "q": ctmStack.append(ctm)
                case "Q": ctm = ctmStack.popLast() ?? identity
                case "cm" where n.count == 6: ctm = multiply((n[0], n[1], n[2], n[3], n[4], n[5]), ctm)
                case "Tf":
                    if let s = n.last { size = s }
                    for case .name(let f) in operands { font = f }
                case "TL": if let l = n.last { leading = l }
                case "Td", "TD":
                    if n.count >= 2 {
                        if op == "TD" { leading = -n[1] }
                        tlm = multiply((1, 0, 0, 1, n[0], n[1]), tlm); tm = tlm
                    }
                case "Tm" where n.count == 6: tlm = (n[0], n[1], n[2], n[3], n[4], n[5]); tm = tlm
                case "T*": nextLine()
                case "Tj", "'", "\"", "TJ":
                    if op != "Tj" && op != "TJ" { nextLine() }
                    if let text = shownText(operands, decode) { show(text) }
                case "BI": scanner.skipInlineImage()
                default: break
                }
                operands = []
            default:
                if array != nil { array?.append(token) } else { operands.append(token) }
            }
        }
        return runs
    }

    private static func shownText(_ operands: [Token], _ decode: (Data) -> String) -> String? {
        for token in operands.reversed() {
            if case .text(let t) = token { return t }
            if case .string(let s) = token { return decode(s) }
        }
        return nil
    }

    private struct Scanner {
        let bytes: [UInt8]
        var i = 0
        init(data: Data) { bytes = [UInt8](data) }

        static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00 }
        static func isDelimiter(_ c: UInt8) -> Bool { "()<>[]{}/%".utf8.contains(c) }

        mutating func next() -> Token? {
            while i < bytes.count {
                let c = bytes[i]
                if Self.isSpace(c) { i += 1; continue }
                if c == UInt8(ascii: "%") { while i < bytes.count, bytes[i] != 0x0A, bytes[i] != 0x0D { i += 1 }; continue }
                switch c {
                case UInt8(ascii: "["): i += 1; return .arrayStart
                case UInt8(ascii: "]"): i += 1; return .arrayEnd
                case UInt8(ascii: "("): return .string(literal())
                case UInt8(ascii: "<"):
                    if i + 1 < bytes.count, bytes[i + 1] == UInt8(ascii: "<") { i += 2; continue }   // dictionaries: skip delimiters
                    return .string(hex())
                case UInt8(ascii: ">"): i += 1; continue
                case UInt8(ascii: "{"), UInt8(ascii: "}"): i += 1; continue
                case UInt8(ascii: "/"):
                    i += 1
                    return .name(word())
                default:
                    let w = word()
                    if w.isEmpty { i += 1; continue }
                    if let v = Double(w) { return .number(v) }
                    return .op(w)
                }
            }
            return nil
        }

        private mutating func word() -> String {
            let start = i
            while i < bytes.count, !Self.isSpace(bytes[i]), !Self.isDelimiter(bytes[i]) { i += 1 }
            return String(decoding: bytes[start..<i], as: UTF8.self)
        }

        private mutating func hex() -> Data {
            i += 1
            var digits: [UInt8] = []
            while i < bytes.count, bytes[i] != UInt8(ascii: ">") {
                if let v = Self.hexValue(bytes[i]) { digits.append(v) }
                i += 1
            }
            i += 1
            if digits.count % 2 == 1 { digits.append(0) }
            return Data(stride(from: 0, to: digits.count, by: 2).map { digits[$0] << 4 | digits[$0 + 1] })
        }

        private static func hexValue(_ c: UInt8) -> UInt8? {
            switch c {
            case 0x30...0x39: return c - 0x30
            case 0x41...0x46: return c - 0x41 + 10
            case 0x61...0x66: return c - 0x61 + 10
            default: return nil
            }
        }

        private mutating func literal() -> Data {
            i += 1
            var out: [UInt8] = []
            var depth = 1
            while i < bytes.count {
                let c = bytes[i]; i += 1
                if c == UInt8(ascii: "\\"), i < bytes.count {
                    let e = bytes[i]; i += 1
                    switch e {
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case 0x0D: if i < bytes.count, bytes[i] == 0x0A { i += 1 }   // line continuation
                    case 0x0A: break
                    case 0x30...0x37:
                        var v = Int(e - 0x30), k = 1
                        while k < 3, i < bytes.count, (0x30...0x37).contains(bytes[i]) { v = v * 8 + Int(bytes[i] - 0x30); i += 1; k += 1 }
                        out.append(UInt8(truncatingIfNeeded: v))
                    default: out.append(e)
                    }
                    continue
                }
                if c == UInt8(ascii: "(") { depth += 1 }
                if c == UInt8(ascii: ")") { depth -= 1; if depth == 0 { break } }
                out.append(c)
            }
            return Data(out)
        }

        /// Skips inline image data up to its "EI".
        mutating func skipInlineImage() {
            while i + 2 < bytes.count {
                if bytes[i] == UInt8(ascii: "I"), bytes[i - 1] == UInt8(ascii: "D"), Self.isSpace(bytes[i + 1]) { i += 2; break }
                i += 1
            }
            while i + 2 < bytes.count {
                if Self.isSpace(bytes[i]), bytes[i + 1] == UInt8(ascii: "E"), bytes[i + 2] == UInt8(ascii: "I") { i += 3; return }
                i += 1
            }
            i = bytes.count
        }
    }
}
