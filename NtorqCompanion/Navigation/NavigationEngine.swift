import CoreLocation
import Foundation
import MapKit
import NtorqProtocol
import RideCore
import UIKit

/// Turn-by-turn navigation with Apple Maps routing, feeding each step to the dashboard.
///
/// iOS does not let apps read Google Maps' directions, so the route is computed here.
/// Google Maps can still run alongside for voice (see `openInGoogleMaps`).
final class NavigationEngine: ObservableObject {

    struct StepInfo: Equatable {
        var instruction: String
        var arrow: Arrow
        var distanceMeters: Int
        var next: String?
        var remainingMeters: Int
        var etaMinutes: Int
    }

    @Published var query = ""
    @Published private(set) var results: [Place] = []
    @Published private(set) var searching = false
    @Published private(set) var destination: MKMapItem?
    @Published private(set) var route: RoutePlan? {
        didSet { routeLine = route?.polyline }
    }
    /// Cached line of `route` (drawn on the map, used for the off-route check).
    @Published private(set) var routeLine: MKPolyline?
    @Published private(set) var isNavigating = false
    @Published private(set) var current: StepInfo?
    @Published private(set) var status: String?

    /// Spoken directions (in the app, so Google Maps isn't needed for voice).
    @Published var voiceOn = UserDefaults.standard.object(forKey: "voiceGuidance") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(voiceOn, forKey: "voiceGuidance")
            if !voiceOn { voice.stop() }
        }
    }
    private let voice = VoiceGuide()
    private var prompter = VoicePrompter()

    /// Called with each dashboard update; nil means stop showing.
    var onDashboard: ((ScooterLink.DashboardMessage?) -> Void)?

    /// Off the route by more than this (metres) triggers a reroute.
    static let offRouteMeters = 60.0
    /// A manoeuvre counts as done within this distance (metres).
    static let reachedMeters = 20.0

    private let location: LocationHub
    private var stepIndex = 0
    private var lastLocation: CLLocation?
    private var lastReroute = Date.distantPast
    @Published private(set) var routing = false
    private var arrived = false
    /// Bumped on every start so a stale "stop after arriving" timer can't end a new trip.
    private var trip = 0

    init(location: LocationHub) {
        self.location = location
    }

    // MARK: - Search

    func requestLocation() {
        location.requestOnce { [weak self] in self?.lastLocation = $0 }
    }

    func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if GoogleMapsLink.firstURL(in: text) != nil { return useGoogleMaps(text) }
        searching = true
        status = nil
        PlaceSearch.run(text, near: (lastLocation ?? location.last)?.coordinate) { [weak self] outcome in
            guard let self else { return }
            self.searching = false
            self.results = outcome.places
            if outcome.places.isEmpty {
                self.status = (["No places found."] + outcome.problems).joined(separator: " ")
            } else if !outcome.problems.isEmpty {
                self.status = outcome.problems.joined(separator: " ")
            }
        }
    }

    /// A place shared from Google Maps (Share → Copy, then paste here): navigate to its exact pin.
    /// Short links are opened first to find the full address with coordinates.
    func useGoogleMaps(_ shared: String) {
        guard let url = GoogleMapsLink.firstURL(in: shared) else {
            status = "That isn't a Google Maps link. In Google Maps tap the place, then Share → Copy."
            return
        }
        let sharedName = GoogleMapsLink.sharedName(in: shared)
        searching = true
        status = nil
        results = []
        resolve(url) { [weak self] longURL in
            guard let self else { return }
            self.searching = false
            let place = GoogleMapsLink.parse(longURL)
            let name = sharedName ?? place.name
            if let lat = place.latitude, let lon = place.longitude {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
                item.name = name ?? "Google Maps place"
                self.query = item.name ?? ""
                self.destination = item
                self.calculateRoute()
            } else if let name {
                // Some links carry only a name; search for it instead.
                self.query = name
                self.search()
            } else {
                self.status = "Couldn't read a location from that link. Try sharing the place again from Google Maps."
            }
        }
    }

    /// Follows maps.app.goo.gl redirects to the full Google Maps URL.
    private func resolve(_ url: URL, completion: @escaping (URL) -> Void) {
        guard GoogleMapsLink.needsResolving(url) else { return completion(url) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { _, response, _ in
            let final = response?.url ?? url
            DispatchQueue.main.async { completion(final) }
        }.resume()
    }

    func choose(_ place: Place) {
        destination = place.item
        results = []
        calculateRoute()
    }

    func retryRoute() {
        status = nil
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
        guard let origin = (lastLocation ?? location.last)?.coordinate else {
            status = "Waiting for your location…"
            location.requestOnce { [weak self] loc in
                self?.lastLocation = loc
                self?.calculateRoute()
            }
            return
        }
        routing = true
        status = "Finding route…"
        RouteService.plan(from: origin, to: destination) { [weak self] result in
            guard let self else { return }
            self.routing = false
            switch result {
            case .success(let plan):
                self.route = plan
                self.prompter = VoicePrompter()
                self.stepIndex = plan.steps.firstIndex { $0.distance > 0 } ?? 0
                self.status = nil
                if self.isNavigating, let loc = self.lastLocation { self.update(with: loc) }
            case .failure(let error):
                self.status = "No route found. \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Navigation

    func start() {
        guard route != nil else { return }
        isNavigating = true
        arrived = false
        trip += 1
        prompter = VoicePrompter()
        location.start(.navigation, accuracy: kCLLocationAccuracyBestForNavigation, background: true) { [weak self] loc in
            guard loc.horizontalAccuracy < 100 else { return }
            self?.lastLocation = loc
            self?.update(with: loc)
        }
        if let loc = lastLocation ?? location.last { update(with: loc) }
    }

    func stop() {
        guard isNavigating else { return }
        isNavigating = false
        current = nil
        voice.stop()
        location.stop(.navigation)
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
        guard isNavigating, let route, let line = routeLine else { return }
        let steps = route.steps
        let here = MKMapPoint(location.coordinate)

        // Off the route: reroute (at most every 20 s, and only on a decent fix).
        if location.horizontalAccuracy < 30,
           Self.distance(from: here, to: line) > Self.offRouteMeters,
           Date().timeIntervalSince(lastReroute) > 20 {
            lastReroute = Date()
            status = "Rerouting…"
            onDashboard?(message(action: "REROUTING", street: "", arrow: .straight, distance: 0))
            speak("Rerouting")
            calculateRoute()
            return
        }

        // Advance past manoeuvre points we have reached.
        while stepIndex < steps.count, distanceToStart(of: steps[stepIndex], from: here) < Self.reachedMeters {
            stepIndex += 1
        }
        guard stepIndex < steps.count else {
            guard !arrived else { return }
            arrived = true
            current = StepInfo(instruction: "You have arrived", arrow: .destination, distanceMeters: 0,
                               next: nil, remainingMeters: 0, etaMinutes: 0)
            onDashboard?(message(action: "ARRIVED", street: "", arrow: .destination, distance: 0))
            speak("You have arrived")
            let thisTrip = trip
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                guard let self, self.trip == thisTrip, self.arrived else { return }
                self.stop()
            }
            return
        }

        let step = steps[stepIndex]
        let toStep = Int(distanceToStart(of: step, from: here))
        // Step i's distance runs from its manoeuvre to the next one.
        let remaining = toStep + Int(steps[stepIndex...].reduce(0) { $0 + $1.distance })
        let eta = route.distance > 0 ? Int(route.expectedTravelTime * Double(remaining) / route.distance / 60) : 0
        let next = stepIndex + 1 < steps.count ? steps[stepIndex + 1].instruction : nil

        let arrow = Maneuver.arrow(for: step.instruction)
        // "2ND LEFT", "THEN RIGHT" (alternating every 3 s), "NOW LEFT".
        let cue = TurnCue(instruction: step.instruction, roadsBefore: step.roadsBefore,
                          next: next, gapToNext: step.distance)
        current = StepInfo(instruction: cue.phrase, arrow: arrow,
                           distanceMeters: toStep, next: next, remainingMeters: remaining, etaMinutes: eta)
        status = nil
        let alternate = Int(Date().timeIntervalSince1970 / 3) % 2 == 1
        var msg = message(action: cue.line1(distance: toStep, alternate: alternate),
                          street: Maneuver.street(for: step.instruction),
                          arrow: arrow, distance: toStep)
        msg.remainingMeters = remaining
        msg.etaMinutes = eta
        onDashboard?(msg)
        if let sentence = prompter.update(stepIndex: stepIndex, instruction: cue.spoken, distance: Double(toStep)) {
            speak(sentence)
        }
    }

    private func speak(_ text: String) {
        if voiceOn { voice.say(text) }
    }

    private func message(action: String, street: String, arrow: Arrow, distance: Int) -> ScooterLink.DashboardMessage {
        ScooterLink.DashboardMessage(line1: action, line2: street, arrow: arrow,
                                     distanceMeters: max(0, distance), mode: .navigation)
    }

    private func distanceToStart(of step: RoutePlan.Step, from here: MKMapPoint) -> CLLocationDistance {
        here.distance(to: MKMapPoint(CLLocationCoordinate2D(latitude: step.latitude, longitude: step.longitude)))
    }

    /// Shortest distance from a point to the route line (to each segment, not just its corners:
    /// a straight road can have corners hundreds of metres apart).
    static func distance(from p: MKMapPoint, to line: MKPolyline) -> CLLocationDistance {
        let pts = line.points()
        guard line.pointCount > 1 else { return line.pointCount == 1 ? p.distance(to: pts[0]) : .greatestFiniteMagnitude }
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 0..<(line.pointCount - 1) {
            let a = pts[i], b = pts[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let len2 = dx * dx + dy * dy
            let t = len2 > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2)) : 0
            best = min(best, p.distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)))
        }
        return best
    }
}
