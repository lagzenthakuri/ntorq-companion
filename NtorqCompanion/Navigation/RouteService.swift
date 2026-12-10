import CoreLocation
import Foundation
import MapKit
import RideCore

/// Finds a route: Apple Maps first, then OpenStreetMap routing where Apple has no directions
/// (Apple Maps currently has none in Nepal).
enum RouteService {

    /// Public OSRM server run by FOSSGIS on OpenStreetMap data. Fair use: one request per
    /// route or reroute, with an identifying User-Agent, as its usage policy asks.
    static let osmBase = "https://routing.openstreetmap.de/routed-car/route/v1/driving/"
    static let userAgent = "NtorqCompanion/1.0 (+https://github.com/lagzenthakuri/ntorq-companion)"

    enum Failure: LocalizedError {
        case none(apple: String, osm: String)
        var errorDescription: String? {
            switch self {
            case .none(let apple, let osm): return "Apple Maps: \(apple). OpenStreetMap: \(osm)."
            }
        }
    }

    static func plan(from origin: CLLocationCoordinate2D, to destination: MKMapItem,
                     completion: @escaping (Result<RoutePlan, Error>) -> Void) {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = destination
        request.transportType = .automobile
        MKDirections(request: request).calculate { response, error in
            if let route = response?.routes.first {
                return completion(.success(plan(from: route)))
            }
            let appleError = error?.localizedDescription ?? "no route"
            osm(from: origin, to: destination.placemark.coordinate) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let plan): completion(.success(plan))
                    case .failure(let e): completion(.failure(Failure.none(apple: appleError, osm: e.localizedDescription)))
                    }
                }
            }
        }
    }

    static func plan(from route: MKRoute) -> RoutePlan {
        let steps = route.steps.compactMap { s -> RoutePlan.Step? in
            guard !s.instructions.isEmpty, s.polyline.pointCount > 0 else { return nil }
            let c = s.polyline.points()[0].coordinate
            return RoutePlan.Step(instruction: s.instructions, latitude: c.latitude, longitude: c.longitude, distance: s.distance)
        }
        let pts = route.polyline.points()
        let coords = (0..<route.polyline.pointCount).map { i -> (latitude: Double, longitude: Double) in
            let c = pts[i].coordinate
            return (c.latitude, c.longitude)
        }
        return RoutePlan(steps: steps, coordinates: coords, distance: route.distance,
                         expectedTravelTime: route.expectedTravelTime, source: "Apple Maps")
    }

    static func osm(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D,
                    completion: @escaping (Result<RoutePlan, Error>) -> Void) {
        let path = String(format: "%.6f,%.6f;%.6f,%.6f", a.longitude, a.latitude, b.longitude, b.latitude)
        guard let url = URL(string: osmBase + path + "?overview=full&geometries=geojson&steps=true") else {
            return completion(.failure(URLError(.badURL)))
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error { return completion(.failure(error)) }
            guard let data else { return completion(.failure(URLError(.zeroByteResource))) }
            completion(Result { try OSMRoute.parse(data, latinize: Latinize.name) })
        }
        .resume()
    }
}

extension RoutePlan {
    /// The route line for drawing and for the off-route check.
    var polyline: MKPolyline {
        let coords = coordinates.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return MKPolyline(coordinates: coords, count: coords.count)
    }
}
