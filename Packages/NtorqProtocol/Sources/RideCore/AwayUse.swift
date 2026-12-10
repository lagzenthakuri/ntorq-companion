import Foundation

/// What the scooter reported the last time the phone was connected.
public struct UsageSnapshot: Codable, Equatable, Sendable {
    public var time: Date
    /// The distance the dashboard sends (on the Race XP this matched the TRIP meter).
    public var distanceKm: Double
    public var fuelBars: Int
    /// Raw engine counter, kept for checking; not used to decide anything yet.
    public var engineCounter: Int?

    public init(time: Date, distanceKm: Double, fuelBars: Int, engineCounter: Int? = nil) {
        self.time = time
        self.distanceKm = distanceKm
        self.fuelBars = fuelBars
        self.engineCounter = engineCounter
    }
}

/// The result of comparing the scooter before and after the phone was away.
public struct AwayVerdict: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Ridden, and the phone didn't record it: someone else, most likely.
        case usedByOthers
        /// Ridden, but the phone recorded about that much riding itself: probably the owner.
        case probablyYou
    }

    public var kind: Kind
    public var from: Date
    public var to: Date
    /// Extra km on the dashboard; nil when the trip meter was reset (distance unknown).
    public var distanceKm: Double?
    public var tripReset: Bool
    public var fuelBarsUsed: Int
    /// How far the scooter is from where it was parked, when that is clear.
    public var movedMeters: Double?
    public var phoneRideKm: Double
    /// One line for an alert, e.g. "+14.2 km · fuel 4 → 3 bars · moved 2.1 km from where you parked".
    public var reasons: [String]
}

public enum AwayCheck {
    /// Less than this on the meter is rounding (it counts in 0.1 km), not riding.
    public static let minKm = 0.3
    /// A single fuel bar can flicker with the scooter's angle; two is a real drop.
    public static let minFuelBars = 2
    /// Found this far from the parking spot (beyond GPS error) means it was moved.
    public static let minMovedMeters = 150.0

    /// - Parameters:
    ///   - movedMeters: distance from the saved parking spot to where the phone reconnected.
    ///   - gpsErrorMeters: combined accuracy of both fixes; movement within it is ignored.
    ///   - phoneRideKm: rides the phone recorded itself between the two snapshots.
    public static func evaluate(before: UsageSnapshot, after: UsageSnapshot,
                                movedMeters: Double? = nil, gpsErrorMeters: Double = 0,
                                phoneRideKm: Double = 0) -> AwayVerdict? {
        let delta = after.distanceKm - before.distanceKm
        let tripReset = delta < -0.15
        let ridden = delta >= minKm
        let fuelUsed = max(0, before.fuelBars - after.fuelBars)
        let fuelDrop = fuelUsed >= minFuelBars
        let moved = movedMeters.flatMap { $0 - gpsErrorMeters >= minMovedMeters ? $0 : nil }

        guard ridden || tripReset || fuelDrop || moved != nil else { return nil }

        var reasons: [String] = []
        if ridden { reasons.append(String(format: "+%.1f km on the dashboard", delta)) }
        if tripReset { reasons.append("trip meter was reset") }
        if fuelUsed > 0 { reasons.append("fuel \(before.fuelBars) → \(after.fuelBars) bars") }
        if let m = moved { reasons.append(m >= 1000 ? String(format: "moved %.1f km from where you parked", m / 1000)
                                                    : "moved \(Int(m)) m from where you parked") }

        // The phone recorded at least ~80 % of the extra distance itself: that was the owner,
        // riding without the dashboard connected.
        let mine = ridden && phoneRideKm >= delta * 0.8
        return AwayVerdict(kind: mine ? .probablyYou : .usedByOthers, from: before.time, to: after.time,
                           distanceKm: ridden ? delta : nil, tripReset: tripReset, fuelBarsUsed: fuelUsed,
                           movedMeters: moved, phoneRideKm: phoneRideKm, reasons: reasons)
    }
}
