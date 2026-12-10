/// A notification received from the cluster, classified but not interpreted further.
///
/// Task 002 is observation only: this type labels what arrives so the log is readable,
/// and keeps the raw bytes so nothing is lost to a wrong guess.
public struct InboundFrame: Equatable, Sendable {

    public enum Kind: Equatable, Sendable {
        /// Handshake challenge: start 0x9A/0x9B, id 0xF2, 16-byte nonce at [2..<18].
        case challenge(nonce: [UInt8])
        /// A known telemetry data id (byte 1).
        case telemetry(id: UInt8, name: String)
        /// Valid start byte, data id we have no name for.
        case unknownId(start: UInt8, id: UInt8)
        /// Does not start with a known start byte, or too short.
        case unrecognised
    }

    public static let startBytes: Set<UInt8> = [0x5A, 0x5B, 0x9A, 0x9B]
    public static let challengeId: UInt8 = 0xF2
    public static let terminator: UInt8 = 0xFF

    /// Data ids the official app defines for inbound frames (byte 1).
    public static let knownIds: [UInt8: String] = [
        0x06: "id06",
        0x10: "odometer/fuel/speed",
        0x11: "service",
        0x12: "id12",
        0x13: "battery %",
        0x14: "id14",
        0x15: "id15",
        0x16: "id16",
        0x18: "ignition",
        0x19: "economy/range",
        0x23: "id23",
        0x29: "wifi password",
        0x37: "settings reply",
        0x54: "music button",
        0x6B: "dialer button",
        0x6D: "id6D",
        0x7D: "id7D",
        0x9D: "id9D",
    ]

    public let bytes: [UInt8]
    public let kind: Kind

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
        self.kind = InboundFrame.classify(bytes)
    }

    /// 20-byte frame ending in 0xFF, the shape every documented frame has.
    public var isWellFormed: Bool {
        bytes.count == 20 && bytes.last == InboundFrame.terminator
    }

    /// Space-separated uppercase hex, e.g. "9B F2 01 …".
    public var hex: String {
        bytes.map { byte in
            let s = String(byte, radix: 16, uppercase: true)
            return s.count == 1 ? "0" + s : s
        }.joined(separator: " ")
    }

    public var label: String {
        switch kind {
        case .challenge: return "CHALLENGE"
        case .telemetry(let id, let name): return "0x\(InboundFrame.hex2(id)) \(name)"
        case .unknownId(let start, let id): return "start 0x\(InboundFrame.hex2(start)) id 0x\(InboundFrame.hex2(id)) (unknown)"
        case .unrecognised: return "unrecognised"
        }
    }

    static func classify(_ b: [UInt8]) -> Kind {
        guard b.count >= 2, startBytes.contains(b[0]) else { return .unrecognised }
        let start = b[0], id = b[1]
        if id == challengeId, start == 0x9A || start == 0x9B, b.count >= 18 {
            return .challenge(nonce: Array(b[2..<18]))
        }
        if let name = knownIds[id] { return .telemetry(id: id, name: name) }
        return .unknownId(start: start, id: id)
    }

    static func hex2(_ v: UInt8) -> String {
        let s = String(v, radix: 16, uppercase: true)
        return s.count == 1 ? "0" + s : s
    }
}
