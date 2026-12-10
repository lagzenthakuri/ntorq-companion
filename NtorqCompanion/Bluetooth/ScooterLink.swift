import CoreBluetooth
import Foundation
import NtorqProtocol

/// Connects to the cluster, listens, and (Task 003) optionally sends the keepalive.
///
/// Apart from the standard request to enable notifications, the only thing ever sent is
/// the keepalive, and only while the user has switched it on. All sending goes through
/// `ClusterWriter`; CI enforces that.
final class ScooterLink: NSObject, ObservableObject {

    enum Phase: Equatable {
        case starting, bluetoothOff, unauthorized, unsupported
        case idle, scanning, connecting(String), discovering, listening, disconnected
    }

    struct Found: Identifiable, Equatable {
        let id: UUID
        var name: String
        var rssi: Int
        var advertisesTvsService: Bool
        var alreadyConnected: Bool
        var likely: Bool { advertisesTvsService || alreadyConnected || NtorqGatt.looksLikeCluster(name: name) }
    }

    struct Entry: Identifiable {
        enum Kind { case info, gatt, frame, sent, error }
        let id = UUID()
        let time: Date
        /// Seconds since the current connection was made, if connected.
        let elapsed: TimeInterval?
        let kind: Kind
        let text: String

        var display: String {
            (elapsed.map { String(format: "+%.1fs ", $0) } ?? "") + text
        }
    }

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var found: [Found] = []
    @Published private(set) var log: [Entry] = []
    @Published private(set) var challengeCount = 0
    @Published private(set) var frameCount = 0
    @Published private(set) var sentCount = 0
    @Published var showAllDevices = false
    /// Off by default. When on and listening, a keepalive goes out every 2 s.
    @Published var keepaliveEnabled = false {
        didSet {
            note(.info, "Keepalive \(keepaliveEnabled ? "ON" : "OFF")")
            updateKeepaliveTimer()
        }
    }

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var target: CBPeripheral?
    private let serviceUUID = CBUUID(string: NtorqGatt.service)
    private let notifyUUID = CBUUID(string: NtorqGatt.notify)
    private let writeUUID = CBUUID(string: NtorqGatt.write)
    private var writer: ClusterWriter?
    private var keepaliveTimer: Timer?
    private var connectedAt: Date?

    override init() {
        super.init()
        // Main queue: every delegate callback lands where @Published can be mutated.
        central = CBCentralManager(delegate: self, queue: nil)
    }

    var visibleDevices: [Found] {
        let list = showAllDevices ? found : found.filter(\.likely)
        return list.sorted { ($0.likely ? 1 : 0, $0.rssi) > ($1.likely ? 1 : 0, $1.rssi) }
    }

    // MARK: - Actions

    func startScan() {
        guard central.state == .poweredOn else { return }
        found.removeAll()
        // A cluster already linked to TVS Connect may not advertise; list it anyway.
        for p in central.retrieveConnectedPeripherals(withServices: [serviceUUID]) {
            remember(p, rssi: 0, advertisesService: true, alreadyConnected: true)
            note(.info, "Already connected to iOS: \(p.name ?? "unnamed") \(p.identifier)")
        }
        // nil = every device; the TVS service may not be in the advertisement.
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        phase = .scanning
        note(.info, "Scanning…")
    }

    func stopScan() {
        central.stopScan()
        if phase == .scanning { phase = .idle }
    }

    func connect(_ device: Found) {
        guard let p = peripherals[device.id] else { return }
        central.stopScan()
        target = p
        p.delegate = self
        phase = .connecting(device.name)
        note(.info, "Connecting to \(device.name) (\(device.id))")
        central.connect(p)
    }

    func disconnect() {
        if let p = target { central.cancelPeripheralConnection(p) }
    }

    func clearLog() {
        log.removeAll()
        challengeCount = 0
        frameCount = 0
        sentCount = 0
    }

