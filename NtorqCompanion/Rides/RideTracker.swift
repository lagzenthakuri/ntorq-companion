import CoreLocation
import Foundation
import RideCore
import SwiftData

/// Records rides automatically.
///
/// GPS runs while the scooter is connected (so rides start by themselves when you ride off),
/// while a ride is being recorded, and, if "detect without scooter" is on, for a few minutes
/// after iOS wakes the app on a significant move. `RideDetector` decides start and end.
final class RideTracker: ObservableObject {

    @Published private(set) var current: Ride?
    @Published private(set) var live: RideStats = .empty
    @Published private(set) var lastSaved: Ride?

    @Published var autoDetect = UserDefaults.standard.object(forKey: "autoRides") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoDetect, forKey: "autoRides"); updateGPS() }
    }
    @Published var detectWithoutScooter = UserDefaults.standard.bool(forKey: "ridesWithoutScooter") {
        didSet {
            UserDefaults.standard.set(detectWithoutScooter, forKey: "ridesWithoutScooter")
            location.setSignificantChangeWake(detectWithoutScooter)
            if detectWithoutScooter { location.requestAlways(); arm() } else { updateGPS() }
        }
    }

    /// Rides shorter than this are GPS noise or pushing the scooter around, and are dropped.
    static let minimumRideKm = 0.3
    /// How long GPS listens after a wake-up when no scooter is connected.
    static let armSeconds: TimeInterval = 300

    var onRideSaved: ((Ride) -> Void)?

    private let location: LocationHub
    private let context: ModelContext
    private var detector = RideDetector()
    private var points: [TrackPoint] = []
    /// Last minute of fixes before a ride is confirmed, so its start isn't lost.
    private var preRoll: [TrackPoint] = []
    private var scooterConnected = false
    private var armedUntil = Date.distantPast
    private var timer: Timer?
    private var listening = false

    var isRecording: Bool { current != nil }

    init(location: LocationHub, context: ModelContext) {
        self.location = location
        self.context = context
        location.passive = { [weak self] loc in self?.wake(loc) }
        if detectWithoutScooter {
            location.setSignificantChangeWake(true)
            armedUntil = Date().addingTimeInterval(Self.armSeconds)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
        recoverUnfinished()
        updateGPS()
    }

    // MARK: - Inputs

    func scooter(connected: Bool) {
        scooterConnected = connected
        if !connected {
            arm()
            // Ignition off ends the ride after a short grace period; check then even if
            // GPS has gone quiet (indoors) and the 30 s timer hasn't fired yet.
            let grace = detector.rules.disconnectGraceSeconds + 1
            DispatchQueue.main.asyncAfter(deadline: .now() + grace) { [weak self] in self?.tick() }
        }
        tick()
    }

    func startManually() {
        if let event = detector.forceStart(at: Date()) { handle(event, manual: true) }
    }

    func stopManually() {
        if let event = detector.forceEnd(at: Date()) { handle(event, manual: true) }
    }

    // MARK: - GPS

    private func arm() {
        armedUntil = Date().addingTimeInterval(Self.armSeconds)
        updateGPS()
    }

    private func wake(_ loc: CLLocation) {
        // A coarse significant-change fix arrived while GPS was off: listen properly for a while.
        if !listening, detectWithoutScooter, autoDetect { arm() }
    }

    private var shouldListen: Bool {
        if detector.isRiding || current != nil { return true }
        guard autoDetect else { return false }
        return scooterConnected || (detectWithoutScooter && Date() < armedUntil)
    }

    private func updateGPS() {
        let want = shouldListen
        guard want != listening else { return }
        listening = want
        if want {
            location.start(.rides, accuracy: kCLLocationAccuracyBest, background: true) { [weak self] in self?.fix($0) }
        } else {
            location.stop(.rides)
            preRoll.removeAll()
        }
    }

    private func fix(_ loc: CLLocation) {
        let p = TrackPoint(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                           time: loc.timestamp, speed: loc.speed, accuracy: loc.horizontalAccuracy)
        if current != nil {
            points.append(p)
            live = TrackFilter.stats(points)
            if points.count % 30 == 0 { persist(final: false) }
        } else {
            preRoll.append(p)
            preRoll.removeAll { p.time.timeIntervalSince($0.time) > 60 }
        }
        let kph = loc.speed >= 0 ? loc.speed * 3.6 : -1
        if let event = detector.update(speedKph: kph, accuracy: loc.horizontalAccuracy, at: loc.timestamp,
                                       scooterConnected: scooterConnected) {
            handle(event, manual: false)
        }
        if detector.isRiding { armedUntil = Date().addingTimeInterval(Self.armSeconds) }
    }

    private func tick() {
        if let event = detector.tick(at: Date(), scooterConnected: scooterConnected) { handle(event, manual: false) }
        updateGPS()
    }

    // MARK: - Recording

    private func handle(_ event: RideDetector.Event, manual: Bool) {
        switch event {
        case .start(let time):
            let ride = Ride(startedAt: time, source: manual ? .manual : .automatic)
            points = preRoll.filter { $0.time >= time }
            preRoll.removeAll()
            context.insert(ride)
            current = ride
            live = TrackFilter.stats(points)
            persist(final: false)
            updateGPS()
        case .end(let time):
            points.removeAll { $0.time > time }
            persist(final: true, endedAt: time)
            points.removeAll()
            live = .empty
            updateGPS()
        }
    }

    private func persist(final: Bool, endedAt: Date? = nil) {
        guard let ride = current else { return }
        ride.apply(points)
        if final {
            ride.endedAt = endedAt ?? Date()
            if ride.source == .manual { ride.durationSeconds = ride.endedAt!.timeIntervalSince(ride.startedAt) }
            current = nil
            if ride.distanceKm < Self.minimumRideKm {
                context.delete(ride)
            } else {
                lastSaved = ride
                onRideSaved?(ride)
            }
        }
        try? context.save()
    }

    /// The app was killed mid-ride: close that ride with what was saved.
    private func recoverUnfinished() {
        let open = (try? context.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.endedAt == nil }))) ?? []
        for ride in open {
            let pts = ride.points
            ride.apply(pts)
            ride.endedAt = pts.last?.time ?? ride.startedAt
            if ride.distanceKm < Self.minimumRideKm { context.delete(ride) }
        }
        if !open.isEmpty { try? context.save() }
    }
}
