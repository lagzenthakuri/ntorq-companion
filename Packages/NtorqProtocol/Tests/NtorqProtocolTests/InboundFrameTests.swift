import XCTest
@testable import NtorqProtocol

final class InboundFrameTests: XCTestCase {

    private func frame(_ start: UInt8, _ id: UInt8, fill: UInt8 = 0) -> [UInt8] {
        var b = [UInt8](repeating: fill, count: 20)
        b[0] = start
        b[1] = id
        b[19] = 0xFF
        return b
    }

    func testChallengeWith9BLead() {
        var b = frame(0x9B, 0xF2)
        for i in 2..<18 { b[i] = UInt8(i) }
        let f = InboundFrame(b)
        XCTAssertEqual(f.kind, .challenge(nonce: (2..<18).map { UInt8($0) }))
        XCTAssertTrue(f.isWellFormed)
        XCTAssertEqual(f.label, "CHALLENGE")
    }

    func testChallengeWith9ALead() {
        guard case .challenge = InboundFrame(frame(0x9A, 0xF2)).kind else {
            return XCTFail("0x9A lead must also be a challenge")
        }
    }

    func testF2WithTelemetryStartIsNotAChallenge() {
        XCTAssertEqual(InboundFrame(frame(0x5A, 0xF2)).kind, .unknownId(start: 0x5A, id: 0xF2))
    }

    func testShortChallengeIsNotAChallenge() {
        XCTAssertEqual(InboundFrame([0x9B, 0xF2, 0x01]).kind, .unknownId(start: 0x9B, id: 0xF2))
    }

    func testKnownTelemetry() {
        XCTAssertEqual(InboundFrame(frame(0x5A, 0x10)).kind, .telemetry(id: 0x10, name: "odometer/fuel/speed"))
    }

    func testUnknownId() {
        let f = InboundFrame(frame(0x5B, 0x77))
        XCTAssertEqual(f.kind, .unknownId(start: 0x5B, id: 0x77))
        XCTAssertEqual(f.label, "start 0x5B id 0x77 (unknown)")
    }

    func testUnrecognised() {
        XCTAssertEqual(InboundFrame([0x01, 0x02]).kind, .unrecognised)
        XCTAssertEqual(InboundFrame([]).kind, .unrecognised)
    }

    func testHexAndShape() {
        let f = InboundFrame([0x0A, 0xFF])
        XCTAssertEqual(f.hex, "0A FF")
        XCTAssertFalse(f.isWellFormed)
    }

    func testClusterNameMatch() {
        XCTAssertTrue(NtorqGatt.looksLikeCluster(name: "TVS NTORQ 125"))
        XCTAssertTrue(NtorqGatt.looksLikeCluster(name: "ntorq"))
        XCTAssertFalse(NtorqGatt.looksLikeCluster(name: "AirPods"))
        XCTAssertFalse(NtorqGatt.looksLikeCluster(name: nil))
    }
}
