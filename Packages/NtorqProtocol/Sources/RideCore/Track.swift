import Foundation

/// One GPS fix. Speed in m/s (negative = unknown), accuracy in metres.
public struct TrackPoint: Equatable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var time: Date
    public var speed: Double
    public var accuracy: Double

    public init(latitude: Double, longitude: Double, time: Date, speed: Double = -1, accuracy: Double = 10) {
        self.latitude = latitude
        self.longitude = longitude
        self.time = time
        self.speed = speed
        self.accuracy = accuracy
    }

    /// Great-circle distance in metres.
    public func distance(to other: TrackPoint) -> Double {
        Geo.distance(latitude, longitude, other.latitude, other.longitude)
    }
}

public enum Geo {
    /// Haversine distance in metres.
    public static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

/// Summary of a recorded ride.
public struct RideStats: Equatable, Sendable {
    public var distanceKm: Double
    public var durationSeconds: Double
    public var movingSeconds: Double
    public var stationarySeconds: Double { max(0, durationSeconds - movingSeconds) }
    public var maxSpeedKph: Double
    /// Average over the time actually moving.
    public var averageSpeedKph: Double { movingSeconds > 0 ? distanceKm / (movingSeconds / 3600) : 0 }

    public static let empty = RideStats(distanceKm: 0, durationSeconds: 0, movingSeconds: 0, maxSpeedKph: 0)
}

public enum TrackFilter {
    /// Fixes worse than this are ignored (Kathmandu streets can be 50 m+ between buildings).
    public static let maxAccuracy = 50.0
    /// Faster than this between two fixes is a GPS jump, not riding.
    public static let maxPlausibleSpeed = 150.0 / 3.6
    /// Below this the scooter counts as standing still.
    public static let movingSpeed = 3.0 / 3.6

    /// Drops inaccurate fixes and impossible jumps.
    public static func clean(_ points: [TrackPoint]) -> [TrackPoint] {
        var out: [TrackPoint] = []
        for p in points where p.accuracy >= 0 && p.accuracy <= maxAccuracy {
            if let last = out.last {
                let dt = p.time.timeIntervalSince(last.time)
                guard dt > 0 else { continue }
                if last.distance(to: p) / dt > maxPlausibleSpeed { continue }
            }
            out.append(p)
        }
        return out
    }

    public static func stats(_ raw: [TrackPoint]) -> RideStats {
        let points = clean(raw)
        guard let first = points.first, let last = points.last else { return .empty }
        var distance = 0.0, moving = 0.0, maxSpeed = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            let d = a.distance(to: b)
            let dt = b.time.timeIntervalSince(a.time)
            let v = b.speed >= 0 ? b.speed : d / dt
            // Ignore GPS wander while standing still.
            if v >= movingSpeed {
                distance += d
                moving += dt
            }
            maxSpeed = max(maxSpeed, v)
        }
        return RideStats(distanceKm: distance / 1000, durationSeconds: last.time.timeIntervalSince(first.time),
                         movingSeconds: moving, maxSpeedKph: maxSpeed * 3.6)
    }
}
