import CoreLocation
import Foundation
import MapKit
import UIKit

/// "Find my scooter": the scooter has no GPS of its own, so the app remembers where the
/// phone was when the Bluetooth link dropped (you walked away or switched off) and shows
/// that spot on a map with walking directions.
final class ParkingTracker: NSObject, ObservableObject {

    struct Spot: Codable, Hashable {
        var latitude: Double
        var longitude: Double
        var accuracy: Double
        var time: Date
        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    @Published private(set) var spot: Spot? = ParkingTracker.load()
    @Published private(set) var phone: CLLocation?
    @Published private(set) var withScooter = false

    private let manager = CLLocationManager()
    private var waitingForFix = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// Distance from the phone to the parked scooter, if both are known.
    var distanceMeters: Double? {
        guard let spot, let phone else { return nil }
        return phone.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude))
    }

    func startWatchingPhone() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    func stopWatchingPhone() {
        if !waitingForFix { manager.stopUpdatingLocation() }
    }

    func scooterConnected() {
        withScooter = true
    }

    /// Link dropped: save where the phone is now.
    func scooterDisconnected() {
        withScooter = false
        if let loc = manager.location, Date().timeIntervalSince(loc.timestamp) < 60, loc.horizontalAccuracy < 80 {
            save(loc)
        }
        waitingForFix = true
        manager.requestLocation()            // a fresher fix overwrites the quick one
    }

    /// Manual "I parked here".
    func markHere() {
        if let loc = phone ?? manager.location { save(loc) }
        waitingForFix = true
        manager.requestLocation()
    }

    func clear() {
        spot = nil
        UserDefaults.standard.removeObject(forKey: "parkedSpot")
    }

    func walkThere() {
        guard let spot else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: spot.coordinate))
        item.name = "My scooter"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    private func save(_ loc: CLLocation) {
        let s = Spot(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                     accuracy: loc.horizontalAccuracy, time: loc.timestamp)
        spot = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: "parkedSpot") }
    }

    private static func load() -> Spot? {
        UserDefaults.standard.data(forKey: "parkedSpot").flatMap { try? JSONDecoder().decode(Spot.self, from: $0) }
    }
}

extension ParkingTracker: CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0 else { return }
        phone = loc
        if waitingForFix, loc.horizontalAccuracy < 80 {
            waitingForFix = false
            if !withScooter { save(loc) }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        waitingForFix = false
    }
}
