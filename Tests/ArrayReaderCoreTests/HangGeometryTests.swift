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

    func testNoFrame() {
        var a = kara
        a.frame = nil
        XCTAssertNil(HangGeometry(array: a).frame)
    }
}
