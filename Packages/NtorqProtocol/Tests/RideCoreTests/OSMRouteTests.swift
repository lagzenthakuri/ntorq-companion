import XCTest
import NtorqProtocol
@testable import RideCore

final class OSMRouteTests: XCTestCase {
    /// Trimmed real response from routing.openstreetmap.de (Ratna Park to New Baneshwor).
    let fixture = #"""
{"code": "Ok", "routes": [{"distance": 4506, "duration": 436, "geometry": {"coordinates": [[85.313743, 27.704192], [85.313755, 27.704268], [85.313772, 27.704388], [85.313782, 27.70446], [85.313835, 27.704547]], "type": "LineString"}, "legs": [{"steps": [{"distance": 284.8, "name": "कान्ति पथ", "maneuver": {"type": "depart", "modifier": "right", "location": [85.313743, 27.704192]}}, {"distance": 123.4, "name": "रत्नपार्क पथ", "maneuver": {"type": "turn", "modifier": "slight right", "location": [85.31419, 27.706723]}}, {"distance": 106.4, "name": "रत्न पार्क पथ", "maneuver": {"type": "new name", "modifier": "straight", "location": [85.315266, 27.706583]}}, {"distance": 751.1, "name": "दरबार मार्ग", "maneuver": {"type": "turn", "modifier": "right", "location": [85.316217, 27.70615]}}, {"distance": 0, "name": "राधा मोहन मार्ग", "maneuver": {"type": "arrive", "modifier": "left", "location": [85.34188, 27.691342]}}], "weight": 440, "summary": "राम शाह पथ, टंका प्रसाद घुमती सडक", "duration": 436, "distance": 4506}]}]}
"""#

    func testParsesRealKathmanduRoute() throws {
        let plan = try OSMRoute.parse(Data(fixture.utf8), latinize: Latinize.name)
        XCTAssertEqual(plan.source, "OpenStreetMap")
        XCTAssertEqual(plan.distance, 4506)
        XCTAssertEqual(plan.coordinates.count, 5)
        XCTAssertEqual(plan.coordinates[0].latitude, 27.704192, accuracy: 1e-6)   // [lon, lat] swapped
        XCTAssertEqual(plan.steps.map(\.instruction), [
            "Start on Kanti Path",
            "Keep right onto Ratnapark Path",
            "Turn right onto Darabar Marg",
            "Arrive at your destination",
        ])
        // The "new name" step is not a turn: its 106.4 m join the step before.
        XCTAssertEqual(plan.steps[1].distance, 123.4 + 106.4, accuracy: 0.01)
        XCTAssertEqual(plan.steps[2].latitude, 27.70615, accuracy: 1e-6)
    }

    func testInstructionsReadByDashboardParser() throws {
        let plan = try OSMRoute.parse(Data(fixture.utf8), latinize: Latinize.name)
        XCTAssertEqual(Maneuver.arrow(for: plan.steps[1].instruction), .slightRight)
        XCTAssertEqual(Maneuver.action(for: plan.steps[2].instruction), "TURN RIGHT")
        XCTAssertEqual(Maneuver.street(for: plan.steps[2].instruction), "DARABAR MG")
        XCTAssertEqual(Maneuver.arrow(for: plan.steps[3].instruction), .destination)
    }

    func testRoundaboutForkAndUturnWording() {
        func m(_ type: String, _ mod: String? = nil, exit: Int? = nil) -> OSMRoute.Maneuver {
            OSMRoute.Maneuver(type: type, modifier: mod, exit: exit, location: [85.3, 27.7])
        }
        XCTAssertEqual(OSMRoute.instruction(m("roundabout", "right", exit: 2), road: "Ring Road"),
                       "At the roundabout, take the 2nd exit onto Ring Road")
        XCTAssertEqual(Maneuver.action(for: OSMRoute.instruction(m("roundabout", exit: 2), road: "")!), "RNDABT X2")
        XCTAssertEqual(OSMRoute.instruction(m("fork", "slight left"), road: ""), "Keep left")
        XCTAssertEqual(OSMRoute.instruction(m("turn", "uturn"), road: ""), "Make a U-turn")
        XCTAssertNil(OSMRoute.instruction(m("continue", "straight"), road: "X"))
        XCTAssertNil(OSMRoute.instruction(m("new name", "straight"), road: "X"))
        XCTAssertEqual(OSMRoute.instruction(m("end of road", "left"), road: "Araniko Highway"), "Turn left onto Araniko Highway")
    }

    func testNoRouteError() {
        let data = Data(#"{"code":"NoRoute","message":"Impossible route between points"}"#.utf8)
        XCTAssertThrowsError(try OSMRoute.parse(data)) { error in
            XCTAssertEqual(error as? OSMRoute.Failure, .noRoute("Impossible route between points"))
        }
    }

    func testLatinize() {
        XCTAssertEqual(Latinize.name("दरबार मार्ग"), "Darabar Marg")
        XCTAssertEqual(Latinize.name("कान्ति पथ"), "Kanti Path")
        XCTAssertEqual(Latinize.name("राधा मोहन मार्ग"), "Radha Mohan Marg")
        XCTAssertEqual(Latinize.name("टंका प्रसाद घुमती सडक"), "Tanka Prasad Ghumati Sadak")
        XCTAssertEqual(Latinize.name("Sri Ekata Marg"), "Sri Ekata Marg")
    }
}
