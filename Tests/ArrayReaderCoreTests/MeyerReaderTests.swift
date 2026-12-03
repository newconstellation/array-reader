import XCTest
@testable import ArrayReaderCore

/// Fixtures come from a real MAPP 3D project and its Loudspeaker System Report,
/// trimmed to a few systems with the project path removed.
final class MeyerReaderTests: XCTestCase {
    func fixture(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    // MARK: Report PDF text

    func report() throws -> SystemDesign {
        let text = String(decoding: try fixture("mapp3d-report", "txt"), as: UTF8.self)
        XCTAssertGreaterThan(MAPPReportReader.confidence(for: text), SoundvisionReportReader.confidence(for: text))
        return try DesignReaders.read(text: text, name: "fixture")
    }

    func testReportArray() throws {
        let d = try report()
        XCTAssertEqual(d.arrays.map(\.name), ["DELAY L LYON", "FF CNTR L1 X40", "FF OUTER L1 X80",
                                              "LF EF T0 L 2", "LF GRD L", "MAIN L PAN"])
        XCTAssertEqual(d.distanceUnit, "ft")
        XCTAssertEqual(d.weightUnit, "lb")
        let main = try XCTUnwrap(d.arrays.first { $0.name == "MAIN L PAN" })
        XCTAssertEqual(main.frame, "MG-PANTHER-Forward")
        XCTAssertEqual(main.siteAngle, -5)
        XCTAssertEqual(main.rearMotorLoad, "732.22 lb")
        XCTAssertEqual(main.frontMotorLoad, "677.78 lb")
        XCTAssertEqual(main.totalWeight, "1410.00 lb")
        XCTAssertEqual(main.bottomElevation, "14.20")
        XCTAssertEqual(main.deployment, .flown)
        XCTAssertEqual(main.elements.map(\.splay), [0, 1, 1, 1, 1.5, 2, 3, 4])
        XCTAssertEqual(main.elements.map(\.site), [-5, -6, -7, -8, -9.5, -11.5, -14.5, -18.5])
        XCTAssertEqual(main.elements.last?.model, "PANTHER-W")
        XCTAssertEqual(main.elements.first?.amp, "GALAXY 816 1 · PAN 1-2")
        XCTAssertEqual(main.linkRuns, [0...1, 2...3, 4...5, 6...7])
    }

    func testReportSingleLoudspeakers() throws {
        let d = try report()
        let cntr = try XCTUnwrap(d.arrays.first { $0.name == "FF CNTR L1 X40" })
        XCTAssertEqual(cntr.elements.map(\.model), ["ULTRA-X40 (110 x 50)"])
        XCTAssertEqual(cntr.siteAngle, -4)
        XCTAssertEqual(cntr.totalWeight, "52.00 lb")
        let outer = try XCTUnwrap(d.arrays.first { $0.name == "FF OUTER L1 X80" })
        XCTAssertEqual(outer.elements.map(\.model), ["ULTRA-X80 (95 x 40)"])   // patch row without an ID
        XCTAssertEqual(outer.azimuth, 8)
        XCTAssertEqual(outer.elements.first?.amp, "6o6 · SF X80")
    }

    func testReportGroundStackHeuristic() throws {
        let d = try report()
        XCTAssertEqual(d.arrays.first { $0.name == "LF EF T0 L 2" }?.deployment, .stacked)   // 0.17 ft to base
        XCTAssertEqual(d.arrays.first { $0.name == "LF GRD L" }?.deployment, .flown)          // 18.16 ft
        XCTAssertEqual(d.arrays.first { $0.name == "LF GRD L" }?.elements.map(\.model),
                       ["1100-LFC front facing", "1100-LFC rear facing", "1100-LFC front facing"])
    }

    // MARK: Project file XML

    func project() throws -> SystemDesign {
        try MAPPProjectReader.read(loudspeakerXML: fixture("mapp3d-loudspeaker", "xml"),
                                   projectXML: fixture("mapp3d-project", "xml"), name: "fixture")
    }

    func testProjectFlown() throws {
        let d = try project()
        XCTAssertEqual(d.distanceUnit, "ft")
        XCTAssertEqual(d.weightUnit, "lb")
        let lyon = try XCTUnwrap(d.arrays.first { $0.name == "DELAY L LYON" })
        XCTAssertEqual(lyon.group, "A DEL LYON")
        XCTAssertEqual(lyon.frame, "MTG-LYON-Forward")
        XCTAssertEqual(lyon.siteAngle, -4)
        XCTAssertEqual(lyon.azimuth, 5)
        XCTAssertEqual(lyon.elements.map(\.splay), [0, 1, 1, 1.5, 1.5, 2, 3, 4])
        XCTAssertEqual(lyon.elements.map(\.site), [-4, -5, -6, -7.5, -9, -11, -14, -18])   // matches the report
        XCTAssertEqual(lyon.compositionSummary, "6 × LYON-M + 2 × LYON-W")
        XCTAssertEqual(lyon.elements.first?.amp, "GALAXY 816 1 · Delays 1-2 LYON")   // grid row has no output
        XCTAssertEqual(lyon.linkRuns, [0...1, 2...3, 4...5, 6...7])
        XCTAssertTrue(lyon.jumperedToNext(0))
        XCTAssertFalse(lyon.jumperedToNext(1))
    }

    func testProjectOtherKinds() throws {
        let d = try project()
        let jm = try XCTUnwrap(d.arrays.first { $0.name == "FF L JM1P" })
        XCTAssertEqual(jm.configuration, "point-source array")
        XCTAssertTrue(jm.elements.allSatisfy { $0.site == nil })
        let sf = try XCTUnwrap(d.arrays.first { $0.name == "SF R X80" })
        XCTAssertEqual(sf.configuration, "single loudspeaker, inverted")
        XCTAssertEqual(sf.elements.map(\.model), ["ULTRA-X80 (95 x 40)"])
        XCTAssertEqual(sf.elements.first?.amp, "6o6 · SF X80")
        XCTAssertTrue(sf.linkRuns.isEmpty)
        // Sorted by layer, then name.
        XCTAssertEqual(d.arrays.map(\.group), d.arrays.map(\.group).sorted { ($0 ?? "") < ($1 ?? "") })
    }

    #if canImport(Compression)
    func testZipWithZip64Entry() throws {
        let data = try fixture("mapp3d-sample", "mapp")
        XCTAssertEqual(try ZipReader.entries(in: data).map(\.name), ["geometry.xml", "loudspeaker.xml", "project.xml"])
        let d = try MAPPProjectReader.read(projectFile: data, name: "fixture")
        XCTAssertEqual(d.arrays.count, 5)
        XCTAssertEqual(d.distanceUnit, "ft")
    }
    #endif
}
