import Foundation

/// Reads a place out of what Google Maps' Share button gives you, e.g.
/// "Bhat-Bhateni Supermarket\nMaharajgunj, Kathmandu\nhttps://maps.app.goo.gl/AbC123".
/// Short links (maps.app.goo.gl, goo.gl/maps) have to be opened first; `needsResolving`
/// says so, and the opened (long) URL is then passed to `parse` again.
public enum GoogleMapsLink {

    public struct Place: Equatable, Sendable {
        public var name: String?
        public var latitude: Double?
        public var longitude: Double?
        public var hasCoordinate: Bool { latitude != nil && longitude != nil }
    }

    /// The first Google Maps URL in shared text.
    public static func firstURL(in text: String) -> URL? {
        for word in text.split(whereSeparator: { $0.isWhitespace }) {
            let w = word.trimmingCharacters(in: CharacterSet(charactersIn: "<>()\"'"))
            guard let url = URL(string: w), let host = url.host?.lowercased() else { continue }
            if isGoogleMaps(host: host, path: url.path) { return url }
        }
        return nil
    }

    public static func needsResolving(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host == "maps.app.goo.gl" || (host == "goo.gl" && url.path.hasPrefix("/maps"))
    }

    /// The place name from shared text: its first line, if that isn't the link itself.
    public static func sharedName(in text: String) -> String? {
        let first = text.split(separator: "\n").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !first.isEmpty, !first.contains("http") else { return nil }
        return first
    }

    /// Coordinates and name from a long Google Maps URL.
    public static func parse(_ url: URL) -> Place {
        let s = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        var place = Place()

        // /maps/place/<Name>/...
        if let r = s.range(of: "/place/") {
            let rest = s[r.upperBound...]
            let name = rest.prefix { $0 != "/" && $0 != "?" }.replacingOccurrences(of: "+", with: " ")
            if !name.isEmpty, pair(String(name)) == nil { place.name = name }
        }

        // The pin itself: !3d<lat>!4d<lon> (more exact than the @ map centre).
        if let lat = number(after: "!3d", in: s), let lon = number(after: "!4d", in: s) {
            place.latitude = lat; place.longitude = lon
            return place
        }
        // Query parameters that hold "lat,lon".
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        for key in ["q", "query", "destination", "daddr", "ll", "center"] {
            guard let value = items.first(where: { $0.name == key })?.value else { continue }
            if let (lat, lon) = pair(value) {
                place.latitude = lat; place.longitude = lon
                return place
            }
            if place.name == nil, key == "q" || key == "query" || key == "destination" || key == "daddr" {
                place.name = value.replacingOccurrences(of: "+", with: " ")
            }
        }
        // Map centre: /@lat,lon,17z
        if let r = s.range(of: "/@") {
            let rest = String(s[r.upperBound...].prefix { $0 != "/" && $0 != "?" })
            if let (lat, lon) = pair(rest) { place.latitude = lat; place.longitude = lon }
        }
        return place
    }

    // MARK: -

    private static func isGoogleMaps(host: String, path: String) -> Bool {
        if host == "maps.app.goo.gl" || host == "maps.google.com" || host.hasPrefix("maps.google.") { return true }
        if host == "goo.gl" { return path.hasPrefix("/maps") }
        if host.hasSuffix("google.com") || host.contains(".google.") || host.hasPrefix("google.") {
            return path.hasPrefix("/maps")
        }
        return false
    }

    /// "27.71,85.32" or "27.71, 85.32,17z" → valid (lat, lon).
    static func pair(_ text: String) -> (Double, Double)? {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              (-90...90).contains(lat), (-180...180).contains(lon), !(lat == 0 && lon == 0) else { return nil }
        return (lat, lon)
    }

    private static func number(after marker: String, in s: String) -> Double? {
        guard let r = s.range(of: marker, options: .backwards) else { return nil }
        let digits = s[r.upperBound...].prefix { $0.isNumber || $0 == "." || $0 == "-" }
        return Double(digits)
    }
}
