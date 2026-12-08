import XCTest
@testable import ArrayReaderCore

/// Links and amp channels set by hand on the phone (Soundvision reports carry neither).
final class LinkEditingTests: XCTestCase {
    func boxes(_ n: Int, amps: [String?] = []) -> LineArray {
        LineArray(name: "KARA L", elements: (0..<n).map {
            Enclosure(label: "#\($0 + 1)", model: "KARA II", splay: 1, amp: $0 < amps.count ? amps[$0] : nil)
        })
    }

    func testLinkNeighbours() {
        var a = boxes(6)
        XCTAssertFalse(a.hasAmpData)
        XCTAssertTrue(a.link([0, 1, 2]))
        XCTAssertTrue(a.link([4, 5]))
        XCTAssertEqual(a.linkRuns, [0...2, 4...5])
        XCTAssertTrue(a.hasAmpData)
        XCTAssertTrue(a.hasHandEdits)
    }

    func testOnlyNeighboursLink() {
        var a = boxes(4)
        XCTAssertFalse(LineArray.canLink([0]))
        XCTAssertFalse(a.link([0, 2]))
        XCTAssertEqual(a.linkRuns, [])
    }

    func testUnlinkOverridesSharedAmp() {
        var a = boxes(4, amps: ["A", "A", "A", "B"])
        XCTAssertEqual(a.linkRuns, [0...2])
        a.unlink([2])
        XCTAssertEqual(a.linkRuns, [0...1])
        a.unlink([0, 1])
        XCTAssertEqual(a.linkRuns, [])
        a.clearHandLinks()
        XCTAssertEqual(a.linkRuns, [0...2])
    }

    func testTypedAmpLinksNeighbours() {
        var a = boxes(4)
        a.setAmp("  LA12X 3 ch 1 ", for: [1, 2])
        XCTAssertEqual(a.elements[1].amp, "LA12X 3 ch 1")
        XCTAssertEqual(a.elements[2].ampSetByHand, true)
        XCTAssertEqual(a.linkRuns, [1...2])
        a.setAmp("", for: [2])
        XCTAssertNil(a.elements[2].amp)
        XCTAssertNil(a.elements[2].ampSetByHand)
        XCTAssertEqual(a.linkRuns, [])
    }

    func testHandEditsSurviveSaving() throws {
        var a = boxes(3)
        a.link([0, 1])
        a.setAmp("LA4X 1 ch 2", for: [0, 1])
        let design = SystemDesign(name: "x", arrays: [a])
        let back = try JSONDecoder().decode(SystemDesign.self, from: JSONEncoder().encode(design))
        XCTAssertEqual(back.arrays[0].linkRuns, [0...1])
        XCTAssertEqual(back.arrays[0].elements[0].amp, "LA4X 1 ch 2")
    }

    func testSubs() {
        for m in ["KS28", "KS21", "SB18", "SL-SUB", "J-INFRA", "B22-SUB", "1100-LFC", "900-LFC", "USW-210P", "600-HP"] {
            XCTAssertTrue(Enclosure.isSub(model: m), m)
        }
        for m in ["KARA II", "K2", "KSL8", "GSL12", "LEOPARD", "PANTHER-L", "V8", "XSL8"] {
            XCTAssertFalse(Enclosure.isSub(model: m), m)
        }
    }

    /// A project shared to another phone keeps the links, amp channels and angles set by hand.
    func testSharedProjectKeepsHandEdits() throws {
        var array = LineArray(name: "Main", elements: (1...4).map { Enclosure(label: "#\($0)", model: "CO10", splay: 2, site: -2 * Double($0)) })
        array.link([0, 1])
        array.setAmp("CKT 7", for: [2])
        array.setSplay(4, for: [3])
        let design = SystemDesign(name: "Show", source: "show.pdf", vendor: "Clair Bros Canvas report", arrays: [array])
        let back = try JSONDesignReader.read(JSONDesignReader.write(design))
        XCTAssertEqual(back, design)
        XCTAssertEqual(back.arrays[0].elements[3].fileSplay, 2)
        XCTAssertEqual(back.arrays[0].elements[3].site, -10)
        XCTAssertTrue(back.arrays[0].hasHandEdits)
    }
}
