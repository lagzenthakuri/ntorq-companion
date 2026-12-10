import XCTest
@testable import NtorqProtocol

final class HealthTests: XCTestCase {

    func testEngineFrameFromRaceXP() {
        let f: [UInt8] = [0x5A, 0x18, 0x00, 0x00, 0x00, 0x56, 0x56, 0x26, 0x51, 0x00,
                          0x00, 0x7F, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF]
        let e = EngineData(f)
        XCTAssertEqual(e?.batteryVolts, 12.7)
        XCTAssertEqual(e?.engineTempC, 81)
        XCTAssertEqual(e?.intakeAirC, 38)
        XCTAssertEqual(e?.barometricKPa, 86)
        XCTAssertEqual(e?.engineCounter, 0)
        var g = f
        g[12] = 0x01; g[13] = 0x2C; g[14] = 0x00; g[15] = 0x0A
        XCTAssertEqual(EngineData(g)?.engineCounter, 300)
        XCTAssertEqual(EngineData(g)?.distanceCounter, 10)
        XCTAssertNil(EngineData([0x5A, 0x10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
    }

    func testStatusFrameFromRaceXP() {
        let f: [UInt8] = [0x5A, 0x11, 0x00, 0x00, 0x01, 0x00, 0x00, 0x15, 0x00, 0xA3,
                          0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF]
        let s = VehicleStatus(f)
        XCTAssertEqual(s?.serviceDue, true)
        XCTAssertEqual(s?.softwareVersion, 0x15)
        XCTAssertEqual(s?.milBlinkCode, 0)
        XCTAssertEqual(s?.modelByte, 0xA3)
    }

    func testRules() {
        XCTAssertEqual(HealthRules.battery(12.7), .good)
        XCTAssertEqual(HealthRules.battery(14.1), .good)
        XCTAssertEqual(HealthRules.battery(12.0), .attention)
        XCTAssertEqual(HealthRules.battery(11.5), .warning)
        XCTAssertEqual(HealthRules.engineTemp(81), .good)
        XCTAssertEqual(HealthRules.engineTemp(120), .warning)
        XCTAssertEqual(HealthRules.fuel(4), .good)
        XCTAssertEqual(HealthRules.fuel(1), .warning)
        XCTAssertEqual(HealthRules.batteryNote(14.0), "Charging (engine on)")
        XCTAssertEqual(HealthRules.batteryNote(11.0), "Low, check battery")
    }
}
