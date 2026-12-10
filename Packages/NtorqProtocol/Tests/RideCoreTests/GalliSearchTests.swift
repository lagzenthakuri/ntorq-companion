import XCTest
@testable import RideCore

/// Shapes follow the documented API (via react-gallimaps types); to be confirmed with a live reply.
final class GalliSearchTests: XCTestCase {

    let reply = #"""
    {"success": true, "message": "ok", "data": {"type": "FeatureCollection", "features": [
      {"type": "Feature",
       "properties": {"searchedItem": "Police Circle", "province": "Bagmati", "district": "Kathmandu",
                      "municipality": "Kathmandu Metropolitan City", "ward": "10", "distance": 5230.4},
       "geometry": {"type": "Point", "coordinates": [85.3375, 27.6910]}},
      {"type": "Feature",
       "properties": {"searchedItem": "Shankhamul Marg", "district": "Kathmandu", "municipality": "Kathmandu", "ward": 31},
       "geometry": {"type": "MultiLineString", "coordinates": [[[85.330, 27.690], [85.332, 27.688], [85.334, 27.686]]]}},
      {"type": "Feature",
       "properties": {"searchedItem": "Ratna Park", "district": "Kathmandu", "distance": "120"},
       "geometry": {"type": "MultiPolygon", "coordinates": [[[[85.31, 27.70], [85.32, 27.70], [85.32, 27.71], [85.31, 27.71], [85.31, 27.70]]]]}},
      {"type": "Feature", "properties": {"searchedItem": ""}, "geometry": {"type": "Point", "coordinates": [85, 27]}},
      {"type": "Feature", "properties": {"searchedItem": "No geometry"}}
    ]}}
    """#

    func testParsesPointsRoadsAndAreas() throws {
        let places = try GalliSearch.parse(Data(reply.utf8))
        XCTAssertEqual(places.map(\.name), ["Police Circle", "Shankhamul Marg", "Ratna Park"])

        XCTAssertEqual(places[0].latitude, 27.6910, accuracy: 1e-9)          // [lon, lat] swapped
        XCTAssertEqual(places[0].longitude, 85.3375, accuracy: 1e-9)
        XCTAssertEqual(places[0].area, "Ward 10, Kathmandu Metropolitan City, Kathmandu")
        XCTAssertEqual(places[0].distance, 5230.4)

        XCTAssertEqual(places[1].latitude, 27.688, accuracy: 1e-9)           // middle of the road
        XCTAssertEqual(places[1].area, "Ward 31, Kathmandu, Kathmandu")

        XCTAssertEqual(places[2].latitude, 27.705, accuracy: 1e-9)           // middle of the area
        XCTAssertEqual(places[2].longitude, 85.315, accuracy: 1e-9)
        XCTAssertEqual(places[2].distance, 120)
    }

    func testApiErrorMessage() {
        let bad = Data(#"{"success": false, "message": "Invalid access token", "data": null}"#.utf8)
        XCTAssertThrowsError(try GalliSearch.parse(bad)) {
            XCTAssertEqual($0 as? GalliSearch.Failure, .api("Invalid access token"))
        }
    }

    func testEmptyResults() throws {
        XCTAssertEqual(try GalliSearch.parse(Data(#"{"success": true, "data": {"features": []}}"#.utf8)), [])
    }

    func testURLEncodesQuery() {
        let url = GalliSearch.url(query: "New Baneshwor & Co", latitude: 27.7, longitude: 85.3, token: "T")!.absoluteString
        XCTAssertTrue(url.hasPrefix("https://route-init.gallimap.com/api/v1/search/currentLocation?"))
        XCTAssertTrue(url.contains("name=New%20Baneshwor%20%26%20Co"))
        XCTAssertTrue(url.contains("currentLat=27.700000"))
    }
}
