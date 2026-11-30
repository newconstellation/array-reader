import XCTest
@testable import ArrayReaderCore

/// Fixture: text of a real Soundvision 2026.4 report (pdftotext -layout), trimmed
/// to a few sources and with the show name removed.
final class SoundvisionReportReaderTests: XCTestCase {
    var design: SystemDesign!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "soundvision-report-2026.4", withExtension: "txt",
                                                  subdirectory: "Fixtures"))
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertGreaterThan(SoundvisionReportReader.confidence(for: text), 0.9)
        design = try DesignReaders.read(text: text, name: "fixture")
    }

    func array(_ name: String) throws -> LineArray {
        try XCTUnwrap(design.arrays.first { $0.name == name })
    }

    func testHeader() {
        XCTAssertEqual(design.name, "Sample Show")
        XCTAssertEqual(design.distanceUnit, "ft.in")
        XCTAssertEqual(design.weightUnit, "lb")
        XCTAssertEqual(design.arrays.count, 10)
    }

    func testFlownArray() throws {
        let kara = try array("KARA L")
        XCTAssertEqual(kara.group, "Mains")
        XCTAssertEqual(kara.deployment, .flown)
        XCTAssertEqual(kara.frame, "M-BUMP+MBAR hole B")
        XCTAssertEqual(kara.pickPoint, "6")
        XCTAssertEqual(kara.motors, 1)
        XCTAssertEqual(kara.siteAngle, -7)
        XCTAssertEqual(kara.bottomElevation, "13.05")
        XCTAssertEqual(kara.totalWeight, "462.64 lb")
        XCTAssertEqual(kara.elements.map(\.splay), [5, 1, 1, 2, 3, 7.5, 10])
        XCTAssertEqual(kara.elements.map(\.site), [-7, -8, -9, -11, -14, -21.5, -31.5])
        XCTAssertEqual(kara.absoluteAngles, [-7, -8, -9, -11, -14, -21.5, -31.5])
        XCTAssertEqual(kara.elements.first?.panflex, "55/55")
        XCTAssertEqual(kara.elements.first?.topZ, "19.00")
        XCTAssertEqual(kara.compositionSummary, "7 × KARA II")
        XCTAssertEqual(kara.totalSplay, 24.5)
    }

    func testBlankTopAngleAndPageBreak() throws {
        let kiva = try array("KIVA C")
        XCTAssertEqual(kiva.elements.count, 6)             // table continues on next page
        XCTAssertNil(kiva.elements[0].splay)
        XCTAssertEqual(kiva.elements[0].site, -15.1)
        XCTAssertEqual(kiva.elements.map(\.splay), [nil, 3, 5, 7.5, 15, 15])
        XCTAssertEqual(kiva.elements[0].pinLabel, "–")
        XCTAssertNil(kiva.elements[0].panflex)
    }

    func testNestedGroups() throws {
        XCTAssertEqual(try array("X8 Flown L").group, "Outfill / Flown Down C")
        XCTAssertEqual(try array("KIVA Out L").group, "Outfill")
        XCTAssertEqual(try array("KIVA IL").group, "Delays")
        XCTAssertFalse(try array("X8 Flown L").hasAngles)
    }

    func testStackedSubsAndWarnings() throws {
        let subs = try array("KS28 L")
        XCTAssertEqual(subs.deployment, .stacked)
        XCTAssertEqual(subs.elements.map(\.label), ["C1 #1", "C2 #1", "C3 #1"])
        XCTAssertEqual(subs.warnings.first?.hasPrefix("CAUTION – Tipping hazard"), true)
        XCTAssertNil(subs.frame)
    }

    func testGroundStackFixations() throws {
        let ff = try array("KARA II 4")
        XCTAssertEqual(ff.frame, "KARA-MinibuEx")
        XCTAssertEqual(ff.fixations, ["Fr", "Fl", "Rr", "Rl"])
        XCTAssertEqual(ff.motors, 0)
        XCTAssertEqual(ff.warnings.count, 2)
    }

    func testUnits() {
        XCTAssertEqual(Units.length("19.07", unit: "ft.in"), "19′ 7″")
        XCTAssertEqual(Units.length("5.25", unit: "m"), "5.25 m")
    }

    func testJSONRoundTrip() throws {
        XCTAssertEqual(try JSONDesignReader.read(JSONDesignReader.write(design)), design)
    }

    func testUnknownTextThrows() {
        XCTAssertThrowsError(try DesignReaders.read(text: "nothing here", name: "x"))
    }
}
