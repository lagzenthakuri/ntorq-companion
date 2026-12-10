import Foundation

/// Decides when a ride starts and ends from speed samples.
///
/// Initial tuning (from the product spec; to be checked on real roads):
/// - start: above 8 km/h for 20 s (5 s when the scooter's Bluetooth is connected)
/// - pause: below 3 km/h; ride ends after 10 min stopped, or 3 min if the scooter was
///   connected during the ride and has since disconnected (ignition off)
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
        public var endSecondsDisconnected = 180.0
        public var maxAccuracy = 35.0
        public init() {}
    }

    public private(set) var state: State = .idle
    /// The scooter's Bluetooth was connected at some point during this ride.
    private var sawScooter = false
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
        guard case .stopped(let since) = state else { return nil }
        return checkTimeout(since: since, now: time, scooterConnected: scooterConnected)
    }

    /// Manual start/stop.
    public mutating func forceStart(at time: Date) -> Event? {
        guard !isRiding else { return nil }
        state = .riding
        sawScooter = false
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
        let limit = (sawScooter && !scooterConnected) ? rules.endSecondsDisconnected : rules.endSeconds
        guard now.timeIntervalSince(since) >= limit else { return nil }
        state = .idle
        return .end(since)
    }
}
