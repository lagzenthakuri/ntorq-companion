import XCTest
@testable import RideCore

final class AwayUseTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var before: UsageSnapshot { UsageSnapshot(time: t0, distanceKm: 741.5, fuelBars: 4) }
    func after(km: Double, fuel: Int = 4) -> UsageSnapshot {
        UsageSnapshot(time: t0.addingTimeInterval(3600 * 15), distanceKm: km, fuelBars: fuel)
    }

    func testNothingChanged() {
        XCTAssertNil(AwayCheck.evaluate(before: before, after: after(km: 741.5)))
        XCTAssertNil(AwayCheck.evaluate(before: before, after: after(km: 741.6)))       // meter rounding
        XCTAssertNil(AwayCheck.evaluate(before: before, after: after(km: 741.5, fuel: 3)))  // one-bar flicker
    }

    func testRiddenByOthers() {
        let v = AwayCheck.evaluate(before: before, after: after(km: 755.7, fuel: 3))!
        XCTAssertEqual(v.kind, .usedByOthers)
        XCTAssertEqual(v.distanceKm!, 14.2, accuracy: 0.001)
        XCTAssertEqual(v.fuelBarsUsed, 1)
        XCTAssertEqual(v.reasons, ["+14.2 km on the dashboard", "fuel 4 → 3 bars"])
    }

    func testOwnerRidingWithoutAppIsNotBlamedOnOthers() {
        let v = AwayCheck.evaluate(before: before, after: after(km: 751.5), phoneRideKm: 9.4)!
        XCTAssertEqual(v.kind, .probablyYou)
        let w = AwayCheck.evaluate(before: before, after: after(km: 751.5), phoneRideKm: 3)!
        XCTAssertEqual(w.kind, .usedByOthers)
    }

    func testTripResetIsFlaggedWithUnknownDistance() {
        let v = AwayCheck.evaluate(before: before, after: after(km: 2.3))!
        XCTAssertTrue(v.tripReset)
        XCTAssertNil(v.distanceKm)
        XCTAssertEqual(v.kind, .usedByOthers)
    }

    func testFuelDropAloneCounts() {
        XCTAssertEqual(AwayCheck.evaluate(before: before, after: after(km: 741.5, fuel: 2))?.fuelBarsUsed, 2)
    }

    func testMovedFromParkingSpotBeyondGpsError() {
        XCTAssertNil(AwayCheck.evaluate(before: before, after: after(km: 741.5), movedMeters: 120, gpsErrorMeters: 20))
        XCTAssertNil(AwayCheck.evaluate(before: before, after: after(km: 741.5), movedMeters: 200, gpsErrorMeters: 80))
        let v = AwayCheck.evaluate(before: before, after: after(km: 741.5), movedMeters: 2100, gpsErrorMeters: 30)!
        XCTAssertEqual(v.reasons, ["moved 2.1 km from where you parked"])
    }
}
