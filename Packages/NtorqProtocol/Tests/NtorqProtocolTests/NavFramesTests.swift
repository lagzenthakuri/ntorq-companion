import XCTest
@testable import NtorqProtocol

final class NavFramesTests: XCTestCase {

    func testControlFrameBigEndian() {
        let f = NavControl(distanceMeters: 900, etaMinutes: 3, remainingMeters: 70_000,
                           arrow: .right, rows: 2, active: true).bytes
        XCTAssertEqual(f, [
            0x5A, 0x4E,
            0x03, 0x84,          // 900 m
            0x00, 0x03,          // 3 min
            0x01, 0x11, 0x70,    // 70000 m
            3,                   // right
            2, 1,                // 2 rows, active
            0, 0, 0, 0, 0, 0, 0, 0xFF,
        ])
    }

    func testControlSaturatesAndReusesDistance() {
        let f = NavControl(distanceMeters: 99_999, arrow: .straight, rows: 1, active: true).bytes
        XCTAssertEqual(Array(f[2...3]), [0xFF, 0xFF])
        XCTAssertEqual(Array(f[6...8]), [0x00, 0xFF, 0xFF], "remaining <= 0 reuses distance-to-turn")
        XCTAssertEqual(NavControl(distanceMeters: -5, arrow: .left, rows: 9, active: true).bytes[2...3], [0, 0])
        XCTAssertEqual(NavControl(distanceMeters: 1, arrow: .left, rows: 9, active: true).bytes[10], 2)
    }

    func testStopFrame() {
        let f = NavControl.stop.bytes
        XCTAssertEqual(f[11], 0)
        XCTAssertEqual(f[19], 0xFF)
    }

    func testTextFrame() {
        let f = NavText.bytes("TAKE RIGHT", line: .primary)
        XCTAssertEqual(Array(f[0...1]), [0x5B, 0x4F])
        XCTAssertEqual(Array(f[2..<12]), Array("TAKE RIGHT".utf8))
        XCTAssertTrue(f[12..<19].allSatisfy { $0 == 0 })
        XCTAssertEqual(f[19], 0xFF)
        XCTAssertEqual(NavText.bytes("x", line: .secondary)[1], 0x50)
    }

    func testTextNeverOverrunsTerminator() {
        let f = NavText.bytes(String(repeating: "A", count: 40), line: .primary)
        XCTAssertEqual(f.count, 20)
        XCTAssertEqual(f[18], UInt8(ascii: "A"))
        XCTAssertEqual(f[19], 0xFF)
    }

    func testSanitize() {
        XCTAssertEqual(DashboardText.sanitize("Hello, World!"), "Hello World")
        XCTAssertEqual(DashboardText.sanitize("Café"), "Cafe")
        XCTAssertEqual(DashboardText.sanitize("Hi 🙂 there"), "Hi X there")
        XCTAssertEqual(DashboardText.sanitize("NH-44 <- ^"), "NH-44 <- ^")
        XCTAssertEqual(DashboardText.sanitize("  a   b  "), "a b")
        XCTAssertEqual(DashboardText.sanitize("काठमाडौं Road"), "Road")
        XCTAssertEqual(DashboardText.sanitize(""), "")
        XCTAssertEqual(DashboardText.sanitize(String(repeating: "B", count: 30)).count, 17)
    }

    func testOutboundOnlyBuildsKnownFrames() {
        XCTAssertEqual(Outbound.navText("HI", .primary).bytes, NavText.bytes("HI", line: .primary))
        XCTAssertEqual(Outbound.navControl(.stop).name, "nav stop")
        XCTAssertEqual(Outbound.keepalive(Date()).bytes[1], 0x4A)
    }
}
