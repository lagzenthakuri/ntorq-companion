/// Bluetooth LE identifiers of the TVS SmartXonnect cluster.
///
/// From the reference Android project's protocol notes (TVSRideCompanion, CC BY-NC 4.0).
/// Verified there on an Ntorq 125; unverified on the 2026 Ntorq Race XP until Task 002 runs.
public enum NtorqGatt {
    /// Shared petrol SmartXonnect service (ASCII "TVSMVGSASBENTORQ").
    public static let service = "5456534D-5647-5341-5342-454E544F5251"
    /// Phone -> cluster. Write-without-response. Task 002 never writes to it.
    public static let write = "00005352-0000-1000-8000-00805F9B34FB"
    /// Cluster -> phone notifications: telemetry and the handshake challenge.
    public static let notify = "00005354-0000-1000-8000-00805F9B34FB"

    /// Whether an advertised name looks like a TVS cluster worth highlighting.
    public static func looksLikeCluster(name: String?) -> Bool {
        guard let n = name?.uppercased() else { return false }
        return n.contains("NTORQ") || n.contains("TVS")
    }
}
