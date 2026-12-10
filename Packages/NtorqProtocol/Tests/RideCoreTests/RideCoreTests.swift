import XCTest
@testable import RideCore

final class TrackTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Points heading north at `mps` metres per second, one per second.
    func line(_ n: Int, mps: Double, start: Int = 0) -> [TrackPoint] {
        (0..<n).map { i in
            TrackPoint(latitude: 27.7 + Double(start + i) * mps / 111_195, longitude: 85.3,
                       time: t0.addingTimeInterval(Double(start + i)), speed: mps, accuracy: 5)
        }
    }

    func testHaversineOneDegreeLatitude() {
        XCTAssertEqual(Geo.distance(0, 0, 1, 0), 111_195, accuracy: 5)
    }

    func testDistanceAndSpeeds() {
        let s = TrackFilter.stats(line(101, mps: 10))       // 100 s at 36 km/h
        XCTAssertEqual(s.distanceKm, 1.0, accuracy: 0.01)
        XCTAssertEqual(s.durationSeconds, 100)
        XCTAssertEqual(s.averageSpeedKph, 36, accuracy: 0.5)
        XCTAssertEqual(s.maxSpeedKph, 36, accuracy: 0.5)
    }

    func testGpsJumpAndBadAccuracyDropped() {
        var pts = line(11, mps: 10)
        pts.insert(TrackPoint(latitude: 28.5, longitude: 85.3, time: t0.addingTimeInterval(5.5), speed: 10), at: 6)
        pts.insert(TrackPoint(latitude: 27.0, longitude: 85.3, time: t0.addingTimeInterval(3.5), accuracy: 200), at: 4)
        XCTAssertEqual(TrackFilter.clean(pts).count, 11)
        XCTAssertEqual(TrackFilter.stats(pts).distanceKm, 0.1, accuracy: 0.002)
    }

    func testStandingStillWanderNotCounted() {
        let pts = (0..<60).map { i in
            TrackPoint(latitude: 27.7 + (i.isMultiple(of: 2) ? 0 : 0.00001), longitude: 85.3,
                       time: t0.addingTimeInterval(Double(i)), speed: 0, accuracy: 5)
        }
        let s = TrackFilter.stats(pts)
        XCTAssertEqual(s.distanceKm, 0)
        XCTAssertEqual(s.stationarySeconds, 59)
    }

    func testEmpty() {
        XCTAssertEqual(TrackFilter.stats([]), .empty)
    }
}

final class RideDetectorTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func feed(_ d: inout RideDetector, kph: Double, from: Int, to: Int, connected: Bool = false, accuracy: Double = 10) -> [RideDetector.Event] {
        (from...to).compactMap { d.update(speedKph: kph, accuracy: accuracy, at: t0.addingTimeInterval(Double($0)), scooterConnected: connected) }
    }

    func testStartsAfter20SecondsOfMovement() {
        var d = RideDetector()
        XCTAssertEqual(feed(&d, kph: 20, from: 0, to: 19), [])
        XCTAssertEqual(feed(&d, kph: 20, from: 20, to: 20), [.start(t0)])
        XCTAssertTrue(d.isRiding)
    }

    func testFasterStartWhenScooterConnected() {
        var d = RideDetector()
        XCTAssertEqual(feed(&d, kph: 20, from: 0, to: 5, connected: true), [.start(t0)])
    }

    func testShortBurstIsNotARide() {
        var d = RideDetector()
        _ = feed(&d, kph: 20, from: 0, to: 10)
        _ = feed(&d, kph: 1, from: 11, to: 11)
        _ = feed(&d, kph: 20, from: 12, to: 25)
        XCTAssertFalse(d.isRiding)            // the 20 s restarted at 12
    }

    func testInaccurateFixesIgnored() {
        var d = RideDetector()
        XCTAssertEqual(feed(&d, kph: 60, from: 0, to: 40, accuracy: 100), [])
    }

    func testTrafficStopDoesNotEndRide() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 30)
        XCTAssertEqual(feed(&d, kph: 0, from: 31, to: 300), [])   // 4.5 min red light
        _ = feed(&d, kph: 30, from: 301, to: 302)
        XCTAssertEqual(d.state, .riding)
    }

    func testEndsAfterTenMinutesStoppedWithEndTimeWhenStopped() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 30, connected: true)
        _ = feed(&d, kph: 0, from: 100, to: 100, connected: true)
        XCTAssertNil(d.tick(at: t0.addingTimeInterval(650), scooterConnected: true))
        XCTAssertEqual(d.tick(at: t0.addingTimeInterval(700), scooterConnected: true), .end(t0.addingTimeInterval(100)))
        XCTAssertEqual(d.state, .idle)
    }

    func testEndsSoonerWhenScooterDisconnected() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 30, connected: true)
        _ = feed(&d, kph: 0, from: 100, to: 100, connected: true)
        XCTAssertNil(d.tick(at: t0.addingTimeInterval(120), scooterConnected: false))   // just went
        XCTAssertEqual(d.tick(at: t0.addingTimeInterval(185), scooterConnected: false), .end(t0.addingTimeInterval(100)))
    }

    /// The reported bug: ignition off, then walking indoors at 4-5 km/h with poor GPS.
    func testWalkingAwayAfterIgnitionOffEndsAtDisconnect() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 300, connected: true)
        XCTAssertEqual(feed(&d, kph: 5, from: 301, to: 360, connected: false), [])        // grace period
        XCTAssertEqual(feed(&d, kph: 5, from: 361, to: 361, connected: false), [.end(t0.addingTimeInterval(301))])
        XCTAssertEqual(d.state, .idle)
    }

    func testIndoorsWithBadGpsStillEndsByTick() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 100, connected: true)
        _ = feed(&d, kph: 4, from: 101, to: 101, connected: false, accuracy: 120)
        XCTAssertEqual(d.tick(at: t0.addingTimeInterval(170), scooterConnected: false), .end(t0.addingTimeInterval(101)))
    }

    func testBriefBluetoothDropWhileRidingKeepsRide() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 100, connected: true)
        XCTAssertEqual(feed(&d, kph: 30, from: 101, to: 140, connected: false), [])
        XCTAssertEqual(feed(&d, kph: 30, from: 141, to: 400, connected: true), [])
        XCTAssertEqual(d.state, .riding)
    }

    func testRideWithoutScooterIgnoresBluetooth() {
        var d = RideDetector()
        _ = feed(&d, kph: 30, from: 0, to: 400)
        XCTAssertEqual(d.state, .riding)
    }

    func testManual() {
        var d = RideDetector()
        XCTAssertEqual(d.forceStart(at: t0), .start(t0))
        XCTAssertNil(d.forceStart(at: t0))
        XCTAssertEqual(d.forceEnd(at: t0.addingTimeInterval(9)), .end(t0.addingTimeInterval(9)))
        XCTAssertNil(d.forceEnd(at: t0))
    }
}

