import XCTest
@testable import ArrayReaderCore

/// Fixtures, with the show and venue names replaced:
/// - clair-canvas-report-runs.json: positioned text runs of a Clair Bros Canvas speaker report
///   (three arrays side by side), as the app's PDF layout code splits them.
/// - martin-display-report.txt: laid-out text of a Martin Audio DISPLAY rigging report.
final class ClairCanvasReportReaderTests: XCTestCase {
    var design: SystemDesign!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "clair-canvas-report-runs", withExtension: "json",
                                                  subdirectory: "Fixtures"))
        struct R: Decodable { var x, y, size, width: Double; var text: String }
        let runs = try JSONDecoder().decode([R].self, from: Data(contentsOf: url))
            .map { PDFContentText.Run(x: $0.x, y: $0.y, size: $0.size, text: $0.text, width: $0.width) }
        XCTAssertGreaterThan(ClairCanvasReportReader.confidence(for: runs), 0.9)
        design = try DesignReaders.read(texts: [""], runs: runs, name: "fixture")
    }

    func testProject() {
        XCTAssertEqual(design.name, "Sample Show")
        XCTAssertEqual(design.vendor, "Clair Bros Canvas report")
        XCTAssertEqual(design.distanceUnit, "ft")
        XCTAssertEqual(design.weightUnit, "lb")
        XCTAssertEqual(design.arrays.map(\.name), ["CO10 Main L+R(Pair)", "CO10 Side L+R(Pair)", "CP218 II+Fly Sub L+R(Pair)"])
    }

    func testMain() throws {
        let main = design.arrays[0]
        // The PS10 under the boxes is an amp cabinet hung like a box, with no angle printed.
        XCTAssertEqual(main.elements.count, 15)
        XCTAssertEqual(main.elements.last?.model, "PS10")
        XCTAssertTrue(main.elements[14].isAmpCabinet)
        XCTAssertNil(main.elements[14].amp)
        XCTAssertEqual(main.elements[14].site, main.elements[13].site)
        XCTAssertEqual(main.elements.first?.pin, "Frame")
        XCTAssertEqual(main.elements.map(\.splay), [nil, 2, 2, 4, 3, 3, 4, 3, 5, 8, 10, 10, 10, 10, nil])
        XCTAssertEqual(main.elements[10].model, "CO10 H120")
        XCTAssertEqual(main.configuration, "L+R pair")
        XCTAssertEqual(main.linkMode, "compression")
        XCTAssertEqual(main.frame, "Frame, slider Rear")
        XCTAssertEqual(main.siteAngle, 7.78)
        XCTAssertEqual(main.bottomAngle, -71.96)
        XCTAssertEqual(main.elements[1].site ?? 0, 5.78, accuracy: 1e-9)
        XCTAssertEqual(main.topTrim, "36.12")
        XCTAssertEqual(main.bottomElevation, "23.5")
        XCTAssertEqual(main.totalWeight, "1784.2 lbs")
        XCTAssertEqual(main.pickPoint, "1")
        XCTAssertEqual(main.rearPickPoint, "Δ9")
        XCTAssertEqual(main.frontMotorLoad, "850.32 lbs")
        XCTAssertEqual(main.rearMotorLoad, "933.88 lbs")
        XCTAssertEqual(main.motors, 2)
    }

    /// A circuit number sits level with the middle of the boxes it drives.
    func testCircuits() {
        let main = design.arrays[0]
        XCTAssertEqual(main.elements.map(\.amp), ["CKT 1", "CKT 1", "CKT 2", "CKT 2", "CKT 2", "CKT 2",
                                                  "CKT 3", "CKT 3", "CKT 3", "CKT 3",
                                                  "CKT 4", "CKT 4", "CKT 4", "CKT 4", nil])
        XCTAssertEqual(main.linkRuns, [0...1, 2...5, 6...9, 10...13])
        let side = design.arrays[1]
        XCTAssertEqual(side.azimuth, 78.97)
        XCTAssertEqual(side.configuration, "L+R pair, ±78.97° horizontal")
        XCTAssertEqual(side.linkRuns, [0...1, 2...3, 4...5, 6...7])
        XCTAssertEqual(side.elements[4].amp, "CKT 3")
        let subs = design.arrays[2]
        XCTAssertEqual(subs.elements.map(\.amp), ["CKT 1", "CKT 2", "CKT 3"])
        XCTAssertEqual(subs.linkMode, "hard pin")
        XCTAssertTrue(subs.elements.allSatisfy(\.isSub))
        XCTAssertNil(subs.rearMotorLoad)   // printed as 0lbs
    }

    /// The amp cabinet's angle is picked on the phone; its aim follows, and reset puts it back.
    func testAmpCabinetAngle() throws {
        var main = design.arrays[0]
        let aboveSite = try XCTUnwrap(main.elements[13].site)
        main.setSplay(3, for: [14])
        XCTAssertEqual(main.elements[14].splay, 3)
        XCTAssertEqual(main.elements[14].site ?? 0, aboveSite - 3, accuracy: 1e-9)
        XCTAssertEqual(main.elements[13].site, aboveSite)
        XCTAssertTrue(main.hasHandEdits)
        XCTAssertEqual(HangGeometry(array: main).boxes[14].angleText, "3°")
        XCTAssertTrue(HangGeometry(array: main).boxes[14].isSub)   // drawn as a plain cabinet
        main.clearHandSplays()
        XCTAssertNil(main.elements[14].splay)
        XCTAssertEqual(main.elements[14].site ?? 0, aboveSite, accuracy: 1e-9)
        XCTAssertFalse(main.hasHandEdits)
    }
}

