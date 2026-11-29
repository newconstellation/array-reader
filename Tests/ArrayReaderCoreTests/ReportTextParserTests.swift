import XCTest
@testable import ArrayReaderCore

final class ReportTextParserTests: XCTestCase {
    // Synthetic text in the shape we expect; replace with a real report excerpt once we have one.
    let sample = """
    Source: Main L
    Frame: Frame A
    Pick-up point: Hole 7
    Site angle: -1.5
    Total weight: 812 kg
    1  BoxA  0°
    2  BoxA  0.25°
    3  BoxA  2,5°
    Source: Sub L
    1  SubX  0
    """

    func testParsesArraysAndBoxes() throws {
        let d = try ReportTextParser.parse(sample, name: "Test")
        XCTAssertEqual(d.arrays.map(\.name), ["Main L", "Sub L"])
        let main = d.arrays[0]
        XCTAssertEqual(main.frame, "Frame A")
        XCTAssertEqual(main.pickPoint, "Hole 7")
        XCTAssertEqual(main.siteAngle, -1.5)
        XCTAssertEqual(main.totalWeight, 812)
        XCTAssertEqual(main.elements.map(\.splay), [0, 0.25, 2.5])
        XCTAssertEqual(main.absoluteAngles, [-1.5, -1.75, -4.25])
        XCTAssertEqual(main.compositionSummary, "3 × BoxA")
    }

    func testNoArraysThrows() {
        XCTAssertThrowsError(try ReportTextParser.parse("nothing here", name: "x"))
    }

    func testJSONRoundTrip() throws {
        let d = try ReportTextParser.parse(sample, name: "Test")
        XCTAssertEqual(try JSONDesignReader.read(JSONDesignReader.write(d)), d)
    }
}
