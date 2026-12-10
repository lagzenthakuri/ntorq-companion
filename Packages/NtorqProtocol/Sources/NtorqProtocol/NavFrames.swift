import Foundation

/// Arrow shown on the dashboard (the official app's pictogram ids).
public enum Arrow: UInt8, CaseIterable, Sendable {
    case left = 0
    case sharpLeft = 1
    case slightLeft = 2
    case right = 3
    case sharpRight = 4
    case slightRight = 5
    case uTurn = 6
    case straight = 7
    case destination = 8
}

/// Which navigation text channel a line goes to.
public enum NavTextLine: UInt8, Sendable {
    /// `0x4F`: the main line (the manoeuvre, e.g. "TAKE RIGHT").
    case primary = 0x4F
    /// `0x50`: the second line (street / ETA).
    case secondary = 0x50
}

/// Navigation control frame `0x5A 0x4E`: distance, arrow, how many text rows, active flag.
///
/// The dashboard treats it as a liveness signal: the official app re-sends it about every
/// 1.5 s while navigating, and the display closes when it stops.
///
/// ```
/// [0] 0x5A  [1] 0x4E
/// [2..3] distance to turn, m, big-endian, saturating
/// [4..5] remaining time, min, big-endian
/// [6..8] remaining distance, m, big-endian 24-bit (<= 0 reuses distance-to-turn)
/// [9] arrow id   [10] text rows (1 or 2)   [11] active 1/0
/// [12..18] 0   [19] 0xFF   (no checksum)
/// ```
public struct NavControl: Equatable, Sendable {
    public var distanceMeters: Int
    public var etaMinutes: Int
    public var remainingMeters: Int
    public var arrow: Arrow
    public var rows: Int
    public var active: Bool

    public init(distanceMeters: Int, etaMinutes: Int = 0, remainingMeters: Int = 0,
                arrow: Arrow, rows: Int, active: Bool) {
        self.distanceMeters = distanceMeters
        self.etaMinutes = etaMinutes
        self.remainingMeters = remainingMeters
        self.arrow = arrow
        self.rows = rows
        self.active = active
    }

    /// Frame that tells the dashboard navigation has ended.
    public static let stop = NavControl(distanceMeters: 0, arrow: .straight, rows: 1, active: false)

    public var bytes: [UInt8] {
        var b = [UInt8](repeating: 0, count: 20)
        b[0] = 0x5A
        b[1] = 0x4E
        let d = min(max(distanceMeters, 0), 0xFFFF)
        b[2] = UInt8(d >> 8); b[3] = UInt8(d & 0xFF)
        let eta = min(max(etaMinutes, 0), 0xFFFF)
        b[4] = UInt8(eta >> 8); b[5] = UInt8(eta & 0xFF)
        let rem = min(max(remainingMeters <= 0 ? d : remainingMeters, 0), 0xFFFFFF)
        b[6] = UInt8(rem >> 16); b[7] = UInt8((rem >> 8) & 0xFF); b[8] = UInt8(rem & 0xFF)
        b[9] = arrow.rawValue
        b[10] = UInt8(min(max(rows, 1), 2))
        b[11] = active ? 1 : 0
        b[19] = 0xFF
        return b
    }
}

/// Navigation text frame `0x5B 0x4F` / `0x5B 0x50`: up to 17 cleaned ASCII bytes, zero-padded.
public enum NavText {
    public static func bytes(_ text: String, line: NavTextLine) -> [UInt8] {
        TextFrame.bytes(text, dataId: line.rawValue)
    }
}

/// Plain message rows used for caller ID / notifications: `0x5B 0x4C` (row 1), `0x5B 0x63` (row 2).
public enum MessageRow: UInt8, Sendable {
    case row1 = 0x4C
    case row2 = 0x63
}

/// `0x5B <id>` + up to 17 cleaned ASCII bytes, zero-padded, `0xFF` at [19].
public enum TextFrame {
    public static func bytes(_ text: String, dataId: UInt8) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 20)
        b[0] = 0x5B
        b[1] = dataId
        let payload = Array(DashboardText.sanitize(text).utf8.prefix(17))
        for (i, byte) in payload.enumerated() { b[2 + i] = byte }
        b[19] = 0xFF
        return b
    }
}

/// Text cleaning the official app applies before anything reaches the dashboard,
/// which can only draw plain ASCII.
public enum DashboardText {
    /// Usable characters per dashboard line on the Ntorq (from the owner's manual).
    public static let line1Width = 10
    public static let line2Width = 12
    /// Bytes per text frame.
    public static let maxBytes = 17

    /// Accents dropped (é -> e), letters/digits and `+ - < > ^` kept, emoji become `X`,
    /// everything else becomes a single space; trimmed and cut to `maxBytes`.
    public static func sanitize(_ text: String, maxBytes: Int = DashboardText.maxBytes) -> String {
        var out = ""
        var lastWasSpace = false
        var lastWasEmoji = false
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            let v = scalar.value
            let category = scalar.properties.generalCategory
            if category == .nonspacingMark || category == .enclosingMark { continue }  // accents, variation selectors
            let isAlnum = (0x30...0x39).contains(v) || (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v)
            let isKept = "+-<>^".unicodeScalars.contains(scalar)
            let isEmoji = v > 0x7F && (scalar.properties.isEmojiPresentation || category == .otherSymbol)
            if isAlnum || isKept {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false; lastWasEmoji = false
            } else if isEmoji || (lastWasEmoji && v == 0x200D) {
                if !lastWasEmoji { out.append("X") }
                lastWasSpace = false; lastWasEmoji = v != 0x200D || lastWasEmoji
            } else {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true; lastWasEmoji = false
            }
        }
        let trimmed = out.trimmingCharacters(in: .whitespaces)
        return String(trimmed.prefix(maxBytes)).trimmingCharacters(in: .whitespaces)
    }
}
