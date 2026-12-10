import CoreLocation
import Foundation
import MapKit
import NtorqProtocol
import UIKit

/// Turn-by-turn navigation with Apple Maps routing, feeding each step to the dashboard.
///
/// iOS does not let apps read Google Maps' directions, so the route is computed here.
/// Google Maps can still run alongside for voice (see `openInGoogleMaps`).
final class NavigationEngine: NSObject, ObservableObject {

    struct StepInfo: Equatable {
        var instruction: String
        var arrow: Arrow
        var distanceMeters: Int
        var next: String?
        var remainingMeters: Int
        var etaMinutes: Int
    }

    @Published var query = ""
    @Published private(set) var results: [MKMapItem] = []
    @Published private(set) var searching = false
    @Published private(set) var destination: MKMapItem?
    @Published private(set) var route: MKRoute?
    @Published private(set) var isNavigating = false
    @Published private(set) var current: StepInfo?
    @Published private(set) var status: String?
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    /// Called with each dashboard update; nil means stop showing.
    var onDashboard: ((ScooterLink.DashboardMessage?) -> Void)?

    private let manager = CLLocationManager()
    private var stepIndex = 0
    private var lastLocation: CLLocation?
    private var lastReroute = Date.distantPast
    private var routing = false
    private var arrived = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
    }

    // MARK: - Search

    func requestLocation() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.requestLocation()
    }

    func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let loc = lastLocation ?? manager.location {
            request.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        searching = true
        status = nil
        MKLocalSearch(request: request).start { [weak self] response, error in
            guard let self else { return }
            self.searching = false
            self.results = response?.mapItems ?? []
            if self.results.isEmpty {
                self.status = "No places found\(error.map { " (\($0.localizedDescription))" } ?? "")."
            }
        }
    }

    func choose(_ item: MKMapItem) {
        destination = item
        results = []
        calculateRoute()
    }

    func clearDestination() {
        stop()
        destination = nil
        route = nil
        status = nil
    }

    // MARK: - Route

    private func calculateRoute() {
        guard let destination, !routing else { return }
        routing = true
        status = "Finding route…"
        let request = MKDirections.Request()
        request.source = MKMapItem.forCurrentLocation()
        request.destination = destination
        request.transportType = .automobile
        MKDirections(request: request).calculate { [weak self] response, error in
            guard let self else { return }
            self.routing = false
            guard let route = response?.routes.first else {
                self.status = "No route: \(error?.localizedDescription ?? "Apple Maps has no road data here")."
                return
            }
            self.route = route
            self.stepIndex = route.steps.firstIndex { $0.distance > 0 && !$0.instructions.isEmpty } ?? 0
            self.status = nil
            if self.isNavigating, let loc = self.lastLocation { self.update(with: loc) }
        }
    }

    // MARK: - Navigation

    func start() {
        guard route != nil else { return }
        isNavigating = true
        arrived = false
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") != nil {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        manager.startUpdatingLocation()
        if let loc = lastLocation ?? manager.location { update(with: loc) }
    }

    func stop() {
        guard isNavigating else { return }
        isNavigating = false
        current = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        onDashboard?(nil)
    }

    /// Opens Google Maps (or the website) with the same destination, for voice guidance.
    func openInGoogleMaps() {
        guard let c = destination?.placemark.coordinate else { return }
        let app = URL(string: "comgooglemaps://?daddr=\(c.latitude),\(c.longitude)&directionsmode=driving")!
        let web = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(c.latitude),\(c.longitude)&travelmode=driving")!
        UIApplication.shared.open(app, options: [:]) { ok in
            if !ok { UIApplication.shared.open(web) }
        }
    }

    private func update(with location: CLLocation) {
        guard isNavigating, let route else { return }
        let steps = route.steps
        let here = MKMapPoint(location.coordinate)

        // Off the route by more than 60 m: reroute (at most every 20 s).
        if distance(from: here, to: route.polyline) > 60, Date().timeIntervalSince(lastReroute) > 20 {
            lastReroute = Date()
            status = "Rerouting…"
            onDashboard?(message(action: "REROUTING", street: "", arrow: .straight, distance: 0, route: route))
            calculateRoute()
            return
        }

        // Advance past manoeuvre points we have reached.
        while stepIndex < steps.count, distanceToStart(of: steps[stepIndex], from: here) < 20 {
            stepIndex += 1
        }
        guard stepIndex < steps.count else {
            guard !arrived else { return }
            arrived = true
            current = StepInfo(instruction: "You have arrived", arrow: .destination, distanceMeters: 0,
                               next: nil, remainingMeters: 0, etaMinutes: 0)
            onDashboard?(message(action: "ARRIVED", street: "", arrow: .destination, distance: 0, route: route))
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.stop() }
            return
        }

        let step = steps[stepIndex]
        let toStep = Int(distanceToStart(of: step, from: here))
        let after = steps[(stepIndex)...].reduce(0) { $0 + $1.distance } - step.distance
        let remaining = toStep + Int(after + step.distance)
        let eta = route.distance > 0 ? Int(route.expectedTravelTime * Double(remaining) / route.distance / 60) : 0
        let next = stepIndex + 1 < steps.count ? steps[stepIndex + 1].instructions : nil

        current = StepInfo(instruction: step.instructions, arrow: Maneuver.arrow(for: step.instructions),
                           distanceMeters: toStep, next: next, remainingMeters: remaining, etaMinutes: eta)
        status = nil
        var msg = message(action: Maneuver.action(for: step.instructions),
                          street: Maneuver.street(for: step.instructions),
                          arrow: Maneuver.arrow(for: step.instructions), distance: toStep, route: route)
        msg.remainingMeters = remaining
        msg.etaMinutes = eta
        onDashboard?(msg)
    }

    private func message(action: String, street: String, arrow: Arrow, distance: Int, route: MKRoute) -> ScooterLink.DashboardMessage {
        ScooterLink.DashboardMessage(line1: action, line2: street, arrow: arrow,
                                     distanceMeters: max(0, distance), mode: .navigation)
    }

    /// The manoeuvre happens at the first point of the step's polyline.
    private func distanceToStart(of step: MKRoute.Step, from here: MKMapPoint) -> CLLocationDistance {
        guard step.polyline.pointCount > 0 else { return .greatestFiniteMagnitude }
        return here.distance(to: step.polyline.points()[0])
    }

    /// Distance from a point to the nearest vertex of the route (good enough at road scale).
    private func distance(from here: MKMapPoint, to line: MKPolyline) -> CLLocationDistance {
        let pts = line.points()
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 0..<line.pointCount { best = min(best, here.distance(to: pts[i])) }
        return best
    }
}

extension NavigationEngine: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 100 else { return }
        lastLocation = loc
        update(with: loc)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        status = "Location: \(error.localizedDescription)"
    }
}