final class MileageTests: XCTestCase {
    let d = Date(timeIntervalSince1970: 1_800_000_000)

    func testFullToFull() {
        let r = Mileage.results([
            Refill(date: d, litres: 4, odometerKm: 10_000, isFullTank: true),
            Refill(date: d.addingTimeInterval(86400), litres: 5, odometerKm: 10_210, isFullTank: true),
        ])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].kmPerLitre, 42)
    }

    func testPartialRefillsAggregated() {
        let r = Mileage.results([
            Refill(date: d, litres: 5, odometerKm: 1000, isFullTank: true),
            Refill(date: d.addingTimeInterval(1), litres: 2, odometerKm: 1100, isFullTank: false),
            Refill(date: d.addingTimeInterval(2), litres: 3, odometerKm: 1250, isFullTank: true),
        ])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].distanceKm, 250)
        XCTAssertEqual(r[0].litres, 5)
        XCTAssertEqual(r[0].kmPerLitre, 50)
    }

    func testNoResultBeforeSecondFullTankAndOrderIndependent() {
        let a = Refill(date: d, litres: 2, odometerKm: 900, isFullTank: false)
        let b = Refill(date: d.addingTimeInterval(1), litres: 5, odometerKm: 1000, isFullTank: true)
        let c = Refill(date: d.addingTimeInterval(2), litres: 4, odometerKm: 1200, isFullTank: true)
        XCTAssertEqual(Mileage.results([a, b]), [])
        XCTAssertEqual(Mileage.results([c, a, b]).map(\.kmPerLitre), [50])
    }

    func testWeightedAverageAndCost() {
        let rs = [MileageResult(from: d, to: d, distanceKm: 100, litres: 2),
                  MileageResult(from: d, to: d, distanceKm: 300, litres: 8)]
        XCTAssertEqual(Mileage.average(rs), 40)
        XCTAssertNil(Mileage.average([]))
        XCTAssertEqual(Mileage.totalCost([Refill(date: d, litres: 1, odometerKm: 0, isFullTank: true, cost: Decimal(string: "180.50")!),
                                          Refill(date: d, litres: 1, odometerKm: 1, isFullTank: true, cost: 200)]),
                       Decimal(string: "380.50")!)
    }
}

