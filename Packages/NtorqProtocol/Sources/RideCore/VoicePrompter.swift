import Foundation

/// Decides what to say, and when, for spoken turn-by-turn directions.
///
/// For each manoeuvre: one heads-up when it becomes the next turn (if it's far enough away
/// to need one), a second at about 500 m on long stretches, and "now" at about 100 m.
public struct VoicePrompter: Equatable, Sendable {
    public static let headsUpMinMeters = 250.0
    public static let prepareMeters = 500.0
    public static let nowMeters = 100.0

    private var step = -1
    private var saidHeadsUp = false
    private var saidPrepare = false
    private var saidNow = false

    public init() {}

    /// - Parameters:
    ///   - stepIndex: index of the next manoeuvre; changes when one is passed.
    ///   - instruction: e.g. "Turn right onto Darbar Marg".
    ///   - distance: metres to it.
    /// - Returns: a sentence to speak, or nil.
    public mutating func update(stepIndex: Int, instruction: String, distance: Double) -> String? {
        if stepIndex != step {
            step = stepIndex
            saidHeadsUp = false
            saidPrepare = distance <= Self.prepareMeters + 100   // no separate 500 m prompt when it's close already
            saidNow = false
        }
        let text = Self.spoken(instruction)
        if !saidNow, distance <= Self.nowMeters {
            saidNow = true
            saidHeadsUp = true
            saidPrepare = true
            return text
        }
        if !saidPrepare, distance <= Self.prepareMeters {
            saidPrepare = true
            saidHeadsUp = true
            return "In \(Self.round(distance)), \(Self.lower(text))"
        }
        if !saidHeadsUp {
            saidHeadsUp = true
            guard distance >= Self.headsUpMinMeters else { return nil }
            return distance > 2000
                ? "Continue for \(Self.round(distance)), then \(Self.lower(text))"
                : "In \(Self.round(distance)), \(Self.lower(text))"
        }
        return nil
    }

    /// "350 metres", "1.5 kilometres".
    public static func round(_ meters: Double) -> String {
        if meters >= 1000 {
            let km = (meters / 100).rounded() / 10
            return km == km.rounded() ? "\(Int(km)) kilometres" : String(format: "%.1f kilometres", km)
        }
        let m = meters >= 200 ? Int((meters / 50).rounded()) * 50 : max(10, Int((meters / 10).rounded()) * 10)
        return "\(m) metres"
    }

    /// Smooths written instructions for speech ("Start on X" reads oddly aloud).
    static func spoken(_ instruction: String) -> String {
        if instruction.hasPrefix("Start on ") { return "Head along " + instruction.dropFirst("Start on ".count) }
        if instruction == "Start" { return "Head off" }
        return instruction
    }

    private static func lower(_ s: String) -> String {
        guard let f = s.first else { return s }
        // Keep "U-turn" etc. intact; only lower the first letter of the sentence.
        return f.lowercased() + s.dropFirst()
    }
}
