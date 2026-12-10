import UIKit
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

    /// Link dropped: save where the phone is now.
    func scooterDisconnected() {
        withScooter = false
        markHere()
    }

    /// Manual "Parked here".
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

    func walkThere() {
        guard let spot else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: spot.coordinate))
        item.name = "My scooter"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    /// Walking directions in Google Maps (the app if installed, otherwise the website).
    func walkThereInGoogleMaps() {
        guard let spot else { return }
        let c = "\(spot.latitude),\(spot.longitude)"
        let app = URL(string: "comgooglemaps://?daddr=\(c)&directionsmode=walking")!
        let web = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(c)&travelmode=walking")!
        UIApplication.shared.open(app, options: [:]) { ok in
            if !ok { UIApplication.shared.open(web) }
        }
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
