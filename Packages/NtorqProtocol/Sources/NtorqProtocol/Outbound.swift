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
    /// One line of text.
    case navText(String, NavTextLine)

    public var bytes: [UInt8] {
        switch self {
        case .keepalive(let date): return Keepalive.build(date: date)
        case .navControl(let control): return control.bytes
        case .navText(let text, let line): return NavText.bytes(text, line: line)
        }
    }

    public var name: String {
        switch self {
        case .keepalive: return "keepalive"
        case .navControl(let c): return c.active ? "nav control" : "nav stop"
        case .navText(_, let line): return line == .primary ? "text line 1" : "text line 2"
        }
    }
}
