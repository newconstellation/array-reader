import XCTest
@testable import ArrayReaderCore

final class UnitsTests: XCTestCase {
    func testLengths() {
        XCTAssertEqual(Units.length("13.05", unit: "ft.in", in: .imperial), "13′ 5″")
        XCTAssertEqual(Units.length("13.05", unit: "ft.in", in: .metric), "4.09 m")
        XCTAssertEqual(Units.length("14.20", unit: "ft", in: .imperial), "14′ 2″")
        XCTAssertEqual(Units.length("6.97", unit: "m", in: .imperial), "22′ 10″")
        XCTAssertEqual(Units.length("6.97", unit: "m", in: .metric), "6.97 m")
        XCTAssertNil(Units.length(nil, unit: "m", in: .metric))
    }

    func testWeights() {
        XCTAssertEqual(Units.weight("462.64 lb", in: .imperial), "462.64 lb")   // printed value kept
        XCTAssertEqual(Units.weight("462.64 lb", in: .metric), "209.8 kg")
        XCTAssertEqual(Units.weight("969.9 kg", in: .imperial), "2138.3 lb")
        XCTAssertEqual(Units.weight("969.9 kg", in: .metric), "969.9 kg")
    }

    func testCoordinates() {
        XCTAssertEqual(Units.coordinates("front (4.50, -24.00, 25.00)", unit: "ft", in: .imperial),
                       "front (4.50, -24.00, 25.00 ft)")
        XCTAssertEqual(Units.coordinates("front (4.50, -24.00, 25.00)", unit: "ft", in: .metric),
                       "front (1.37, -7.32, 7.62 m)")
        XCTAssertEqual(Units.coordinates("front hole 1", unit: "m", in: .imperial), "front hole 1")
    }

    func testNoNegativeZeroAngle() {
        XCTAssertEqual(Enclosure.formatAngle(-0.0), "0°")
        XCTAssertEqual(Enclosure.formatAngle(-7.5), "-7.5°")
    }
}
