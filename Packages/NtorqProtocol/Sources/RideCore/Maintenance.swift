import Foundation

/// Service items with default intervals for a 125 cc scooter. These are reminders, not
/// TVS's official schedule: the owner's manual wins, and every interval can be overridden.
public enum MaintenanceKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case generalService = "General service"
    case engineOil = "Engine oil"
    case airFilter = "Air filter"
    case sparkPlug = "Spark plug"
    case battery = "Battery"
    case tyres = "Tyres"
    case brakes = "Brake inspection"
    case insurance = "Insurance renewal"
    case tax = "Tax renewal"
    case repair = "Repair"

    public var id: String { rawValue }

    /// (km, months); nil = not based on that.
    public var defaultInterval: (km: Double?, months: Int?) {
        switch self {
        case .generalService: return (3000, 6)
        case .engineOil: return (3000, 6)
        case .airFilter: return (12000, nil)
        case .sparkPlug: return (12000, nil)
        case .battery: return (nil, 24)
        case .tyres: return (20000, nil)
        case .brakes: return (6000, 6)
        case .insurance: return (nil, 12)
        case .tax: return (nil, 12)
        case .repair: return (nil, nil)
        }
    }

    public var symbol: String {
        switch self {
        case .generalService: return "wrench.and.screwdriver.fill"
        case .engineOil: return "drop.fill"
        case .airFilter: return "wind"
        case .sparkPlug: return "bolt.fill"
        case .battery: return "minus.plus.batteryblock.fill"
        case .tyres: return "circle.circle"
        case .brakes: return "exclamationmark.octagon"
        case .insurance: return "checkmark.shield.fill"
        case .tax: return "doc.text.fill"
        case .repair: return "hammer.fill"
        }
    }
}

public struct ServiceStatus: Equatable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case unknown, ok, dueSoon, overdue
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }
    public var level: Level
    public var dueDate: Date?
    public var dueOdometerKm: Double?
    public var kmLeft: Double?
    public var daysLeft: Int?
}

public enum ServiceSchedule {
    /// Due soon = within 300 km or 14 days.
    public static let soonKm = 300.0
    public static let soonDays = 14

    public static func status(kind: MaintenanceKind, lastDate: Date?, lastOdometerKm: Double?,
                              currentOdometerKm: Double?, now: Date = Date(),
                              calendar: Calendar = .current) -> ServiceStatus {
        let interval = kind.defaultInterval
        guard let lastDate, interval.km != nil || interval.months != nil else {
            return ServiceStatus(level: .unknown)
        }
        var level = ServiceStatus.Level.ok
        var dueDate: Date?, dueKm: Double?, kmLeft: Double?, daysLeft: Int?

        if let months = interval.months, let d = calendar.date(byAdding: .month, value: months, to: lastDate) {
            dueDate = d
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                               to: calendar.startOfDay(for: d)).day ?? 0
            daysLeft = days
            level = max(level, days < 0 ? .overdue : days <= soonDays ? .dueSoon : .ok)
        }
        if let km = interval.km, let lastOdo = lastOdometerKm {
            dueKm = lastOdo + km
            if let current = currentOdometerKm {
                let left = lastOdo + km - current
                kmLeft = left
                level = max(level, left < 0 ? .overdue : left <= soonKm ? .dueSoon : .ok)
            }
        }
        return ServiceStatus(level: level, dueDate: dueDate, dueOdometerKm: dueKm, kmLeft: kmLeft, daysLeft: daysLeft)
    }
}
