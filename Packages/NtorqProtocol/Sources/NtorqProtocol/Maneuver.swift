import Foundation

/// Turns a spoken-style map instruction ("Turn right onto Durbar Marg") into what the
/// dashboard can show: an arrow, a short manoeuvre line and a short street line.
public enum Maneuver {

    public static func arrow(for instruction: String) -> Arrow {
        let s = instruction.lowercased()
        if s.contains("u-turn") || s.contains("u turn") { return .uTurn }
        if s.contains("arrive") || s.contains("destination") { return .destination }
        if s.contains("sharp left") { return .sharpLeft }
        if s.contains("sharp right") { return .sharpRight }
        if s.contains("slight left") || s.contains("bear left") || s.contains("keep left") { return .slightLeft }
        if s.contains("slight right") || s.contains("bear right") || s.contains("keep right") { return .slightRight }
        if s.contains("roundabout") { return .straight }
        if s.contains("left") { return .left }
        if s.contains("right") { return .right }
        return .straight
    }

    /// Line 1 (10 characters on the Ntorq): the manoeuvre.
    public static func action(for instruction: String) -> String {
        let s = instruction.lowercased()
        if s.contains("roundabout") {
            if let exit = roundaboutExit(s) { return "RNDABT X\(exit)" }
            return "ROUNDABOUT"
        }
        switch arrow(for: instruction) {
        case .left: return "TURN LEFT"
        case .right: return "TURN RIGHT"
        case .slightLeft: return "KEEP LEFT"
        case .slightRight: return "KEEP RIGHT"
        case .sharpLeft: return "SHARP LEFT"
        case .sharpRight: return "SHARP RT"
        case .uTurn: return "U-TURN"
        case .destination: return "ARRIVING"
        case .straight: return "STRAIGHT"
        }
    }

    /// Line 2 (12 characters): the street, shortened. Empty when the instruction names none.
    public static func street(for instruction: String) -> String {
        let markers = [" onto ", " on to ", " toward ", " towards ", " on "]
        let lower = instruction.lowercased()
        var name = ""
        for m in markers {
            if let r = lower.range(of: m) {
                let start = instruction.index(instruction.startIndex,
                                              offsetBy: lower.distance(from: lower.startIndex, to: r.upperBound))
                name = String(instruction[start...])
                break
            }
        }
        if name.isEmpty { return "" }
        let short: [(String, String)] = [
            ("Road", "Rd"), ("Street", "St"), ("Avenue", "Ave"), ("Highway", "Hwy"),
            ("Marg", "Mg"), ("Chowk", "Ck"), ("Lane", "Ln"), ("North", "N"), ("South", "S"),
            ("East", "E"), ("West", "W"),
        ]
        var words = name.split(separator: " ").map(String.init)
        words = words.map { w in short.first { $0.0.caseInsensitiveCompare(w) == .orderedSame }?.1 ?? w }
        words.removeAll { ["the", "a"].contains($0.lowercased()) }
        return DashboardText.sanitize(words.joined(separator: " ")).uppercased()
    }

    private static func roundaboutExit(_ s: String) -> Int? {
        let ordinals = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6,
                        "1st": 1, "2nd": 2, "3rd": 3, "4th": 4, "5th": 5, "6th": 6]
        for (word, n) in ordinals where s.contains(word + " exit") { return n }
        return nil
    }
}
