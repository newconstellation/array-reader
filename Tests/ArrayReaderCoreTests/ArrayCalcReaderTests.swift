#if canImport(SQLite3)
import XCTest
@testable import ArrayReaderCore

/// Fixture: an ArrayCalc Viewer file (ArrayCalc 12.2.1) with the project name,
/// author and device names removed.
final class ArrayCalcReaderTests: XCTestCase {
    var design: SystemDesign!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "arraycalc-viewer", withExtension: "dbev",
                                                  subdirectory: "Fixtures"))
        design = try ArrayCalcProjectReader.read(fileAt: url, name: "fallback")
    }

    func array(_ name: String) throws -> LineArray {
        try XCTUnwrap(design.arrays.first { $0.name == name })
    }

    func testOrderAndMirrors() {
        XCTAssertEqual(design.name, "Sample Show")
        XCTAssertEqual(design.distanceUnit, "m")
        XCTAssertEqual(design.weightUnit, "kg")
        XCTAssertEqual(design.arrays.map(\.name), ["MAINS", "MAINS (mirror)", "SIDES", "SIDES (mirror)",
                                                   "FLOWN SUBS", "FLOWN SUBS (mirror)", "FF", "GROUND SUBs"])
    }

    func testLineArray() throws {
        let mains = try array("MAINS")
        XCTAssertEqual(mains.group, "Line arrays")
        XCTAssertEqual(mains.deployment, .flown)
        XCTAssertEqual(mains.frame, "KSL Flying frame, angle -0.7°")
        XCTAssertEqual(mains.pickPoint, "front hole 1 · single-point hole 19")   // as the ArrayCalc app shows
        XCTAssertEqual(mains.rearPickPoint, "rear hole 26")
        XCTAssertEqual(mains.totalWeight, "969.9 kg")
        XCTAssertEqual(mains.frontMotorLoad, "288.7 kg")
        XCTAssertEqual(mains.rearMotorLoad, "681.2 kg")
        XCTAssertEqual(mains.siteAngle, -0.7)
        XCTAssertEqual(mains.elements.count, 16)
        XCTAssertEqual(mains.elements.prefix(5).map(\.splay), [0, 1, 1, 1, 2])
        XCTAssertEqual(mains.elements.prefix(3).map(\.site), [-0.7, -1.8, -2.9])
        XCTAssertEqual(mains.elements.last?.model, "KSL12")
        XCTAssertEqual(mains.elements.last?.site, -63.3)
        XCTAssertEqual(mains.compositionSummary, "12 × KSL8 + 4 × KSL12")
        XCTAssertTrue(mains.elements.allSatisfy { $0.link == nil })   // one mode for the whole array: not shown per box
        XCTAssertEqual(mains.configuration, "flown KSL array")
    }

    func testLinkMode() {
        // Checked against an array the user confirmed is in compression mode (all boxes 1).
        XCTAssertEqual(ArrayCalcProjectReader.linkMode(1), "compression")
        XCTAssertEqual(ArrayCalcProjectReader.linkMode(2), "tension")
        XCTAssertNil(ArrayCalcProjectReader.linkMode(0))
        XCTAssertNil(ArrayCalcProjectReader.linkMode(nil))
    }

    func testPointSourcesAndGround() throws {
        let ff = try array("FF")
        XCTAssertEqual(ff.group, "Point sources")
        XCTAssertEqual(ff.deployment, .stacked)
        XCTAssertEqual(ff.elements.count, 6)
        XCTAssertTrue(ff.elements.allSatisfy { $0.site == nil && $0.pin != nil })
        XCTAssertEqual(ff.elements.first?.pinLabel, "tilt 0°, pan 0°")
    }
}
#endif
