import CoreLocation
import Foundation
import MapKit

/// "Find my scooter": the scooter has no GPS of its own, so the app remembers where the
/// phone was when the Bluetooth link dropped (ignition off, you walked away).
final class ParkingTracker: ObservableObject {

    struct Spot: Codable, Hashable {
        var latitude: Double
        var longitude: Double
        var accuracy: Double
        var time: Date
        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    @Published private(set) var spot: Spot? = ParkingTracker.load()
    @Published private(set) var withScooter = false

    private let location: LocationHub
    private static let key = "parkedSpot"

    init(location: LocationHub) {
        self.location = location
    }

    /// Distance from the phone to the parked scooter, if both are known.
    var distanceMeters: Double? {
        guard let spot, let phone = location.last else { return nil }
        return phone.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude))
    }

    /// Keeps the phone's position fresh while the map is on screen.
    func startWatchingPhone() {
        location.start(.parking, accuracy: kCLLocationAccuracyNearestTenMeters, background: false)
    }

    func stopWatchingPhone() {
        location.stop(.parking)
    }

    func scooterConnected() {
        withScooter = true
    }

    /// Link dropped (ignition off, walked away): save where the scooter was left.
    func scooterDisconnected() {
        withScooter = false
        // GPS was running at best accuracy for the ride that just ended, so the freshest fix
        // is almost always the parking spot. Trust a recent fix even if it is a little coarse,
        // rather than silently keeping the old pin when a brand-new fix isn't pinpoint.
        if let recent = location.last, recent.horizontalAccuracy >= 0,
           Date().timeIntervalSince(recent.timestamp) < 90 {
            save(recent)
            return
        }
        location.requestOnce { [weak self] loc in
            guard loc.horizontalAccuracy < 200 else { return }
            self?.save(loc)
        }
    }

    /// Manual "Parked here": the rider is standing by the scooter, so insist on a good fix.
    func markHere() {
        location.requestOnce { [weak self] loc in
            guard loc.horizontalAccuracy < 100 else { return }
            self?.save(loc)
        }
    }

    func clear() {
        spot = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    /// Walking directions to the scooter in the chosen maps app.
    func walkThere() {
        guard let spot else { return }
        MapsApp.current.directions(to: spot.coordinate, name: "My scooter", walking: true)
    }

    private func save(_ loc: CLLocation) {
        let s = Spot(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                     accuracy: loc.horizontalAccuracy, time: loc.timestamp)
        spot = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private static func load() -> Spot? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Spot.self, from: $0) }
    }
}
