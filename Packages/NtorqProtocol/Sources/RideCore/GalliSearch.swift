import Foundation

/// A place found by Galli Maps (Nepal-focused search).
public struct GalliPlace: Equatable, Sendable {
    public var name: String
    /// "Ward 10, Kathmandu Metropolitan City, Kathmandu".
    public var area: String
    public var latitude: Double
    public var longitude: Double
    /// Metres from where the search was made, if Galli says.
    public var distance: Double?
}

/// Reads Galli Maps' `/search/currentLocation` response:
/// `{ success, message, data: { type: "FeatureCollection", features: [...] } }`.
/// Each feature's geometry can be a Point, a MultiLineString (a road) or a MultiPolygon
/// (an area); a road or area is reduced to one point to navigate to.
///
/// The format is taken from the documented API as used by the open-source react-gallimaps
/// client; parsing is lenient so small differences don't break search.
public enum GalliSearch {

    public static let base = "https://route-init.gallimap.com/api/v1"

    public enum Failure: Error, Equatable {
        case api(String)
    }

    /// Request URL. The token is a query parameter, as the API requires; never log this URL.
    public static func url(query: String, latitude: Double, longitude: Double, token: String) -> URL? {
        var c = URLComponents(string: base + "/search/currentLocation")
        c?.queryItems = [
            URLQueryItem(name: "accessToken", value: token),
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "currentLat", value: String(format: "%.6f", latitude)),
            URLQueryItem(name: "currentLng", value: String(format: "%.6f", longitude)),
        ]
        return c?.url
    }

    public static func parse(_ data: Data) throws -> [GalliPlace] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.api("Unexpected reply")
        }
        if let ok = root["success"] as? Bool, !ok {
            throw Failure.api(root["message"] as? String ?? "Search failed")
        }
        let collection = root["data"] as? [String: Any] ?? root
        let features = collection["features"] as? [[String: Any]] ?? []
        return features.compactMap(place)
    }

    static func place(_ feature: [String: Any]) -> GalliPlace? {
        let props = feature["properties"] as? [String: Any] ?? [:]
        guard let geometry = feature["geometry"] as? [String: Any],
              let point = representativePoint(geometry["coordinates"]) else { return nil }
        let name = (props["searchedItem"] as? String ?? props["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let ward = text(props["ward"]).map { "Ward \($0)" }
        let area = [ward, text(props["municipality"]), text(props["district"])]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        let distance = (props["distance"] as? Double) ?? (props["distance"] as? String).flatMap(Double.init)
        return GalliPlace(name: name, area: area, latitude: point.lat, longitude: point.lon, distance: distance)
    }

    /// A point for any GeoJSON coordinate nesting ([lon, lat] at the bottom): the middle
    /// vertex of a road, the average of an area's outline.
    static func representativePoint(_ coordinates: Any?) -> (lat: Double, lon: Double)? {
        var pairs: [(Double, Double)] = []
        func collect(_ v: Any?) {
            guard let arr = v as? [Any] else { return }
            if arr.count >= 2, let lon = number(arr[0]), let lat = number(arr[1]) {
                pairs.append((lat, lon))
            } else {
                arr.forEach(collect)
            }
        }
        collect(coordinates)
        guard !pairs.isEmpty else { return nil }
        guard pairs.count > 1 else { return (pairs[0].0, pairs[0].1) }
        if case let first = pairs[0], case let last = pairs[pairs.count - 1], first == last {
            // Closed outline (area): its average point.
            let ring = pairs.dropLast()
            return (ring.map(\.0).reduce(0, +) / Double(ring.count), ring.map(\.1).reduce(0, +) / Double(ring.count))
        }
        let mid = pairs[pairs.count / 2]      // road: a point that is actually on it
        return (mid.0, mid.1)
    }

    private static func number(_ v: Any) -> Double? {
        (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? NSNumber)?.doubleValue
    }

    private static func text(_ v: Any?) -> String? {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespaces).isEmpty ? nil : s }
        if let n = v as? Int { return String(n) }
        return nil
    }
}
