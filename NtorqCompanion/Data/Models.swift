import Foundation
import RideCore
import SwiftData

// Local-first storage (SwiftData). Everything stays on the phone; reports are computed
// from these records and never stored twice. Money is Decimal; dates are absolute
// instants (shown in the phone's time zone).

@Model
final class Ride {
    enum Source: String, Codable { case automatic, manual }

    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date?
    var distanceKm: Double = 0
    var durationSeconds: Double = 0
    var movingSeconds: Double = 0
    var maxSpeedKph: Double = 0
    var startLatitude: Double?
    var startLongitude: Double?
    var endLatitude: Double?
    var endLongitude: Double?
    var sourceRaw: String = Source.automatic.rawValue
    var note: String = ""
    /// GPS points, compact and kept apart from the ride row; deletable on their own.
    @Attribute(.externalStorage) var track: Data?

    init(startedAt: Date, source: Source) {
        self.startedAt = startedAt
        self.sourceRaw = source.rawValue
    }

    var source: Source { Source(rawValue: sourceRaw) ?? .automatic }
    var stationarySeconds: Double { max(0, durationSeconds - movingSeconds) }
    var averageSpeedKph: Double { movingSeconds > 0 ? distanceKm / (movingSeconds / 3600) : 0 }

    var points: [TrackPoint] {
        get { track.flatMap { try? JSONDecoder().decode([TrackPoint].self, from: $0) } ?? [] }
        set { track = try? JSONEncoder().encode(newValue) }
    }

    var summary: RideSummary {
        RideSummary(start: startedAt, distanceKm: distanceKm, durationSeconds: durationSeconds, maxSpeedKph: maxSpeedKph)
    }

    /// Recomputes the numbers from the stored points.
    func apply(_ points: [TrackPoint]) {
        self.points = points
        let s = TrackFilter.stats(points)
        distanceKm = s.distanceKm
        durationSeconds = s.durationSeconds
        movingSeconds = s.movingSeconds
        maxSpeedKph = s.maxSpeedKph
        let clean = TrackFilter.clean(points)
        startLatitude = clean.first?.latitude
        startLongitude = clean.first?.longitude
        endLatitude = clean.last?.latitude
        endLongitude = clean.last?.longitude
    }
}

@Model
final class FuelEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var litres: Double = 0
    var pricePerLitre: Decimal = 0
    var totalCost: Decimal = 0
    var odometerKm: Double = 0
    var isFullTank: Bool = true
    var note: String = ""

    init(date: Date, litres: Double, pricePerLitre: Decimal, totalCost: Decimal, odometerKm: Double, isFullTank: Bool) {
        self.date = date
        self.litres = litres
        self.pricePerLitre = pricePerLitre
        self.totalCost = totalCost
        self.odometerKm = odometerKm
        self.isFullTank = isFullTank
    }

    var refill: Refill {
        Refill(date: date, litres: litres, odometerKm: odometerKm, isFullTank: isFullTank, cost: totalCost)
    }
}

@Model
final class MaintenanceRecord {
    var id: UUID = UUID()
    var kindRaw: String = MaintenanceKind.generalService.rawValue
    var date: Date = Date()
    var odometerKm: Double?
    var cost: Decimal = 0
    var notes: String = ""

    init(kind: MaintenanceKind, date: Date, odometerKm: Double?, cost: Decimal, notes: String) {
        self.kindRaw = kind.rawValue
        self.date = date
        self.odometerKm = odometerKm
        self.cost = cost
        self.notes = notes
    }

    var kind: MaintenanceKind { MaintenanceKind(rawValue: kindRaw) ?? .repair }
}

@Model
final class Expense {
    enum Category: String, CaseIterable, Codable, Identifiable {
        case parking = "Parking", accessories = "Accessories", washing = "Washing", fine = "Fine", other = "Other"
        var id: String { rawValue }
    }

    var id: UUID = UUID()
    var date: Date = Date()
    var amount: Decimal = 0
    var categoryRaw: String = Category.other.rawValue
    var note: String = ""

    init(date: Date, amount: Decimal, category: Category, note: String) {
        self.date = date
        self.amount = amount
        self.categoryRaw = category.rawValue
        self.note = note
    }

    var category: Category { Category(rawValue: categoryRaw) ?? .other }
}

enum Store {
    static let schema = Schema([Ride.self, FuelEntry.self, MaintenanceRecord.self, Expense.self, AwayUse.self])

    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            // Never lose the app over storage: fall back to memory and say so in the log.
            print("Storage unavailable, using memory: \(error)")
            return try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
    }
}

/// Best estimate of the scooter's odometer: the highest reading the rider typed in
/// (fuel or service), plus GPS distance of rides recorded after it.
enum OdometerEstimate {
    static func km(fuel: [FuelEntry], service: [MaintenanceRecord], rides: [Ride]) -> Double? {
        let readings = fuel.map { ($0.date, $0.odometerKm) }
            + service.compactMap { r in r.odometerKm.map { (r.date, $0) } }
        guard let latest = readings.max(by: { $0.1 < $1.1 }) else { return nil }
        let since = rides.filter { $0.startedAt > latest.0 }.reduce(0) { $0 + $1.distanceKm }
        return latest.1 + since
    }
}

/// The scooter was used while the phone was away (see `UsageWatcher`).
@Model
final class AwayUse {
    var id: UUID = UUID()
    var from: Date = Date()
    var to: Date = Date()
    var distanceKm: Double?
    var tripReset: Bool = false
    var fuelBarsUsed: Int = 0
    var movedMeters: Double?
    var phoneRideKm: Double = 0
    var reasons: String = ""
    var probablyOwner: Bool = false
    /// The owner said "That was me": kept, but no longer counted as use by others.
    var confirmedMine: Bool = false
    var seen: Bool = false
    var parkedLatitude: Double?
    var parkedLongitude: Double?
    var foundLatitude: Double?
    var foundLongitude: Double?

    init(verdict: AwayVerdict) {
        from = verdict.from
        to = verdict.to
        distanceKm = verdict.distanceKm
        tripReset = verdict.tripReset
        fuelBarsUsed = verdict.fuelBarsUsed
        movedMeters = verdict.movedMeters
        phoneRideKm = verdict.phoneRideKm
        reasons = verdict.reasons.joined(separator: " · ")
        probablyOwner = verdict.kind == .probablyYou
        confirmedMine = probablyOwner
    }

    var byOthers: Bool { !confirmedMine }
}
