import XCTest
@testable import NtorqProtocol

final class TelemetryTests: XCTestCase {

    /// Captured from a 2026 Ntorq Race XP; the dashboard showed TRIP 741.5 km.
    let captured: [UInt8] = [0x5A, 0x10, 0x00, 0x00, 0x1C, 0xF7, 0x04, 0x00, 0x00, 0x00,
                             0x09, 0x50, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF]

    func testDecodesRealFrame() {
        let s = Speedometer(captured)
        XCTAssertEqual(s?.speedKph, 0)
        XCTAssertEqual(s?.distanceKm, 741.5)
        XCTAssertEqual(s?.fuelBars, 4)
        XCTAssertEqual(s?.ignitionText, "On")
    }

    func testRejectsOtherFrames() {
        XCTAssertNil(Speedometer([0x5A, 0x18, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        XCTAssertNil(Speedometer([0x5A, 0x10]))
    }

    func testMessageRowFrames() {
        let f = Outbound.messageRow("HELLO", .row2).bytes
        XCTAssertEqual(Array(f[0...1]), [0x5B, 0x63])
        XCTAssertEqual(Array(f[2..<7]), Array("HELLO".utf8))
        XCTAssertEqual(f[19], 0xFF)
        XCTAssertEqual(Outbound.messageRow("x", .row1).slot, "row76")
        XCTAssertNotEqual(Outbound.navText("a", .primary).slot, Outbound.navText("a", .secondary).slot)
    }
}
