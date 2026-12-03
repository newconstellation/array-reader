import XCTest
@testable import ArrayReaderCore

/// Soundvision reports draw text with a Type0 font whose codes are UTF-16 but whose
/// ToUnicode map is broken, so PDFContentText reads the content stream itself.
final class PDFContentTextTests: XCTestCase {
    func hex(_ s: String) -> String {
        "<" + s.utf16.map { String(format: "%04X", $0) }.joined() + ">"
    }

    /// The operators Soundvision's PDF writer uses: one BT…ET block per cell,
    /// positioned with Td and shown with the ' operator.
    func testSoundvisionStyleBlocks() {
        let content = """
        q
        80 0 0 80 70.86 691.02 cm
        /X1 Do
        Q
        BT
        /F1 12 Tf
        16.88 TL
        72.86 634.43 Td
        \(hex("#")) '
        ET
        BT
        /F1 12 Tf
        120.5 634.43 Td
        \(hex("Type")) '
        ET
        BT
        /F1 12 Tf
        200 634.43 Td
        \(hex("Angles (°)")) '
        ET
        BT
        /F1 12 Tf
        70.86 600 Td
        \(hex("Site: -7.4 °")) '
        ET
        """
        let text = PDFContentText.text(content: Data(content.utf8), twoByteFonts: ["F1"])
        XCTAssertEqual(text, "#    Type    Angles (°)\nSite: -7.4 °")
    }

    func testLiteralStringsTJAndMatrices() {
        let content = #"""
        BT /F2 10 Tf 1 0 0 1 50 700 Tm (Bumper: \(A\) ok) Tj
        14 TL T* [(Front)-300(motor)12(load)] TJ ET
        q 2 0 0 2 0 0 cm BT /F2 10 Tf 100 100 Td (scaled) Tj ET Q
        """#
        let runs = PDFContentText.runs(content: Data(content.utf8), twoByteFonts: [])
        XCTAssertEqual(runs.map(\.text), ["Bumper: (A) ok", "Front motorload", "scaled"])
        XCTAssertEqual(runs[1].y, 686, accuracy: 0.001)
        XCTAssertEqual(runs[2].x, 200, accuracy: 0.001)
        XCTAssertEqual(runs[2].size, 20, accuracy: 0.001)
    }

    /// Rebuilds the 2026.4 fixture as a Soundvision-style content stream (each
    /// column a separate run) and checks the reader gets the same design back.
    func testRoundTripThroughContentStream() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "soundvision-report-2026.4", withExtension: "txt",
                                                  subdirectory: "Fixtures"))
        let text = try String(contentsOf: url, encoding: .utf8)
        var content = "BT\n/F1 12 Tf\n16.88 TL\nET\n"
        var y = 800.0
        for line in text.components(separatedBy: .newlines) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            y -= 14
            let ns = line as NSString
            let re = try NSRegularExpression(pattern: #"\S+(?: \S+)*"#)
            for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                content += "BT\n/F1 12 Tf\n\(Double(m.range.location) * 6) \(y) Td\n\(hex(ns.substring(with: m.range))) Tj\nET\n"
            }
        }
        let rebuilt = PDFContentText.text(content: Data(content.utf8), twoByteFonts: ["F1"])
        XCTAssertGreaterThan(SoundvisionReportReader.confidence(for: rebuilt), 0.9)
        XCTAssertEqual(try DesignReaders.read(texts: ["", rebuilt], name: "fixture"),
                       try DesignReaders.read(text: text, name: "fixture"))
    }

    func testUnrecognisedPDFText() {
        XCTAssertThrowsError(try DesignReaders.read(texts: ["", "hello"], name: "x")) {
            XCTAssertEqual($0 as? ImportError, .unrecognisedReport)
        }
    }
}
