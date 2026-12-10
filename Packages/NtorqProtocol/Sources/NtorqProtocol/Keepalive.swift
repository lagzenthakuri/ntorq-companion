import Foundation

/// The `0x5B 0x4A` "mobile data" keepalive the official app sends about every 2 s.
///
/// It carries the phone's clock, date, signal/battery bars and missed calls. It is the
/// most harmless frame in the protocol: the dashboard uses it to set its clock.
///
/// Layout (20 bytes, no checksum):
/// ```
/// [0] 0x5B  [1] 0x4A
/// [2] signal & battery bars as two decimal digits read as hex (3,4 -> 0x34)
/// [3] overspeed alert km/h (0 = off)   [4] ambient temp + 40 (0 = unknown)
/// [5] 2
/// [6] hour, 12-hour clock, midnight/noon = 12   [7] minute   [8] second   [9] AM=0 PM=1
/// [10] missed calls   [11] 0
/// [12] day   [13] month   [14] year mod 100
/// [15..18] 0   (17 is the find-my-scooter flag; never set here)
/// [19] 0xFF
/// ```
public enum Keepalive {
    public static let size = 20
    public static let start: UInt8 = 0x5B
    public static let dataId: UInt8 = 0x4A
    public static let terminator: UInt8 = 0xFF

    public static func build(
        date: Date = Date(),
        calendar: Calendar = .current,
        signalBars: Int = 4,
        batteryBars: Int = 4,
        missedCalls: Int = 0
    ) -> [UInt8] {
        let c = calendar.dateComponents([.hour, .minute, .second, .day, .month, .year], from: date)
        let hour24 = c.hour ?? 0
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12

        var b = [UInt8](repeating: 0, count: size)
        b[0] = start
        b[1] = dataId
        b[2] = packSignalBattery(signalBars, batteryBars)
        b[5] = 2
        b[6] = UInt8(hour12)
        b[7] = UInt8(c.minute ?? 0)
        b[8] = UInt8(c.second ?? 0)
        b[9] = hour24 >= 12 ? 1 : 0
        b[10] = UInt8(clamping: max(0, missedCalls))
        b[12] = UInt8(c.day ?? 1)
        b[13] = UInt8(c.month ?? 1)
        b[14] = UInt8((c.year ?? 2000) % 100)
        b[19] = terminator
        return b
    }

    /// Two decimal digits concatenated and parsed as hex, as the official app does.
    static func packSignalBattery(_ signal: Int, _ battery: Int) -> UInt8 {
        let s = UInt8(min(max(signal, 0), 9))
        let bt = UInt8(min(max(battery, 0), 9))
        return s << 4 | bt
    }
}
