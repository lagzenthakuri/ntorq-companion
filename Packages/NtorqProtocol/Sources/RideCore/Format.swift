import Foundation

/// Shared text formatting so every screen says distances and times the same way.
public enum Format {
    /// "350 m" (rounded to 10 m) or "1.2 km".
    public static func distance(meters: Double) -> String {
        if meters >= 1000 { return String(format: "%.1f km", meters / 1000) }
        return "\(Int(max(0, meters)) / 10 * 10) m"
    }

    public static func km(_ km: Double) -> String {
        km >= 100 ? String(format: "%.0f km", km) : String(format: "%.1f km", km)
    }

    /// "45 min", "1 h 05 min".
    public static func duration(seconds: Double) -> String {
        let m = Int(seconds / 60)
        return m >= 60 ? String(format: "%d h %02d min", m / 60, m % 60) : "\(m) min"
    }

    /// "+12 %" / "−8 %".
    public static func growth(_ g: Double) -> String {
        let pct = Int((g * 100).rounded())
        return pct >= 0 ? "+\(pct) %" : "−\(-pct) %"
    }

    public static func money(_ amount: Decimal, currency: String = "Rs") -> String {
        let n = NSDecimalNumber(decimal: amount).doubleValue
        return "\(currency) " + String(format: n.rounded() == n ? "%.0f" : "%.2f", n)
    }
}
