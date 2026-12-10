/// Engine/ECU frame `0x5A 0x18` (reference layout NtorqSpeedOMeter4).
///
/// Race XP capture: `5A 18 00 00 00 56 56 26 51 00 00 7F ...` = 86 kPa, 38 °C intake,
/// 81 °C engine, 12.7 V battery.
public struct EngineData: Equatable, Sendable {
    public let engineLoadPercent: Int      // byte 2
    public let barometricKPa: Int          // byte 6
    public let intakeAirC: Int             // byte 7
    public let engineTempC: Int            // byte 8
    public let batteryVolts: Double        // byte 11 / 10
    /// Bytes 12-13 and 14-15 (reference names: engine running time, distance travelled).
    /// Raw, big-endian; units and whether they reset each ignition are not confirmed yet.
    public let engineCounter: Int
    public let distanceCounter: Int

    public init?(_ b: [UInt8]) {
        guard b.count >= 12, b[0] == 0x5A, b[1] == 0x18 else { return nil }
        engineLoadPercent = Int(b[2])
        barometricKPa = Int(b[6])
        intakeAirC = Int(b[7])
        engineTempC = Int(b[8])
        batteryVolts = Double(b[11]) / 10
        engineCounter = b.count >= 14 ? Int(b[12]) << 8 | Int(b[13]) : 0
        distanceCounter = b.count >= 16 ? Int(b[14]) << 8 | Int(b[15]) : 0
    }
}

/// Vehicle status frame `0x5A 0x11` (reference layout NtorqSpeedOMeter2).
///
/// Race XP capture: `5A 11 00 00 01 00 00 15 00 A3 ...` = service reminder set,
/// software 0x15, no MIL code, model byte 0xA3.
public struct VehicleStatus: Equatable, Sendable {
    public let serviceDue: Bool            // byte 4 != 0
    public let softwareVersion: UInt8      // byte 7
    public let milBlinkCode: UInt8         // byte 8 (check-engine code, 0 = none)
    public let modelByte: UInt8            // byte 9
    public let diagnostics: UInt8          // byte 10

    public init?(_ b: [UInt8]) {
        guard b.count >= 11, b[0] == 0x5A, b[1] == 0x11 else { return nil }
        serviceDue = b[4] != 0
        softwareVersion = b[7]
        milBlinkCode = b[8]
        modelByte = b[9]
        diagnostics = b[10]
    }
}

/// A plain-language verdict for one health reading.
public enum HealthLevel: Equatable, Sendable { case good, attention, warning }

public enum HealthRules {
    /// Resting 12-volt battery: >= 12.4 good, 11.9..12.3 weak, below that low.
    /// With the engine running the charging system shows ~13.5-14.5 V, also good.
    public static func battery(_ volts: Double) -> HealthLevel {
        if volts >= 12.4 { return .good }
        if volts >= 11.9 { return .attention }
        return .warning
    }

    public static func batteryNote(_ volts: Double) -> String {
        if volts >= 13.3 { return "Charging (engine on)" }
        if volts >= 12.4 { return "Good" }
        if volts >= 11.9 { return "Weak, ride or charge" }
        return "Low, check battery"
    }

    public static func engineTemp(_ c: Int) -> HealthLevel {
        if c >= 115 { return .warning }
        if c >= 105 { return .attention }
        return .good
    }

    public static func fuel(_ bars: Int) -> HealthLevel {
        if bars <= 1 { return .warning }
        if bars == 2 { return .attention }
        return .good
    }
}