    /// Plain-text log for sharing: one line per entry, tab-separated.
    func exportText() -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let header = "# Ntorq Companion capture\n# received=\(frameCount) challenges=\(challengeCount) sent=\(sentCount)\n"
        return header + log.map { e in
            let el = e.elapsed.map { String(format: "%.2f", $0) } ?? "-"
            return "\(fmt.string(from: e.time))\t+\(el)s\t\(e.kind)\t\(e.text)"
        }.joined(separator: "\n")
    }

    // MARK: - Helpers

    private func note(_ kind: Entry.Kind, _ text: String) {
        let now = Date()
        log.append(Entry(time: now, elapsed: connectedAt.map { now.timeIntervalSince($0) }, kind: kind, text: text))
        if log.count > 5000 { log.removeFirst(log.count - 5000) }
    }

    private func remember(_ p: CBPeripheral, rssi: Int, advertisesService: Bool, alreadyConnected: Bool, advName: String? = nil) {
        peripherals[p.identifier] = p
        let name = advName ?? p.name ?? "unnamed"
        if let i = found.firstIndex(where: { $0.id == p.identifier }) {
            found[i].rssi = rssi
            found[i].name = name
            found[i].advertisesTvsService = found[i].advertisesTvsService || advertisesService
        } else {
            found.append(Found(id: p.identifier, name: name, rssi: rssi,
                               advertisesTvsService: advertisesService, alreadyConnected: alreadyConnected))
        }
    }

    // MARK: - Keepalive

    private func updateKeepaliveTimer() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
        guard keepaliveEnabled, writer != nil, phase == .listening else { return }
        sendKeepalive()
        keepaliveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.sendKeepalive()
        }
    }

    private func sendKeepalive() {
        guard let writer else { return }
        if let frame = writer.sendKeepalive() {
            sentCount += 1
            note(.sent, "SENT keepalive: \(InboundFrame(frame).hex)")
        } else {
            note(.error, "Keepalive skipped: iOS send buffer full")
        }
    }

    private static func describe(_ props: CBCharacteristicProperties) -> String {
        var out: [String] = []
        if props.contains(.read) { out.append("read") }
        if props.contains(.write) { out.append("write") }
        if props.contains(.writeWithoutResponse) { out.append("writeNoResp") }
        if props.contains(.notify) { out.append("notify") }
        if props.contains(.indicate) { out.append("indicate") }
        if props.contains(.authenticatedSignedWrites) { out.append("signedWrite") }
        return out.isEmpty ? "none" : out.joined(separator: ",")
    }
}

// MARK: - CBCentralManagerDelegate

extension ScooterLink: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: phase = .idle; note(.info, "Bluetooth on")
        case .poweredOff: phase = .bluetoothOff
        case .unauthorized: phase = .unauthorized
        case .unsupported: phase = .unsupported
        default: phase = .starting
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let isNew = peripherals[peripheral.identifier] == nil
        remember(peripheral, rssi: RSSI.intValue, advertisesService: services.contains(serviceUUID),
                 alreadyConnected: false, advName: advName)
        if isNew, NtorqGatt.looksLikeCluster(name: advName ?? peripheral.name) || services.contains(serviceUUID) {
            note(.info, "Candidate: \(advName ?? peripheral.name ?? "unnamed") RSSI \(RSSI) services \(services.map(\.uuidString))")
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedAt = Date()
        phase = .discovering
        note(.info, "Connected. Discovering all services…")
        peripheral.discoverServices(nil)   // all of them: the full map is research data
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        phase = .disconnected
        note(.error, "Connect failed: \(error?.localizedDescription ?? "unknown")")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        note(error == nil ? .info : .error, "Disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
        phase = .disconnected
        writer = nil
        connectedAt = nil
        updateKeepaliveTimer()
    }
}

// MARK: - CBPeripheralDelegate

extension ScooterLink: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { return note(.error, "Service discovery: \(error.localizedDescription)") }
        let services = peripheral.services ?? []
        if !services.contains(where: { $0.uuid == serviceUUID }) {
            note(.error, "TVS service \(NtorqGatt.service) NOT found on this device")
        }
        for s in services {
            note(.gatt, "Service \(s.uuid.uuidString)\(s.uuid == serviceUUID ? "  <- TVS" : "")")
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { return note(.error, "Characteristics of \(service.uuid): \(error.localizedDescription)") }
        for c in service.characteristics ?? [] {
            note(.gatt, "  Char \(c.uuid.uuidString) [\(Self.describe(c.properties))]")
            if c.uuid == writeUUID {
                writer = ClusterWriter(peripheral: peripheral, characteristic: c)
            }
            let listenable = c.properties.contains(.notify) || c.properties.contains(.indicate)
            // Subscribe to the TVS notify characteristic. Other notifiers in the TVS service
            // are subscribed too, since we're mapping what this cluster actually sends.
            if listenable, c.uuid == notifyUUID || service.uuid == serviceUUID {
                peripheral.setNotifyValue(true, for: c)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error {
            // Insufficient authentication/encryption here means the cluster wants iOS pairing.
            return note(.error, "Subscribe \(c.uuid.uuidString) failed: \(error.localizedDescription)")
        }
        phase = .listening
        note(.info, "Listening on \(c.uuid.uuidString) (notifying=\(c.isNotifying))")
        updateKeepaliveTimer()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let error { return note(.error, "Value \(c.uuid.uuidString): \(error.localizedDescription)") }
        guard let data = c.value else { return }
        let frame = InboundFrame([UInt8](data))
        frameCount += 1
        if case .challenge = frame.kind { challengeCount += 1 }
        let shape = frame.isWellFormed ? "" : "  [len \(frame.bytes.count), not 20/0xFF]"
        let src = c.uuid == notifyUUID ? "" : " via \(c.uuid.uuidString)"
        note(.frame, "\(frame.label)\(src): \(frame.hex)\(shape)")
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        // Only called for with-response sends.
        if let error { note(.error, "Send to \(c.uuid.uuidString) failed: \(error.localizedDescription)") }
    }
}
