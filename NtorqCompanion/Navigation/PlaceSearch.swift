import CoreLocation
import Foundation
import MapKit
import RideCore

/// One search result, from Galli Maps or Apple Maps.
struct Place: Identifiable {
    enum Source: String { case galli = "Galli Maps", apple = "Apple Maps" }

    let id = UUID()
    let name: String
    let subtitle: String
    let source: Source
    let item: MKMapItem

    var coordinate: CLLocationCoordinate2D { item.placemark.coordinate }
}

/// Searches Galli Maps (when the user added a token) and Apple Maps at the same time.
/// Galli knows Nepal's places far better, so its results come first.
enum PlaceSearch {
    static let tokenKey = "galliToken"
    /// Used when the phone's location isn't known yet.
    static let kathmandu = CLLocationCoordinate2D(latitude: 27.7172, longitude: 85.3240)

    static var hasGalliToken: Bool { Keychain.get(tokenKey) != nil }

    struct Outcome {
        var places: [Place]
        /// Why a source failed, for the status line (never contains the token).
        var problems: [String]
    }

    static func run(_ query: String, near: CLLocationCoordinate2D?, completion: @escaping (Outcome) -> Void) {
        let group = DispatchGroup()
        var galli: [Place] = [], apple: [Place] = [], problems: [String] = []
        let center = near ?? kathmandu

        if let token = Keychain.get(tokenKey) {
            group.enter()
            searchGalli(query, near: center, token: token) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let p): galli = p
                    case .failure(let e): problems.append("Galli Maps: \(describe(e))")
                    }
                    group.leave()
                }
            }
        }

        group.enter()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        MKLocalSearch(request: request).start { response, error in
            apple = (response?.mapItems ?? []).map { item in
                Place(name: item.name ?? "Place", subtitle: item.placemark.title ?? "", source: .apple, item: item)
            }
            if apple.isEmpty, let error { problems.append("Apple Maps: \(error.localizedDescription)") }
            group.leave()
        }

        group.notify(queue: .main) {
            completion(Outcome(places: merge(galli, apple), problems: problems))
        }
    }

    /// Galli first; an Apple result is dropped when Galli already has the same name within 150 m.
    static func merge(_ galli: [Place], _ apple: [Place]) -> [Place] {
        let extra = apple.filter { a in
            !galli.contains { g in
                g.name.caseInsensitiveCompare(a.name) == .orderedSame
                    && CLLocation(latitude: g.coordinate.latitude, longitude: g.coordinate.longitude)
                        .distance(from: CLLocation(latitude: a.coordinate.latitude, longitude: a.coordinate.longitude)) < 150
            }
        }
        return galli + extra
    }

    private static func searchGalli(_ query: String, near: CLLocationCoordinate2D, token: String,
                                    completion: @escaping (Result<[Place], Error>) -> Void) {
        guard let url = GalliSearch.url(query: query, latitude: near.latitude, longitude: near.longitude, token: token) else {
            return completion(.failure(URLError(.badURL)))
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error { return completion(.failure(error)) }
            if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                return completion(.failure(GalliSearch.Failure.api("token not accepted")))
            }
            guard let data else { return completion(.failure(URLError(.zeroByteResource))) }
            completion(Result {
                try GalliSearch.parse(data).prefix(15).map { p in
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: p.latitude, longitude: p.longitude)))
                    item.name = p.name
                    return Place(name: p.name, subtitle: p.area, source: .galli, item: item)
                }
            })
        }
        .resume()
    }

    /// Error text without the request URL (which holds the token).
    private static func describe(_ error: Error) -> String {
        if case GalliSearch.Failure.api(let message) = error { return message }
        if let e = error as? URLError { return "network error (\(e.code.rawValue))" }
        return "unexpected reply"
    }
}
