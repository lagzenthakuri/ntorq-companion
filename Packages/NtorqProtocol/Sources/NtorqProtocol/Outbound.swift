import Foundation

/// Everything the app is allowed to send to the dashboard. Nothing else can be built.
///
/// Adding a case here widens what reaches the scooter: CI fails if the number of
/// cases changes, so that is always a deliberate, reviewed edit.
public enum Outbound: Equatable, Sendable {
    /// Phone time/date, every 2 s. Keeps the link alive.
    case keepalive(Date)
    /// Arrow, distance, rows, active flag. Re-sent every 1.5 s while showing text.
    case navControl(NavControl)
    /// One line of navigation text.
    case navText(String, NavTextLine)
    /// One plain message row (caller ID / notification channel). Experimental on the Race XP.
    case messageRow(String, MessageRow)

    public var bytes: [UInt8] {
        switch self {
        case .keepalive(let date): return Keepalive.build(date: date)
        case .navControl(let control): return control.bytes
        case .navText(let text, let line): return NavText.bytes(text, line: line)
        case .messageRow(let text, let row): return TextFrame.bytes(text, dataId: row.rawValue)
        }
    }

    public var name: String {
        switch self {
        case .keepalive: return "keepalive"
        case .navControl(let c): return c.active ? "nav control" : "nav stop"
        case .navText(_, let line): return line == .primary ? "nav text 1" : "nav text 2"
        case .messageRow(_, let row): return row == .row1 ? "message row 1" : "message row 2"
        }
    }

    /// Messages in the same slot replace each other in the send queue (only the newest matters).
    public var slot: String {
        switch self {
        case .keepalive: return "keepalive"
        case .navControl: return "navControl"
        case .navText(_, let line): return "navText\(line.rawValue)"
        case .messageRow(_, let row): return "row\(row.rawValue)"
        }
    }
}
