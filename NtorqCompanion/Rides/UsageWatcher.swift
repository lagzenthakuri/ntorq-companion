import Combine
import CoreLocation
import Foundation
import NtorqProtocol
import RideCore
import SwiftData

/// Notices when the scooter was used while the phone was away.
///
/// While connected it keeps the latest dashboard readings (saved to disk, so it survives the
/// app being closed). When the phone reconnects it compares the first fresh readings with the
/// saved ones, checks whether the scooter is where it was parked, subtracts rides the phone
/// recorded itself, and logs an `AwayUse` if anything changed.
final class UsageWatcher: ObservableObject {

    @Published private(set) var lastSnapshot: UsageSnapshot? = UsageWatcher.load()

    private let link: ScooterLink
    private let parking: ParkingTracker
    private let location: LocationHub
    private let context: ModelContext
    private let inbox: Inbox
    private var bag: Set<AnyCancellable> = []
    /// Connected, but the "after" reading hasn't been compared yet: don't overwrite "before".
    private var awaitingCompare = false
    private var lastSaved = Date.distantPast
    private static let key = "usageSnapshot"

    init(link: ScooterLink, parking: ParkingTracker, location: LocationHub, context: ModelContext, inbox: Inbox) {
        self.link = link
        self.parking = parking
        self.location = location
        self.context = context
        self.inbox = inbox

        link.$phase.removeDuplicates().scan((ScooterLink.Phase.starting, ScooterLink.Phase.starting)) { ($0.1, $1) }
            .sink { [weak self] previous, phase in
            guard let self else { return }
            if phase == .connected {
                self.awaitingCompare = true
            } else if previous == .connected, !self.awaitingCompare, self.lastSnapshot != nil {
                // Link dropped: this is the "before" picture, stamped with the time we left.
                self.lastSnapshot?.time = Date()
                self.save(force: true)
            }
        }
        .store(in: &bag)

        // @Published sends the new value before storing it, so use the value we are given.
        link.$speedometer.compactMap { $0 }
            .sink { [weak self] s in self?.received(s) }
            .store(in: &bag)
    }

    private func snapshot(_ s: Speedometer) -> UsageSnapshot {
        UsageSnapshot(time: Date(), distanceKm: s.distanceKm, fuelBars: s.fuelBars, engineCounter: link.engine?.engineCounter)
    }

    private func received(_ s: Speedometer) {
        guard link.isConnected else { return }
        let now = snapshot(s)
        if awaitingCompare {
            // The first reading after reconnecting is the "after" picture, taken before any
            // riding the owner does now.
            awaitingCompare = false
            if let before = lastSnapshot {
                let parked = parking.spot
                location.requestOnce { [weak self] here in
                    self?.compare(before: before, after: now, parked: parked, here: here)
                }
                // No GPS fix (permission off, indoors): compare without the location part.
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                    self?.compare(before: before, after: now, parked: parked, here: nil)
                }
            }
        }
        lastSnapshot = now
        save(force: false)
    }

    private var compared: Date?

    private func compare(before: UsageSnapshot, after: UsageSnapshot, parked: ParkingTracker.Spot?, here: CLLocation?) {
        guard compared != before.time else { return }      // only once per reconnection
        compared = before.time

        var moved: Double?, error = 0.0
        if let parked, let here, parked.time <= after.time, here.horizontalAccuracy >= 0 {
            moved = here.distance(from: CLLocation(latitude: parked.latitude, longitude: parked.longitude))
            error = parked.accuracy + here.horizontalAccuracy
        }
        let from = before.time, to = after.time
        let phoneKm = ((try? context.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.startedAt >= from && $0.startedAt <= to }))) ?? [])
            .reduce(0) { $0 + $1.distanceKm }

        if let verdict = AwayCheck.evaluate(before: before, after: after, movedMeters: moved,
                                            gpsErrorMeters: error, phoneRideKm: phoneKm) {
            let use = AwayUse(verdict: verdict)
            use.parkedLatitude = parked?.latitude
            use.parkedLongitude = parked?.longitude
            use.foundLatitude = here?.coordinate.latitude
            use.foundLongitude = here?.coordinate.longitude
            context.insert(use)
            try? context.save()
            if verdict.kind == .usedByOthers {
                inbox.post(.health, "Scooter used while you were away", use.reasons, push: true)
            } else {
                inbox.post(.ride, "Riding not recorded by the dashboard", use.reasons)
            }
        }
    }

    /// To disk at most every 30 s while connected, and always when the link drops.
    private func save(force: Bool) {
        guard let snap = lastSnapshot, force || Date().timeIntervalSince(lastSaved) > 30 else { return }
        lastSaved = Date()
        if let data = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private static func load() -> UsageSnapshot? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(UsageSnapshot.self, from: $0) }
    }
}