/// The same report as PDFKit gives it from a Chrome-printed PDF: "Cab" and "Model()" come out as
/// separate runs, and a box number can sit a fraction of a point off its model's line.
final class ClairCanvasReportLayoutVariantTests: XCTestCase {
    func testSplitHeaderAndUnevenRows() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "clair-canvas-report-runs", withExtension: "json",
                                                  subdirectory: "Fixtures"))
        struct R: Decodable { var x, y, size, width: Double; var text: String }
        var runs: [PDFContentText.Run] = []
        for r in try JSONDecoder().decode([R].self, from: Data(contentsOf: url)) {
            if r.text == "Cab Model()" {
                runs.append(.init(x: r.x, y: r.y, size: r.size, text: "Cab", width: 13.4))
                runs.append(.init(x: r.x + 16.5, y: r.y, size: r.size, text: "Model()", width: 25.2))
            } else if r.x < 25, Int(r.text) != nil {
                // Box number a little lower than the model beside it.
                runs.append(.init(x: r.x, y: r.y - 0.1, size: r.size, text: r.text, width: r.width))
            } else {
                runs.append(.init(x: r.x, y: r.y, size: r.size, text: r.text, width: r.width))
            }
        }
        let design = try DesignReaders.read(texts: [""], runs: runs, name: "fixture")
        XCTAssertEqual(design.arrays.map(\.name), ["CO10 Main L+R(Pair)", "CO10 Side L+R(Pair)", "CP218 II+Fly Sub L+R(Pair)"])
        XCTAssertEqual(design.arrays.map(\.elements.count), [15, 9, 3])
        XCTAssertEqual(design.arrays[0].elements.map(\.splay), [nil, 2, 2, 4, 3, 3, 4, 3, 5, 8, 10, 10, 10, 10, nil])
        XCTAssertEqual(design.arrays[0].linkRuns, [0...1, 2...5, 6...9, 10...13])
    }
}

final class MartinRiggingReportReaderTests: XCTestCase {
    func testWPL() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "martin-display-report", withExtension: "txt",
                                                  subdirectory: "Fixtures"))
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertGreaterThan(MartinRiggingReportReader.confidence(for: text), 0.9)
        let design = try DesignReaders.read(text: text, name: "fixture")
        XCTAssertEqual(design.name, "Sample")
        XCTAssertEqual(design.vendor, "Martin Audio DISPLAY report")
        XCTAssertEqual(design.distanceUnit, "ft")
        XCTAssertEqual(design.weightUnit, "lb")
        let a = try XCTUnwrap(design.arrays.first)
        XCTAssertEqual(a.name, "Sample_Main")
        XCTAssertEqual(a.elements.count, 12)
        XCTAssertEqual(Set(a.elements.map(\.model)), ["WPL"])
        XCTAssertEqual(a.elements.map(\.splay), [nil, 0.5, 1, 2, 2, 2, 3, 5, 6, 7.5, 7.5, 7.5])
        XCTAssertEqual(a.siteAngle, -5.9)
        XCTAssertEqual(a.bottomAngle, -50.4)
        // Splays sum to -49.9°; the printed bottom angle wins, with the slack spread over the joints.
        XCTAssertEqual(a.elements.first?.site, -5.9)
        XCTAssertEqual(a.elements.last?.site ?? 0, -50.4, accuracy: 1e-9)
        XCTAssertEqual(a.elements[1].site ?? 0, -6.45, accuracy: 0.006)
        XCTAssertEqual(a.deployment, .flown)
        XCTAssertEqual(a.pickPoint, "2")
        XCTAssertEqual(a.pickHeight, "38.00")
        XCTAssertEqual(a.totalWeight, "1856 lbs")
        XCTAssertEqual(a.frontMotorLoad, "690 lbs")
        XCTAssertEqual(a.rearMotorLoad, "1166 lbs")
        XCTAssertEqual(a.frame, "Grid")
        let geometry = HangGeometry(array: a)
        XCTAssertNotNil(geometry.frame)
    }

    /// iOS PDFKit puts an embedded image's placeholder (U+FFFC) into the text, here right between
    /// the bottom box's splay and the next property cell (line shapes from a real report).
    func testImagePlaceholderBetweenCells() throws {
        let text = """
            Rigging Report for Array : Main - 03-Jun-2025 10:52:54
            \u{FFFC}
            Splay    Array Side View    Properties
            Type ang    Value Unit
            1    WPL Aim    Aiming
            2    WPL    0.5    Design Aim    -5.9    deg
            3    WPL    1    Bottom Ang    -50.4    deg
            4    WPL    2    Mounting
            5    WPL    2    Method    flown
            6    WPL    2    Lift    2
            Point
            7    WPL    3
            Height    38.00    ft
            8    WPL    5
            X Dist    58.00    ft
            9    WPL    6
            Loading
            10    WPL    7.5    Total Mass    1856    lbs
            11    WPL    7.5    Front Load    690    lbs
            12    WPL    7.5\u{FFFC}Read Load    1166    lbs
            BGVC1 Status    PASS
            D2P file : Sample
            """
        let a = try XCTUnwrap(DesignReaders.read(text: text, name: "fixture").arrays.first)
        XCTAssertEqual(a.elements.map(\.splay), [nil, 0.5, 1, 2, 2, 2, 3, 5, 6, 7.5, 7.5, 7.5])
        XCTAssertEqual(a.elements.last?.site ?? 0, -50.4, accuracy: 1e-9)
        XCTAssertEqual(a.rearMotorLoad, "1166 lbs")
        XCTAssertEqual(a.pickPoint, "2")
        XCTAssertEqual(a.frame, "Grid")
    }
}
