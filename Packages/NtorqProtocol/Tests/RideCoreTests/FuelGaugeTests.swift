import XCTest
@testable import RideCore

final class FuelGaugeTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Builds samples from (distanceKm, bars) pairs, one minute apart.
    func samples(_ pairs: [(Double, Int)]) -> [FuelGauge.Sample] {
        pairs.enumerated().map { i, p in
            FuelGauge.Sample(date: t0.addingTimeInterval(Double(i) * 60), distanceKm: p.0, fuelBars: p.1)
        }
    }

    func testNeedsAtLeastTwoBars() {
        // Only one bar dropped: too little to report.
        XCTAssertNil(FuelGauge.estimate(samples([(100, 6), (140, 5)])))
    }

    func testKmPerLitreFromBarDrops() {
        // 120 km while three bars drained. 3 bars = 3 × (5.3/6) = 2.65 L → 120 / 2.65 ≈ 45.3.
        let e = FuelGauge.estimate(samples([(100, 6), (140, 5), (180, 4), (220, 3)]))
        XCTAssertNotNil(e)
        XCTAssertEqual(e!.barsUsed, 3)
        XCTAssertEqual(e!.distanceKm, 120, accuracy: 0.001)
        XCTAssertEqual(e!.litresUsed, 2.65, accuracy: 0.001)
        XCTAssertEqual(e!.kmPerLitre, 120 / 2.65, accuracy: 0.01)
    }

    func testRefillIsIgnored() {
        // Drains 6→3 over 120 km, fills back to 6, drains again 6→4 over 80 km.
        // Only the draining counts: 5 bars over 200 km. Fill-ups add nothing.
        let e = FuelGauge.estimate(samples([(0, 6), (40, 5), (80, 4), (120, 3),
                                            (120, 6), (160, 5), (200, 4)]))
        XCTAssertNotNil(e)
        XCTAssertEqual(e!.barsUsed, 5)
        XCTAssertEqual(e!.distanceKm, 200, accuracy: 0.001)
    }

    func testTripMeterResetIntervalSkipped() {
        // Distance jumps backwards (meter reset) between two drops: that interval is dropped,
        // but the clean intervals before and after still count.
        let e = FuelGauge.estimate(samples([(300, 6), (340, 5), (10, 4), (50, 3)]))
        XCTAssertNotNil(e)
        // Only 6→5 (40 km) and 4→3 (40 km) are trustworthy; the 5→4 reset interval is skipped.
        XCTAssertEqual(e!.barsUsed, 2)
        XCTAssertEqual(e!.distanceKm, 80, accuracy: 0.001)
    }

    func testGaugeFlickerBelowOneKmIgnored() {
        // A bar drops and comes straight back within 0.4 km (lean/vibration), then real draining.
        let e = FuelGauge.estimate(samples([(100, 5), (100.4, 4), (100.6, 5), (145, 4), (190, 3)]))
        XCTAssertNotNil(e)
        // The flicker intervals (<1 km) are ignored; 5→4 (44.4 km) and 4→3 (45 km) count.
        XCTAssertEqual(e!.barsUsed, 2)
        XCTAssertEqual(e!.distanceKm, 44.4 + 45, accuracy: 0.001)
    }

    func testEmptyAndSingleSample() {
        XCTAssertNil(FuelGauge.estimate([]))
        XCTAssertNil(FuelGauge.estimate(samples([(100, 6)])))
    }
}
