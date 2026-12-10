import XCTest
@testable import RideCore

final class VoicePrompterTests: XCTestCase {

    func testFarTurnGetsHeadsUpPrepareAndNow() {
        var v = VoicePrompter()
        let turn = "Turn right onto Darbar Marg"
        XCTAssertEqual(v.update(stepIndex: 1, instruction: turn, distance: 1240), "In 1.2 kilometres, turn right onto Darbar Marg")
        XCTAssertNil(v.update(stepIndex: 1, instruction: turn, distance: 900))
        XCTAssertEqual(v.update(stepIndex: 1, instruction: turn, distance: 490), "In 500 metres, turn right onto Darbar Marg")
        XCTAssertNil(v.update(stepIndex: 1, instruction: turn, distance: 300))
        XCTAssertEqual(v.update(stepIndex: 1, instruction: turn, distance: 95), "Turn right onto Darbar Marg")
        XCTAssertNil(v.update(stepIndex: 1, instruction: turn, distance: 40))
    }

    func testCloseTurnSkipsTheExtraPrompts() {
        var v = VoicePrompter()
        XCTAssertEqual(v.update(stepIndex: 2, instruction: "Keep left", distance: 320), "In 300 metres, keep left")
        XCTAssertNil(v.update(stepIndex: 2, instruction: "Keep left", distance: 250))
        XCTAssertEqual(v.update(stepIndex: 2, instruction: "Keep left", distance: 80), "Keep left")
    }

    func testVeryCloseTurnOnlySaysNow() {
        var v = VoicePrompter()
        XCTAssertNil(v.update(stepIndex: 3, instruction: "Turn left", distance: 180))
        XCTAssertEqual(v.update(stepIndex: 3, instruction: "Turn left", distance: 90), "Turn left")
    }

    func testLongStretchAndStartWording() {
        var v = VoicePrompter()
        XCTAssertEqual(v.update(stepIndex: 0, instruction: "Start on Kanti Path", distance: 3400),
                       "Continue for 3.4 kilometres, then head along Kanti Path")
    }

    func testRounding() {
        XCTAssertEqual(VoicePrompter.round(87), "90 metres")
        XCTAssertEqual(VoicePrompter.round(333), "350 metres")
        XCTAssertEqual(VoicePrompter.round(2000), "2 kilometres")
    }
}
