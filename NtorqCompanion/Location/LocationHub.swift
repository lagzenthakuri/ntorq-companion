import CoreLocation
import Foundation

/// The app's single GPS source. Navigation, ride tracking and parking each register as a
/// user; GPS runs only while at least one user needs it, at the accuracy the most
/// demanding one asks for.
final class LocationHub: NSObject, ObservableObject {

    enum User: String { case navigation, rides, parking }

    struct Need: Equatable {
        var accuracy: CLLocationAccuracy
        var background: Bool
    }

    @Published private(set) var last: CLLocation?
    @Published private(set) var authorization: CLAuthorizationStatus
    @Published private(set) var lastError: String?

    private let manager = CLLocationManager()
    private var needs: [User: Need] = [:]
    private var listeners: [User: (CLLocation) -> Void] = [:]
    private var oneShot: [(CLLocation) -> Void] = []
    /// Sees every fix, including the coarse "significant change" wake-ups.
    var passive: ((CLLocation) -> Void)?

    override init() {
        authorization = .notDetermined
        super.init()
        authorization = manager.authorizationStatus
        manager.delegate = self
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    var hasBackgroundMode: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true
    }

    /// Every fix is passed to `listener` while `user` is registered.
    func start(_ user: User, accuracy: CLLocationAccuracy, background: Bool, listener: ((CLLocation) -> Void)? = nil) {
        needs[user] = Need(accuracy: accuracy, background: background)
        listeners[user] = listener
        askPermissionIfNeeded(always: background)
        apply()
    }

    func stop(_ user: User) {
        needs[user] = nil
        listeners[user] = nil
        apply()
    }

    /// One fix (cached if fresh), then GPS goes back to whatever the users need.
    func requestOnce(_ done: @escaping (CLLocation) -> Void) {
        if let l = last ?? manager.location, Date().timeIntervalSince(l.timestamp) < 30, l.horizontalAccuracy < 80 {
            return done(l)
        }
        askPermissionIfNeeded(always: false)
        oneShot.append(done)
        manager.requestLocation()
    }

    /// Needed for rides to be detected when the app is not open.
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    /// Wakes the app after a ~500 m move even when it is closed (for automatic rides).
    func setSignificantChangeWake(_ on: Bool) {
        guard CLLocationManager.significantLocationChangeMonitoringAvailable() else { return }
        if on { manager.startMonitoringSignificantLocationChanges() } else { manager.stopMonitoringSignificantLocationChanges() }
    }

    private func askPermissionIfNeeded(always: Bool) {
        switch manager.authorizationStatus {
        case .notDetermined:
            always ? manager.requestAlwaysAuthorization() : manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse where always:
            manager.requestAlwaysAuthorization()
        default:
            break
        }
    }

    private func apply() {
        guard !needs.isEmpty else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            return
        }
        manager.desiredAccuracy = needs.values.map(\.accuracy).min() ?? kCLLocationAccuracyBest
        if needs[.navigation] != nil { manager.activityType = .automotiveNavigation }
        let background = hasBackgroundMode && needs.values.contains { $0.background }
        manager.allowsBackgroundLocationUpdates = background
        manager.showsBackgroundLocationIndicator = background
        manager.startUpdatingLocation()
    }
}

extension LocationHub: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if !needs.isEmpty { apply() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations where loc.horizontalAccuracy >= 0 {
            last = loc
            listeners.values.forEach { $0(loc) }
            passive?(loc)
        }
        if let loc = last, !oneShot.isEmpty {
            let waiting = oneShot
            oneShot.removeAll()
            waiting.forEach { $0(loc) }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        lastError = error.localizedDescription
        oneShot.removeAll()
    }
}
