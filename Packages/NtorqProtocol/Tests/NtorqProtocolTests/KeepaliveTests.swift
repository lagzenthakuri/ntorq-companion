import XCTest
@testable import NtorqProtocol

final class KeepaliveTests: XCTestCase {

    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    func testAfternoonFrame() {
        let f = Keepalive.build(date: date(2026, 12, 10, 19, 5, 42), calendar: utc,
                                signalBars: 3, batteryBars: 4, missedCalls: 2)
        XCTAssertEqual(f, [
            0x5B, 0x4A, 0x34, 0, 0, 2,
            7, 5, 42, 1,          // 7:05:42 PM
            2, 0,                 // missed calls
            10, 12, 26,           // 10/12/26
            0, 0, 0, 0, 0xFF,
        ])
    }

    func testMidnightIsTwelveAM() {
        let f = Keepalive.build(date: date(2026, 1, 1, 0, 0, 0), calendar: utc)
        XCTAssertEqual(f[6], 12)
        XCTAssertEqual(f[9], 0)
    }

    func testNoonIsTwelvePM() {
        let f = Keepalive.build(date: date(2026, 1, 1, 12, 30, 0), calendar: utc)
        XCTAssertEqual(f[6], 12)
        XCTAssertEqual(f[9], 1)
    }

    func testShapeAndNoChecksum() {
        let f = Keepalive.build(calendar: utc)
        XCTAssertEqual(f.count, 20)
        XCTAssertEqual(f[0], 0x5B)
        XCTAssertEqual(f[1], 0x4A)
        XCTAssertEqual(f[17], 0, "find-my-scooter flag must never be set")
        XCTAssertEqual(f[18], 0, "no checksum")
        XCTAssertEqual(f[19], 0xFF)
    }

    func testSignalBatteryClamped() {
        XCTAssertEqual(Keepalive.packSignalBattery(12, -1), 0x90)
        XCTAssertEqual(Keepalive.packSignalBattery(0, 5), 0x05)
    }
}
