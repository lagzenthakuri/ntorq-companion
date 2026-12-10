import Foundation

/// Decides when a ride starts and ends from speed samples.
///
/// Initial tuning (from the product spec; to be checked on real roads):
/// - start: above 8 km/h for 20 s (5 s when the scooter's Bluetooth is connected)
/// - pause: below 3 km/h; ride ends after 10 min stopped
/// - ignition off: if the scooter was connected during the ride and its Bluetooth has been
///   gone for 60 s, the ride ends at the moment it disconnected, whatever GPS says. (Walking
///   into a building keeps GPS speed above 3 km/h, or makes it unreliable, so speed alone
///   never ended those rides.) The 60 s grace covers brief Bluetooth drop-outs while riding.
public struct RideDetector: Equatable, Sendable {

    public enum State: Equatable, Sendable {
        case idle
        case candidate(since: Date)
        case riding
        case stopped(since: Date)
    }

    public enum Event: Equatable, Sendable {
        case start(Date)
        case end(Date)
    }

    public struct Rules: Equatable, Sendable {
        public var startSpeedKph = 8.0
        public var stopSpeedKph = 3.0
        public var startSeconds = 20.0
        public var startSecondsConnected = 5.0
        public var endSeconds = 600.0
        public var disconnectGraceSeconds = 60.0
        public var maxAccuracy = 35.0
        public init() {}
    }

    public private(set) var state: State = .idle
    /// The scooter's Bluetooth was connected at some point during this ride.
    private var sawScooter = false
    /// When the scooter's Bluetooth went away during this ride (nil while connected).
    private var disconnectedAt: Date?
    public var rules: Rules

    public init(rules: Rules = Rules()) { self.rules = rules }

    public var isRiding: Bool {
        switch state {
        case .riding, .stopped: return true
        default: return false
        }
    }

    /// Feed one sample; returns an event when a ride starts or ends.
    /// When a ride ends, its end time is when the scooter stopped, not when we noticed.
    public mutating func update(speedKph: Double, accuracy: Double, at time: Date, scooterConnected: Bool) -> Event? {
        if scooterConnected, state != .idle { sawScooter = true }
        if let end = ignitionOff(now: time, scooterConnected: scooterConnected) { return end }
        let reliable = accuracy >= 0 && accuracy <= rules.maxAccuracy && speedKph >= 0
        switch state {
        case .idle:
            if reliable, speedKph >= rules.startSpeedKph { state = .candidate(since: time) }
            return nil

        case .candidate(let since):
            guard reliable else { return nil }
            if speedKph < rules.startSpeedKph {
                state = .idle
                return nil
            }
            let needed = scooterConnected ? rules.startSecondsConnected : rules.startSeconds
            if time.timeIntervalSince(since) >= needed {
                state = .riding
                sawScooter = scooterConnected
                disconnectedAt = nil
                return .start(since)
            }
            return nil

        case .riding:
            if reliable, speedKph < rules.stopSpeedKph { state = .stopped(since: time) }
            return nil

        case .stopped(let since):
            if reliable, speedKph >= rules.startSpeedKph {
                state = .riding
                return nil
            }
            return checkTimeout(since: since, now: time, scooterConnected: scooterConnected)
        }
    }

    /// Call periodically even without GPS samples (iOS may stop sending them when still).
    public mutating func tick(at time: Date, scooterConnected: Bool) -> Event? {
        if let end = ignitionOff(now: time, scooterConnected: scooterConnected) { return end }
        guard case .stopped(let since) = state else { return nil }
        return checkTimeout(since: since, now: time, scooterConnected: scooterConnected)
    }

    /// Manual start/stop.
    public mutating func forceStart(at time: Date) -> Event? {
        guard !isRiding else { return nil }
        state = .riding
        sawScooter = false
        disconnectedAt = nil
        return .start(time)
    }

    public mutating func forceEnd(at time: Date) -> Event? {
        guard isRiding else { state = .idle; return nil }
        let end: Date
        if case .stopped(let since) = state { end = since } else { end = time }
        state = .idle
        return .end(end)
    }

    private mutating func checkTimeout(since: Date, now: Date, scooterConnected: Bool) -> Event? {
        guard now.timeIntervalSince(since) >= rules.endSeconds else { return nil }
        state = .idle
        return .end(since)
    }

    /// Ends the ride once the scooter has been gone for the grace period.
    private mutating func ignitionOff(now: Date, scooterConnected: Bool) -> Event? {
        guard isRiding, sawScooter else { disconnectedAt = nil; return nil }
        if scooterConnected { disconnectedAt = nil; return nil }
        let gone = disconnectedAt ?? now
        disconnectedAt = gone
        guard now.timeIntervalSince(gone) >= rules.disconnectGraceSeconds else { return nil }
        // If it had already stopped before the disconnect, the ride ended then.
        var end = gone
        if case .stopped(let since) = state, since < gone { end = since }
        state = .idle
        disconnectedAt = nil
        return .end(end)
    }
}
