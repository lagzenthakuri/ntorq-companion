import XCTest
@testable import NtorqProtocol

final class ManeuverTests: XCTestCase {

    func testArrows() {
        XCTAssertEqual(Maneuver.arrow(for: "Turn right onto Durbar Marg"), .right)
        XCTAssertEqual(Maneuver.arrow(for: "Turn left"), .left)
        XCTAssertEqual(Maneuver.arrow(for: "Keep left at the fork"), .slightLeft)
        XCTAssertEqual(Maneuver.arrow(for: "Bear right onto Ring Road"), .slightRight)
        XCTAssertEqual(Maneuver.arrow(for: "Make a U-turn"), .uTurn)
        XCTAssertEqual(Maneuver.arrow(for: "Arrive at the destination"), .destination)
        XCTAssertEqual(Maneuver.arrow(for: "The destination is on your left"), .destination)
        XCTAssertEqual(Maneuver.arrow(for: "Continue onto Kantipath"), .straight)
        XCTAssertEqual(Maneuver.arrow(for: "At the roundabout, take the second exit"), .straight)
        XCTAssertEqual(Maneuver.arrow(for: "Sharp right"), .sharpRight)
    }

    func testActionFitsLine1() {
        for i in ["Turn right", "Turn left", "Keep left", "Keep right", "Sharp left", "Sharp right",
                  "Make a U-turn", "Arrive", "Continue", "At the roundabout, take the 3rd exit", "Enter the roundabout"] {
            XCTAssertLessThanOrEqual(Maneuver.action(for: i).count, DashboardText.line1Width, i)
        }
        XCTAssertEqual(Maneuver.action(for: "At the roundabout, take the second exit"), "RNDABT X2")
    }

    func testStreet() {
        XCTAssertEqual(Maneuver.street(for: "Turn right onto Durbar Marg"), "DURBAR MG")
        XCTAssertEqual(Maneuver.street(for: "Continue onto Ring Road"), "RING RD")
        XCTAssertEqual(Maneuver.street(for: "Turn left toward the Thamel Chowk"), "THAMEL CK")
        XCTAssertEqual(Maneuver.street(for: "Turn left"), "")
    }
}
