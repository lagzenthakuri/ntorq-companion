/// Decoded `0x5A 0x10` speedometer frame (the dashboard's main data, ~every 150 ms).
///
/// Offsets from the reference project's NtorqSpeedOMeter1 layout, confirmed on a
/// 2026 Race XP: bytes 3..5 = 0x001CF7 = 7415 while the dashboard read "741.5 km".
public struct Speedometer: Codable, Equatable, Sendable {
    /// Byte 2, km/h.
    public let speedKph: Int
    /// Bytes 3..5 big-endian, in 0.1 km (the distance the dashboard is showing).
    public let distanceKm: Double
    /// Byte 6, bars out of 6.
    public let fuelBars: Int
    /// Byte 12: 0x80 ignition on, 0x40 vehicle off; other values are call-switch events.
    public let ignitionByte: UInt8

    public init?(_ b: [UInt8]) {
        guard b.count >= 13, b[0] == 0x5A, b[1] == 0x10 else { return nil }
        speedKph = Int(b[2])
        distanceKm = Double(Int(b[3]) << 16 | Int(b[4]) << 8 | Int(b[5])) / 10
        fuelBars = Int(b[6])
        ignitionByte = b[12]
    }

    public var ignitionText: String {
        switch ignitionByte {
        case 0x80: return "On"
        case 0x40: return "Off"
        case 0x00: return "Standby"
        default: return String(format: "0x%02X", ignitionByte)
        }
    }
}
