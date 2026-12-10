import XCTest
@testable import RideCore

final class TurnCueTests: XCTestCase {

    func testSecondLeft() {
        let c = TurnCue(instruction: "Turn left onto Kanti Path", roadsBefore: 1)
        XCTAssertEqual(c.line1(distance: 180, alternate: false), "2ND LEFT")
        XCTAssertEqual(c.line1(distance: 40, alternate: false), "NOW LEFT")
        XCTAssertEqual(c.phrase, "Take the second left onto Kanti Path")
    }

    func testPlainTurnUnchanged() {
        let c = TurnCue(instruction: "Turn right onto Darbar Marg")
        XCTAssertEqual(c.line1(distance: 300, alternate: true), "TURN RIGHT")
        XCTAssertEqual(c.spoken, "Turn right onto Darbar Marg")
    }

    func testThenWarningAlternates() {
        let c = TurnCue(instruction: "Turn left", next: "Turn right onto Durbar Marg", gapToNext: 90)
        XCTAssertEqual(c.line1(distance: 200, alternate: false), "TURN LEFT")
        XCTAssertEqual(c.line1(distance: 200, alternate: true), "THEN RIGHT")
        XCTAssertEqual(c.line1(distance: 30, alternate: true), "NOW LEFT")
        XCTAssertEqual(c.spoken, "Turn left, then turn right")
    }

    func testFarNextTurnNotMentioned() {
        let c = TurnCue(instruction: "Turn left", next: "Turn right", gapToNext: 800)
        XCTAssertNil(c.thenTurn)
        XCTAssertEqual(c.line1(distance: 200, alternate: true), "TURN LEFT")
    }

    func testRoundaboutExit() {
        let c = TurnCue(instruction: "At the roundabout, take the 2nd exit onto Ring Road")
        XCTAssertEqual(c.line1(distance: 120, alternate: false), "RNDABT X2")
        XCTAssertEqual(c.line1(distance: 20, alternate: false), "EXIT 2 NOW")
    }

    func testLinesFitTheDashboard() {
        let cues = [TurnCue(instruction: "Make a U-turn", next: "At the roundabout, take the 3rd exit", gapToNext: 50),
                    TurnCue(instruction: "Turn sharp right", roadsBefore: 2, next: "Make a U-turn", gapToNext: 60)]
        for c in cues {
            for d in [20, 300] { for alt in [false, true] {
                XCTAssertLessThanOrEqual(c.line1(distance: d, alternate: alt).count, 10, "\(c) \(d) \(alt)")
            } }
        }
    }

    func testCountsSideRoadsFromOSRMJunctions() throws {
        // Heading north along a road with one left side road 100 m before a left turn.
        let json = #"""
        {"code":"Ok","routes":[{"distance":400,"duration":60,
          "geometry":{"coordinates":[[85.3,27.700],[85.3,27.7036]]},
          "legs":[{"steps":[
            {"distance":400,"name":"Main Rd","maneuver":{"type":"depart","location":[85.3,27.700]},
             "intersections":[
               {"location":[85.3,27.700],"bearings":[0],"entry":[true],"out":0},
               {"location":[85.3,27.7027],"bearings":[0,180,270],"entry":[true,false,true],"in":1,"out":0},
               {"location":[85.3,27.7030],"bearings":[0,90,180],"entry":[true,true,false],"in":2,"out":0}]},
            {"distance":200,"name":"Kanti Path","maneuver":{"type":"turn","modifier":"left","location":[85.3,27.7036]},
             "intersections":[{"location":[85.3,27.7036],"bearings":[0,180,270],"entry":[true,false,true],"in":1,"out":2}]},
            {"distance":0,"name":"","maneuver":{"type":"arrive","location":[85.298,27.7036]}}
          ]}]}]}
        """#
        let plan = try OSMRoute.parse(Data(json.utf8))
        XCTAssertEqual(plan.steps[1].instruction, "Turn left onto Kanti Path")
        XCTAssertEqual(plan.steps[1].roadsBefore, 1)   // the right-hand road doesn't count
    }
}