final class ReportsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
        c.firstWeekday = 1
        return c
    }()

    func date(_ s: String) -> Date {
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: s)!
    }

    func testMidnightBelongsToTheNewDay() {
        let rides = [RideSummary(start: date("2026-12-09 23:59"), distanceKm: 5, durationSeconds: 600),
                     RideSummary(start: date("2026-12-10 00:00"), distanceKm: 7, durationSeconds: 900)]
        let today = Reports.make(.day, containing: date("2026-12-10 12:00"), rides: rides, calendar: cal)
        XCTAssertEqual(today.distanceKm, 7)
        XCTAssertEqual(today.trips, 1)
        XCTAssertEqual(today.buckets.count, 24)
        XCTAssertEqual(today.growth!, 0.4, accuracy: 0.0001)       // 7 vs 5 yesterday
    }

    func testWeekMonthYearBuckets() {
        let rides = [RideSummary(start: date("2026-12-07 08:00"), distanceKm: 10, durationSeconds: 1800, maxSpeedKph: 70),
                     RideSummary(start: date("2026-12-07 18:00"), distanceKm: 12, durationSeconds: 1800),
                     RideSummary(start: date("2026-12-09 09:00"), distanceKm: 3, durationSeconds: 600)]
        let week = Reports.make(.week, containing: date("2026-12-10 10:00"), rides: rides, calendar: cal)
        XCTAssertEqual(week.buckets.count, 7)
        XCTAssertEqual(week.distanceKm, 25)
        XCTAssertEqual(week.ridingDays, 2)
        XCTAssertEqual(week.longestRideKm, 12)
        XCTAssertEqual(week.maxSpeedKph, 70)
        XCTAssertEqual(week.mostActiveWeekday, 2)                   // Monday
        XCTAssertEqual(week.averageTripKm, 25.0 / 3, accuracy: 0.001)
        XCTAssertNil(week.growth)
        XCTAssertEqual(week.fuelLitres(kmPerLitre: 50)!, 0.5, accuracy: 0.0001)
        XCTAssertNil(week.fuelLitres(kmPerLitre: nil))

        XCTAssertEqual(Reports.make(.month, containing: date("2026-12-10 10:00"), rides: rides, calendar: cal).buckets.count, 31)
        let year = Reports.make(.year, containing: date("2026-12-10 10:00"), rides: rides, calendar: cal)
        XCTAssertEqual(year.buckets.count, 12)
        XCTAssertEqual(year.buckets[11].distanceKm, 25)
    }
}

final class MaintenanceTests: XCTestCase {
    let cal = Calendar(identifier: .gregorian)
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testKmBased() {
        let ok = ServiceSchedule.status(kind: .engineOil, lastDate: start, lastOdometerKm: 1000, currentOdometerKm: 2000, now: start, calendar: cal)
        XCTAssertEqual(ok.level, .ok)
        XCTAssertEqual(ok.kmLeft, 2000)
        XCTAssertEqual(ServiceSchedule.status(kind: .engineOil, lastDate: start, lastOdometerKm: 1000, currentOdometerKm: 3800, now: start, calendar: cal).level, .dueSoon)
        XCTAssertEqual(ServiceSchedule.status(kind: .engineOil, lastDate: start, lastOdometerKm: 1000, currentOdometerKm: 4100, now: start, calendar: cal).level, .overdue)
    }

    func testDateBased() {
        let later = cal.date(byAdding: .month, value: 13, to: start)!
        XCTAssertEqual(ServiceSchedule.status(kind: .insurance, lastDate: start, lastOdometerKm: nil, currentOdometerKm: nil, now: later, calendar: cal).level, .overdue)
        let soon = cal.date(byAdding: .day, value: -7, to: cal.date(byAdding: .month, value: 12, to: start)!)!
        let s = ServiceSchedule.status(kind: .insurance, lastDate: start, lastOdometerKm: nil, currentOdometerKm: nil, now: soon, calendar: cal)
        XCTAssertEqual(s.level, .dueSoon)
        XCTAssertEqual(s.daysLeft, 7)
    }

    func testUnknownWithoutHistoryOrInterval() {
        XCTAssertEqual(ServiceSchedule.status(kind: .tyres, lastDate: nil, lastOdometerKm: nil, currentOdometerKm: 100).level, .unknown)
        XCTAssertEqual(ServiceSchedule.status(kind: .repair, lastDate: start, lastOdometerKm: 1, currentOdometerKm: 100).level, .unknown)
    }
}

final class FormatTests: XCTestCase {
    func testFormats() {
        XCTAssertEqual(Format.distance(meters: 356), "350 m")
        XCTAssertEqual(Format.distance(meters: 1234), "1.2 km")
        XCTAssertEqual(Format.duration(seconds: 45 * 60), "45 min")
        XCTAssertEqual(Format.duration(seconds: 65 * 60), "1 h 05 min")
        XCTAssertEqual(Format.growth(0.25), "+25 %")
        XCTAssertEqual(Format.growth(-0.08), "−8 %")
        XCTAssertEqual(Format.money(Decimal(string: "180.50")!), "Rs 180.50")
        XCTAssertEqual(Format.money(200), "Rs 200")
    }
}
