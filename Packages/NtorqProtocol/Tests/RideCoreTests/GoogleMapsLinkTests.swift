import XCTest
@testable import RideCore

final class GoogleMapsLinkTests: XCTestCase {

    func testSharedTextWithShortLink() {
        let text = "Bhat-Bhateni Supermarket\nMaharajgunj, Kathmandu 44600\nhttps://maps.app.goo.gl/AbCdEf123"
        let url = GoogleMapsLink.firstURL(in: text)
        XCTAssertEqual(url?.absoluteString, "https://maps.app.goo.gl/AbCdEf123")
        XCTAssertTrue(GoogleMapsLink.needsResolving(url!))
        XCTAssertEqual(GoogleMapsLink.sharedName(in: text), "Bhat-Bhateni Supermarket")
    }

    func testPlaceUrlPrefersPinOverMapCentre() {
        let url = URL(string: "https://www.google.com/maps/place/Ratna+Park/@27.7050,85.3140,17z/data=!3m1!4b1!4m6!3m5!1s0x39eb19!8m2!3d27.7061!4d85.3155!16s%2Fg%2F11")!
        let p = GoogleMapsLink.parse(url)
        XCTAssertEqual(p.name, "Ratna Park")
        XCTAssertEqual(p.latitude!, 27.7061, accuracy: 1e-9)
        XCTAssertEqual(p.longitude!, 85.3155, accuracy: 1e-9)
    }

    func testQueryCoordinatesAndDroppedPin() {
        let p = GoogleMapsLink.parse(URL(string: "https://maps.google.com/?q=27.6915,85.3420")!)
        XCTAssertEqual(p.latitude!, 27.6915, accuracy: 1e-9)
        let pin = GoogleMapsLink.parse(URL(string: "https://www.google.com/maps/search/?api=1&query=27.7172%2C85.3240")!)
        XCTAssertEqual(pin.longitude!, 85.3240, accuracy: 1e-9)
    }

    func testNameOnlyLinkFallsBackToSearch() {
        let p = GoogleMapsLink.parse(URL(string: "https://maps.google.com/?q=Kathmandu+Durbar+Square&ftid=0x39eb1")!)
        XCTAssertFalse(p.hasCoordinate)
        XCTAssertEqual(p.name, "Kathmandu Durbar Square")
    }

    func testMapCentreOnly() {
        let p = GoogleMapsLink.parse(URL(string: "https://www.google.com/maps/@27.7000,85.3000,15z")!)
        XCTAssertEqual(p.latitude!, 27.7, accuracy: 1e-9)
    }

    func testIgnoresOtherLinks() {
        XCTAssertNil(GoogleMapsLink.firstURL(in: "see https://example.com/maps/x and https://google.com/search?q=a"))
    }
}
