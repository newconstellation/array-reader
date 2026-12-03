import XCTest
@testable import ArrayReaderCore

final class HangGeometryTests: XCTestCase {
    let kara = LineArray(name: "KARA L", frame: "M-BUMP+MBAR hole B", pickPoint: "6", siteAngle: -7,
                         elements: zip([5, 1, 1, 2, 3, 7.5, 10], [-7, -8, -9, -11, -14, -21.5, -31.5]).enumerated().map {
                             Enclosure(label: "#\($0.offset + 1)", model: "KARA II", splay: $0.element.0, site: $0.element.1)
                         })

    func testShape() {
        let g = HangGeometry(array: kara)
        XCTAssertEqual(g.boxes.count, 7)
        XCTAssertNotNil(g.frame)
        // Front faces right.
        let top = g.boxes[0]
        XCTAssertGreaterThan(top.corners[0].x, top.corners[1].x)
        // Boxes hang downward and the hinge is shared at the front.
        for (upper, lower) in zip(g.boxes, g.boxes.dropFirst()) {
            XCTAssertEqual(upper.corners[3].x, lower.corners[0].x, accuracy: 1e-9)
            XCTAssertEqual(upper.corners[3].y, lower.corners[0].y, accuracy: 1e-9)
            // Splay opens a gap at the rear rather than overlapping.
            XCTAssertGreaterThanOrEqual(lower.corners[1].y, upper.corners[2].y - 1e-9)
        }
        XCTAssertEqual(g.boxes.map(\.angleText), ["5°", "1°", "1°", "2°", "3°", "7.5°", "10°"])
    }

    func testPickAboveCentreOfGravity() {
        let g = HangGeometry(array: kara)
        XCTAssertEqual(g.pickPoint.x, g.centreOfGravity.x, accuracy: 1e-9)
        XCTAssertLessThan(g.pickPoint.y, g.centreOfGravity.y)
    }

    func testPickupBarForward() throws {
        let g = HangGeometry(array: kara)   // M-BAR
        XCTAssertEqual(g.barPosition, .forward)
        let bar = try XCTUnwrap(g.bar), frame = try XCTUnwrap(g.frame)
        // Front faces right, so overhanging the rear means reaching further left than the frame.
        XCTAssertLessThan(bar.map(\.x).min()!, frame.map(\.x).min()! - 0.3)
        XCTAssertEqual(g.pickPoint.x, g.centreOfGravity.x, accuracy: 1e-9)
    }

    func testPickupBarRearward() {
        var a = kara
        a.frame = "MG-PANTHER-Rearward"
        let g = HangGeometry(array: a)
        XCTAssertEqual(g.barPosition, .rearward)
        XCTAssertGreaterThan(g.bar!.map(\.x).max()!, g.frame!.map(\.x).max()! + 0.3)
        XCTAssertNil(HangGeometry.barPosition(frame: "KIBU-SB front"))
        XCTAssertEqual(HangGeometry.barPosition(frame: "KSL Flying frame, angle -0.7°"), .forward)
    }

    func testTwoPointPick() throws {
        var a = kara
        a.rearPickPoint = "rear hole 26"
        let g = HangGeometry(array: a)
        let front = try XCTUnwrap(g.frontPick), rear = try XCTUnwrap(g.rearPick)
        XCTAssertGreaterThan(front.x, rear.x)
    }

    func testLinkBrackets() {
        var a = kara
        for i in a.elements.indices { a.elements[i].amp = "ch \(i / 2)" }   // pairs: #1+#2, #3+#4, #5+#6, #7 alone
        XCTAssertEqual(a.linkRuns, [0...1, 2...3, 4...5])
        let links = HangGeometry(array: a).links
        XCTAssertEqual(links.map(\.number), [1, 2, 3])
        XCTAssertTrue(links.allSatisfy { $0.bottom.y > $0.top.y })
    }

    func testNoFrame() {
        var a = kara
        a.frame = nil
        XCTAssertNil(HangGeometry(array: a).frame)
    }

    func testSubsAreRectangles() {
        let subs = LineArray(name: "SUB L", frame: "KS28-BUMP", siteAngle: 0,
                             elements: (1...4).map { Enclosure(label: "#\($0)", model: "KS28", splay: 0, site: 0) })
        let g = HangGeometry(array: subs)
        for box in g.boxes {
            XCTAssertTrue(box.isSub)
            // Front and rear faces are the same height.
            XCTAssertEqual(box.corners[3].y - box.corners[0].y, box.corners[2].y - box.corners[1].y, accuracy: 1e-9)
            XCTAssertEqual(box.corners[3].y - box.corners[0].y, HangGeometry.subHeight, accuracy: 1e-9)
        }
        XCTAssertFalse(HangGeometry(array: kara).boxes[0].isSub)
    }
}
