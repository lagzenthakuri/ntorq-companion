import Foundation

/// One petrol refill.
public struct Refill: Equatable, Sendable {
    public var date: Date
    public var litres: Double
    public var odometerKm: Double
    public var isFullTank: Bool
    public var cost: Decimal

    public init(date: Date, litres: Double, odometerKm: Double, isFullTank: Bool, cost: Decimal = 0) {
        self.date = date
        self.litres = litres
        self.odometerKm = odometerKm
        self.isFullTank = isFullTank
        self.cost = cost
    }
}

/// Actual mileage between two full-tank refills.
public struct MileageResult: Equatable, Sendable {
    public var from: Date
    public var to: Date
    public var distanceKm: Double
    public var litres: Double
    public var kmPerLitre: Double { litres > 0 ? distanceKm / litres : 0 }
}

/// Full-tank to full-tank method: the petrol bought after one full tank, up to and including
/// the next full tank, is what the scooter burned over that distance. Partial refills in
/// between are added in. A GPS distance is never used here.
public enum Mileage {

    public static func results(_ refills: [Refill]) -> [MileageResult] {
        let sorted = refills.sorted { ($0.odometerKm, $0.date) < ($1.odometerKm, $1.date) }
        var out: [MileageResult] = []
        var lastFull: Refill?
        var litresSince = 0.0
        for r in sorted {
            if let start = lastFull {
                litresSince += r.litres
                if r.isFullTank {
                    let distance = r.odometerKm - start.odometerKm
                    if distance > 0, litresSince > 0 {
                        out.append(MileageResult(from: start.date, to: r.date, distanceKm: distance, litres: litresSince))
                    }
                }
            }
            if r.isFullTank {
                lastFull = r
                litresSince = 0
            }
        }
        return out
    }

    /// Distance-weighted average over all full-tank intervals.
    public static func average(_ results: [MileageResult]) -> Double? {
        let km = results.reduce(0) { $0 + $1.distanceKm }
        let l = results.reduce(0) { $0 + $1.litres }
        return l > 0 ? km / l : nil
    }

    public static func totalCost(_ refills: [Refill]) -> Decimal {
        refills.reduce(Decimal(0)) { $0 + $1.cost }
    }
}
