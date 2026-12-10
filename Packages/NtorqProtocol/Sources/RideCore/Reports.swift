import Foundation

public struct RideSummary: Equatable, Sendable {
    public var start: Date
    public var distanceKm: Double
    public var durationSeconds: Double
    public var maxSpeedKph: Double

    public init(start: Date, distanceKm: Double, durationSeconds: Double, maxSpeedKph: Double = 0) {
        self.start = start
        self.distanceKm = distanceKm
        self.durationSeconds = durationSeconds
        self.maxSpeedKph = maxSpeedKph
    }
}

public enum ReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "Day", week = "Week", month = "Month", year = "Year"
    public var id: String { rawValue }

    public var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    /// The chart's bar size inside this period.
    public var bucket: Calendar.Component {
        switch self {
        case .day: return .hour
        case .week, .month: return .day
        case .year: return .month
        }
    }
}

public struct ReportBucket: Equatable, Identifiable, Sendable {
    public var start: Date
    public var distanceKm: Double
    public var trips: Int
    public var id: Date { start }
}

public struct Report: Equatable, Sendable {
    public var period: ReportPeriod
    public var interval: DateInterval
    public var buckets: [ReportBucket]
    public var distanceKm: Double
    public var trips: Int
    public var durationSeconds: Double
    public var ridingDays: Int
    public var longestRideKm: Double
    public var maxSpeedKph: Double
    /// Change in distance vs. the previous period, e.g. 0.25 = +25 %. Nil if nothing before.
    public var growth: Double?
    /// Weekday (1 = Sunday … 7 = Saturday) with the most distance.
    public var mostActiveWeekday: Int?

    public var averageTripKm: Double { trips > 0 ? distanceKm / Double(trips) : 0 }
    public var averageSpeedKph: Double { durationSeconds > 0 ? distanceKm / (durationSeconds / 3600) : 0 }

    /// Litres used at a given mileage; nil without mileage data.
    public func fuelLitres(kmPerLitre: Double?) -> Double? {
        guard let k = kmPerLitre, k > 0 else { return nil }
        return distanceKm / k
    }
}

/// Reports are always computed from stored rides; nothing is stored twice.
/// A ride belongs to the day (week, …) it started in, in the user's calendar and time zone.
public enum Reports {

    public static func interval(_ period: ReportPeriod, containing date: Date, calendar: Calendar = .current) -> DateInterval {
        calendar.dateInterval(of: period.component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    public static func make(_ period: ReportPeriod, containing date: Date, rides: [RideSummary],
                            calendar: Calendar = .current) -> Report {
        let interval = interval(period, containing: date, calendar: calendar)
        let inPeriod = rides.filter { interval.contains($0.start) && $0.start < interval.end }

        var buckets: [ReportBucket] = []
        var cursor = interval.start
        while cursor < interval.end {
            guard let next = calendar.date(byAdding: period.bucket, value: 1, to: cursor) else { break }
            let rs = inPeriod.filter { $0.start >= cursor && $0.start < next }
            buckets.append(ReportBucket(start: cursor, distanceKm: rs.reduce(0) { $0 + $1.distanceKm }, trips: rs.count))
            cursor = next
        }

        let distance = inPeriod.reduce(0) { $0 + $1.distanceKm }
        let days = Set(inPeriod.map { calendar.startOfDay(for: $0.start) }).count

        var byWeekday: [Int: Double] = [:]
        for r in inPeriod { byWeekday[calendar.component(.weekday, from: r.start), default: 0] += r.distanceKm }

        let previousStart = calendar.date(byAdding: period.component, value: -1, to: interval.start) ?? interval.start
        let previous = Self.interval(period, containing: previousStart, calendar: calendar)
        let previousDistance = rides.filter { $0.start >= previous.start && $0.start < previous.end }
            .reduce(0) { $0 + $1.distanceKm }

        return Report(
            period: period, interval: interval, buckets: buckets,
            distanceKm: distance, trips: inPeriod.count,
            durationSeconds: inPeriod.reduce(0) { $0 + $1.durationSeconds },
            ridingDays: days,
            longestRideKm: inPeriod.map(\.distanceKm).max() ?? 0,
            maxSpeedKph: inPeriod.map(\.maxSpeedKph).max() ?? 0,
            growth: previousDistance > 0 ? (distance - previousDistance) / previousDistance : nil,
            mostActiveWeekday: byWeekday.max { $0.value < $1.value }?.key
        )
    }
}
