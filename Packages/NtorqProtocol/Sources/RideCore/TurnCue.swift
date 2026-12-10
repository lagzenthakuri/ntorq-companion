import Foundation
import NtorqProtocol

/// What to show and say for a turn so close or repeated junctions aren't confusing:
/// "2ND LEFT" when side roads come first, "THEN RIGHT" when the next turn follows quickly,
/// "NOW LEFT" in the last metres.
public struct TurnCue: Equatable, Sendable {
    /// Under this many metres the dashboard says NOW.
    public static let nowMeters = 50
    /// A next turn closer than this to the current one gets a THEN warning.
    public static let thenWithinMeters = 150.0

    public var instruction: String
    public var roadsBefore: Int
    /// The turn after this one, and the metres between them.
    public var next: String?
    public var gapToNext: Double

    public init(instruction: String, roadsBefore: Int = 0, next: String? = nil, gapToNext: Double = .infinity) {
        self.instruction = instruction
        self.roadsBefore = roadsBefore
        self.next = next
        self.gapToNext = gapToNext
    }

    var arrow: Arrow { Maneuver.arrow(for: instruction) }
    var isRoundabout: Bool { instruction.lowercased().contains("roundabout") }

    /// Left/right of an ordinary turn, nil otherwise.
    var side: String? {
        switch arrow {
        case .left, .sharpLeft: return "left"
        case .right, .sharpRight: return "right"
        default: return nil
        }
    }

    var ordinal: Int? {
        guard side != nil, !isRoundabout, (1...3).contains(roadsBefore) else { return nil }
        return roadsBefore + 1
    }

    /// The upcoming turn is close enough to mention now.
    public var thenTurn: String? {
        guard let next, gapToNext <= Self.thenWithinMeters else { return nil }
        let a = Maneuver.arrow(for: next)
        guard a != .straight || next.lowercased().contains("roundabout"), a != .destination else { return nil }
        return next
    }

    // MARK: Dashboard (line 1, 10 characters)

    /// - Parameter alternate: flip this every few seconds; when a THEN warning applies, the line
    ///   shows it on alternate flips.
    public func line1(distance: Int, alternate: Bool) -> String {
        if distance <= Self.nowMeters { return nowLine }
        if alternate, let then = thenTurn { return "THEN " + Self.shortWord(then) }
        if let n = ordinal, let side { return "\(Self.ordinalShort(n)) \(side.uppercased())" }
        return Maneuver.action(for: instruction)
    }

    private var nowLine: String {
        if isRoundabout, let exit = Self.exitNumber(instruction) { return "EXIT \(exit) NOW" }
        switch arrow {
        case .left, .sharpLeft, .slightLeft: return "NOW LEFT"
        case .right, .sharpRight, .slightRight: return "NOW RIGHT"
        case .uTurn: return "NOW U-TURN"
        default: return Maneuver.action(for: instruction)
        }
    }

    static func shortWord(_ instruction: String) -> String {
        if instruction.lowercased().contains("roundabout") { return "RNDBT" }
        switch Maneuver.arrow(for: instruction) {
        case .left, .sharpLeft, .slightLeft: return "LEFT"
        case .right, .sharpRight, .slightRight: return "RIGHT"
        case .uTurn: return "UTURN"
        default: return "AHEAD"
        }
    }

    // MARK: Phone and voice

    /// The instruction with the junction count: "Take the 2nd left onto Kanti Path".
    public var phrase: String {
        guard let n = ordinal, let side else { return instruction }
        var text = "Take the \(Self.ordinalWord(n)) \(side)"
        if let r = instruction.range(of: " onto ") { text += instruction[r.lowerBound...] }
        return text
    }

    /// What the voice says: the phrase, plus the next turn when it follows quickly.
    public var spoken: String {
        guard let then = thenTurn else { return phrase }
        let short = then.range(of: " onto ").map { String(then[..<$0.lowerBound]) } ?? then
        return phrase + ", then " + short.prefix(1).lowercased() + short.dropFirst()
    }

    // MARK: Helpers

    static func ordinalShort(_ n: Int) -> String {
        switch n { case 2: return "2ND"; case 3: return "3RD"; default: return "\(n)TH" }
    }

    static func ordinalWord(_ n: Int) -> String {
        switch n { case 2: return "second"; case 3: return "third"; default: return "fourth" }
    }

    static func exitNumber(_ instruction: String) -> Int? {
        let s = instruction.lowercased()
        for (word, n) in [("1st", 1), ("2nd", 2), ("3rd", 3), ("4th", 4), ("5th", 5), ("6th", 6),
                          ("first", 1), ("second", 2), ("third", 3), ("fourth", 4), ("fifth", 5), ("sixth", 6)]
        where s.contains(word + " exit") { return n }
        return nil
    }
}
