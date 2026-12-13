import Foundation

/// A rough mileage estimate from the dashboard fuel gauge, for riders who haven't logged two
/// full-tank refills yet (the exact method; see `Mileage`). It watches the six fuel bars drop
/// against the distance the dashboard reports, and works out how far the scooter went per bar.
///
/// It is deliberately labelled an estimate: the gauge is coarse (six steps for the whole tank),
/// a bar can flicker with the scooter's lean, and the litres-per-bar figure is approximate.
public enum FuelGauge {

    /// TVS Ntorq 125 usable tank, litres. Six bars share it.
    public static let tankLitres = 5.3
    public static let bars = 6
    public static var litresPerBar: Double { tankLitres / Double(bars) }

    /// One reading of the gauge: the distance the dashboard was showing and the bars then.
    public struct Sample: Codable, Equatable, Sendable {
        public var date: Date
        public var distanceKm: Double
        public var fuelBars: Int

        public init(date: Date, distanceKm: Double, fuelBars: Int) {
            self.date = date
            self.distanceKm = distanceKm
            self.fuelBars = fuelBars
        }
    }

    public struct Estimate: Equatable, Sendable {
        /// The headline figure.
        public var kmPerLitre: Double
        /// How far the scooter went while those bars drained.
        public var distanceKm: Double
        /// Litres those bars represent.
        public var litresUsed: Double
        /// How many bars that covers (more bars = a steadier estimate).
        public var barsUsed: Int

        public init(kmPerLitre: Double, distanceKm: Double, litresUsed: Double, barsUsed: Int) {
            self.kmPerLitre = kmPerLitre
            self.distanceKm = distanceKm
            self.litresUsed = litresUsed
            self.barsUsed = barsUsed
        }
    }

    /// Distance ridden divided by the petrol those drained bars stand for.
    ///
    /// Only drops are counted: a refill (bars going up) and the odometer/trip meter resetting
    /// are ignored, as is any interval too short (gauge flicker) or implausibly long.
    /// Needs at least `minBars` bars of real draining before it returns a figure.
    public static func estimate(_ raw: [Sample], minBars: Int = 2) -> Estimate? {
        // Collapse to the points where the level changed: the odometer at each of those points
        // marks where one bar level started and the next began.
        let sorted = raw.sorted { $0.date < $1.date }
        var points: [Sample] = []
        for s in sorted where points.last?.fuelBars != s.fuelBars { points.append(s) }
        guard points.count >= 2 else { return nil }

        var kmConsumed = 0.0
        var barsConsumed = 0
        for i in 1 ..< points.count {
            let dropped = points[i - 1].fuelBars - points[i].fuelBars
            let distance = points[i].distanceKm - points[i - 1].distanceKm
            guard dropped > 0, distance > 1, distance < 200 else { continue }
            kmConsumed += distance
            barsConsumed += dropped
        }
        guard barsConsumed >= minBars, kmConsumed > 0 else { return nil }

        let litres = Double(barsConsumed) * litresPerBar
        return Estimate(kmPerLitre: kmConsumed / litres, distanceKm: kmConsumed,
                        litresUsed: litres, barsUsed: barsConsumed)
    }
}
