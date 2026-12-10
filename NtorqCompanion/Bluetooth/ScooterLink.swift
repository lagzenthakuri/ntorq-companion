import CallKit
import CoreBluetooth
import Foundation
import NtorqProtocol

/// Bluetooth link to the TVS dashboard.
///
/// Connect → keepalive every 2 s (keeps the link up) → optionally show text, sent the
/// way the official app sends navigation: a control frame plus text lines every 1.5 s.
/// All sending goes through `ClusterWriter`, which can only send `Outbound` messages.
final class ScooterLink: NSObject, ObservableObject {

    enum Phase: Equatable {
        case starting, bluetoothOff, unauthorized, unsupported
        case idle, scanning, connecting(String), settingUp, connected, disconnected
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
        enum Kind: String { case info, gatt, received, sent, error }
        let id = UUID()
        let time: Date
        let elapsed: TimeInterval?
        let kind: Kind
        let text: String

        var display: String {
            (elapsed.map { String(format: "+%.1fs  ", $0) } ?? "") + text
        }
    }

    /// How text is sent to the dashboard.
    enum TextMode: String, CaseIterable, Identifiable {
        case navigation = "Navigation"
        case message = "Message"
        var id: String { rawValue }
    }

    /// What the user wants on the dashboard.
    struct DashboardMessage: Equatable {
        var line1 = "HELLO"
        var line2 = "FROM IPHONE"
        var arrow: Arrow = .straight
        var distanceMeters = 200
        var mode: TextMode = .navigation
        var etaMinutes = 0
        var remainingMeters = 0

        /// Same text and arrow (distance may differ).
        func sameInstruction(as other: DashboardMessage?) -> Bool {
            guard let other else { return false }
            return line1 == other.line1 && line2 == other.line2 && arrow == other.arrow && mode == other.mode
        }
    }

    // MARK: Published state

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var connectedName: String?
    @Published private(set) var found: [Found] = []
    @Published private(set) var log: [Entry] = []
    @Published private(set) var receivedCount = 0
    @Published private(set) var sentCount = 0
    @Published private(set) var recentReceived: [(time: Date, frame: InboundFrame)] = []
    /// Latest decoded speedometer frame.
    @Published private(set) var speedometer: Speedometer?
    /// Sends the dashboard confirmed / refused.
    @Published private(set) var acceptedCount = 0
    @Published private(set) var rejectedCount = 0
    @Published private(set) var lastRejection: String?
    @Published private(set) var lastDropAfter: TimeInterval?
    /// The message currently being shown on the dashboard, or nil.
    @Published private(set) var showing: DashboardMessage?
    @Published var showAllDevices = false
    /// Show "INCOMING CALL" on the dashboard while the phone rings.
    @Published var callAlertsEnabled = UserDefaults.standard.object(forKey: "callAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(callAlertsEnabled, forKey: "callAlerts") }
    }
    @Published var callAlertMode: TextMode = TextMode(rawValue: UserDefaults.standard.string(forKey: "callAlertMode") ?? "") ?? .navigation {
        didSet { UserDefaults.standard.set(callAlertMode.rawValue, forKey: "callAlertMode") }
    }
    /// On by default: without it the dashboard drops the link.
    @Published var keepaliveEnabled = true {
        didSet {
            guard keepaliveEnabled != oldValue else { return }
            note(.info, "Keepalive \(keepaliveEnabled ? "on" : "off")")
            restartKeepalive()
        }
    }

    // MARK: Private

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var target: CBPeripheral?
    private var writer: ClusterWriter?
    private var connectedAt: Date?
    private var keepaliveTimer: Timer?
    private var dashboardTimer: Timer?
    private var keepaliveTicks = 0
    private var dashboardTicks = 0
    /// One send at a time; newer messages replace older ones of the same slot.
    private var pending: [Outbound] = []
    private var inFlight: (message: Outbound, logIt: Bool, at: Date)?
    private var pendingLog: Set<String> = []
    /// Last bytes seen per inbound data id, to log only changes.
    private var lastById: [UInt8: [UInt8]] = [:]

    private let serviceUUID = CBUUID(string: NtorqGatt.service)
    private let notifyUUID = CBUUID(string: NtorqGatt.notify)
    private let writeUUID = CBUUID(string: NtorqGatt.write)
    private let savedScooterKey = "savedScooterId"
    private let callObserver = CXCallObserver()
    /// Set while a call alert is on screen: what to restore afterwards (inner nil = nothing).
    private var beforeCall: DashboardMessage??

    private var savedScooterId: UUID? {
        get { UserDefaults.standard.string(forKey: savedScooterKey).flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: savedScooterKey) }
    }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        callObserver.setDelegate(self, queue: nil)
    }

    var isConnected: Bool { phase == .connected }

    var visibleDevices: [Found] {
        let list = showAllDevices ? found : found.filter(\.likely)
        return list.sorted { ($0.likely ? 1 : 0, $0.rssi) > ($1.likely ? 1 : 0, $1.rssi) }
    }

    // MARK: - Connection actions

    /// Starts searching. Reconnects on its own to the scooter used last time.
    func startScan() {
        guard central.state == .poweredOn else { return }
        found.removeAll()
        for p in central.retrieveConnectedPeripherals(withServices: [serviceUUID]) {
            remember(p, rssi: 0, advertisesService: true, alreadyConnected: true)
            note(.info, "Already linked to this iPhone: \(p.name ?? "unnamed")")
            if p.identifier == savedScooterId { return connect(id: p.identifier) }
        }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        phase = .scanning
        note(.info, "Searching…")
    }

    func stopScan() {
        central.stopScan()
        if phase == .scanning { phase = .idle }
    }

    func connect(id: UUID) {
        guard let p = peripherals[id] else { return }
        central.stopScan()
        target = p
        p.delegate = self
        let name = found.first { $0.id == id }?.name ?? p.name ?? "scooter"
        phase = .connecting(name)
        note(.info, "Connecting to \(name)")
        central.connect(p)
    }

    func disconnect() {
        if showing != nil { stopShowing() }
        if let p = target { central.cancelPeripheralConnection(p) }
    }

    func forgetScooter() { savedScooterId = nil }

    // MARK: - Dashboard text

    /// Shows (or updates) a message. It is re-sent every 1.5 s until `stopShowing()`.
    func show(_ message: DashboardMessage) {
        guard isConnected else { return }
        let isNew = showing == nil
        showing = message
        dashboardTicks = 0
        note(.info, "\(isNew ? "Showing" : "Updated"): \"\(DashboardText.sanitize(message.line1))\" / \"\(DashboardText.sanitize(message.line2))\", arrow \(message.arrow), \(message.distanceMeters) m")
        dashboardTimer?.invalidate()
        sendDashboard()
        dashboardTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.sendDashboard()
        }
    }

    /// For live navigation: updates distance silently, and logs only when the instruction changes.
    func showLive(_ message: DashboardMessage) {
        guard isConnected, beforeCall == nil else { return }
        if message.sameInstruction(as: showing) {
            showing = message           // picked up on the next 1.5 s tick
        } else {
            show(message)
        }
    }

    func stopShowing() {
        dashboardTimer?.invalidate()
        dashboardTimer = nil
        guard let was = showing else { return }
        showing = nil
        switch was.mode {
        case .navigation:
            send(.navControl(.stop), log: true)
        case .message:
            send(.messageRow("", .row1), log: true)
            send(.messageRow("", .row2), log: true)
        }
        note(.info, "Stopped showing text")
    }

    private func sendDashboard() {
        guard let msg = showing else { return }
        let line2 = DashboardText.sanitize(msg.line2)
        let rows = line2.isEmpty ? 1 : 2
        let logThis = dashboardTicks == 0          // log the first send of each message only
        switch msg.mode {
        case .navigation:
            send(.navControl(NavControl(distanceMeters: msg.distanceMeters, etaMinutes: msg.etaMinutes,
                                        remainingMeters: msg.remainingMeters, arrow: msg.arrow,
                                        rows: rows, active: true)), log: logThis)
            send(.navText(msg.line1, .primary), log: logThis)
            if rows == 2 { send(.navText(msg.line2, .secondary), log: logThis) }
        case .message:
            send(.messageRow(msg.line1, .row1), log: logThis)
            if rows == 2 { send(.messageRow(msg.line2, .row2), log: logThis) }
        }
        dashboardTicks += 1
    }

    // MARK: - Keepalive

    private func restartKeepalive() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
        guard keepaliveEnabled, writer != nil, isConnected else { return }
        keepaliveTicks = 0
        sendKeepalive()
        keepaliveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.sendKeepalive()
        }
    }

    private func sendKeepalive() {
        send(.keepalive(Date()), log: keepaliveTicks % 15 == 0)   // log every 30 s
        keepaliveTicks += 1
    }

    // MARK: - Sending

    /// Queues a message. Only one is on the air at a time; the dashboard confirms each.
    private func send(_ message: Outbound, log logIt: Bool) {
        guard writer != nil else { return }
        pending.removeAll { $0.slot == message.slot }
        pending.append(message)
        if logIt { pendingLog.insert(message.slot) }
        pump()
    }

    private func pump() {
        if let f = inFlight, Date().timeIntervalSince(f.at) > 2 {
            note(.error, "No reply from dashboard for \(f.message.name) after 2 s")
            inFlight = nil
        }
        guard inFlight == nil, let writer, !pending.isEmpty else { return }
        let message = pending.removeFirst()
        let logIt = pendingLog.remove(message.slot) != nil
        let bytes = writer.send(message)
        inFlight = (message, logIt, Date())
        sentCount += 1
        if logIt { note(.sent, "Sent \(message.name): \(InboundFrame(bytes).hex)") }
    }

    private func finishSend(error: Error?) {
        guard let f = inFlight else { return }
        inFlight = nil
        if let error {
            rejectedCount += 1
            lastRejection = "\(f.message.name): \(error.localizedDescription)"
            note(.error, "Dashboard refused \(f.message.name): \(error.localizedDescription)")
        } else {
            acceptedCount += 1
            if f.logIt { note(.info, "Dashboard accepted \(f.message.name)") }
        }
        pump()
    }

    // MARK: - Log

    func clearLog() {
        log.removeAll()
        recentReceived.removeAll()
        lastById.removeAll()
        receivedCount = 0
        sentCount = 0
        acceptedCount = 0
        rejectedCount = 0
        lastRejection = nil
    }

    func exportText() -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let header = "# Ntorq Companion log\n# received=\(receivedCount) sent=\(sentCount) accepted=\(acceptedCount) refused=\(rejectedCount)\n# received messages are logged only when their content changes\n"
        return header + log.map { e in
            let el = e.elapsed.map { String(format: "%.2f", $0) } ?? "-"
            return "\(fmt.string(from: e.time))\t+\(el)s\t\(e.kind.rawValue)\t\(e.text)"
        }.joined(separator: "\n")
    }

    private func note(_ kind: Entry.Kind, _ text: String) {
        let now = Date()
        log.append(Entry(time: now, elapsed: connectedAt.map { now.timeIntervalSince($0) }, kind: kind, text: text))
        if log.count > 5000 { log.removeFirst(log.count - 5000) }
    }

    private func remember(_ p: CBPeripheral, rssi: Int, advertisesService: Bool, alreadyConnected: Bool, advName: String? = nil) {
        peripherals[p.identifier] = p
        let name = advName ?? p.name ?? "Unnamed device"
        if let i = found.firstIndex(where: { $0.id == p.identifier }) {
            found[i].rssi = rssi
            found[i].name = name
            found[i].advertisesTvsService = found[i].advertisesTvsService || advertisesService
        } else {
            found.append(Found(id: p.identifier, name: name, rssi: rssi,
                               advertisesTvsService: advertisesService, alreadyConnected: alreadyConnected))
        }
    }

    private func linkDropped(_ reason: String?) {
        keepaliveTimer?.invalidate(); keepaliveTimer = nil
        dashboardTimer?.invalidate(); dashboardTimer = nil
        showing = nil
        pending.removeAll()
        pendingLog.removeAll()
        inFlight = nil
        lastDropAfter = connectedAt.map { Date().timeIntervalSince($0) }
        note(reason == nil ? .info : .error, "Disconnected" + (reason.map { ": \($0)" } ?? ""))
        writer = nil
        connectedAt = nil
        connectedName = nil
        phase = .disconnected
    }

    private static func describe(_ props: CBCharacteristicProperties) -> String {
        var out: [String] = []
        if props.contains(.read) { out.append("read") }
        if props.contains(.write) { out.append("write") }
        if props.contains(.writeWithoutResponse) { out.append("writeNoResp") }
        if props.contains(.notify) { out.append("notify") }
        if props.contains(.indicate) { out.append("indicate") }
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
        remember(peripheral, rssi: RSSI.intValue, advertisesService: services.contains(serviceUUID),
                 alreadyConnected: false, advName: advName)
        if phase == .scanning, peripheral.identifier == savedScooterId {
            note(.info, "Found your scooter again")
            connect(id: peripheral.identifier)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedAt = Date()
        phase = .settingUp
        note(.info, "Connected. Setting up…")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        linkDropped("could not connect (\(error?.localizedDescription ?? "unknown"))")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        linkDropped(error?.localizedDescription)
    }
}

// MARK: - CBPeripheralDelegate

extension ScooterLink: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { return note(.error, "Service discovery: \(error.localizedDescription)") }
        let services = peripheral.services ?? []
        if !services.contains(where: { $0.uuid == serviceUUID }) {
            note(.error, "This device has no TVS dashboard service")
        }
        for s in services {
            note(.gatt, "Service \(s.uuid.uuidString)\(s.uuid == serviceUUID ? "  (TVS)" : "")")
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
            if listenable, c.uuid == notifyUUID || service.uuid == serviceUUID {
                peripheral.setNotifyValue(true, for: c)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error {
            return note(.error, "Could not listen to \(c.uuid.uuidString): \(error.localizedDescription)")
        }
        guard c.uuid == notifyUUID, phase != .connected else { return }
        phase = .connected
        connectedName = found.first { $0.id == peripheral.identifier }?.name ?? peripheral.name
        savedScooterId = peripheral.identifier
        note(.info, "Ready")
        restartKeepalive()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let error { return note(.error, "Receive \(c.uuid.uuidString): \(error.localizedDescription)") }
        guard let data = c.value else { return }
        let bytes = [UInt8](data)
        receivedCount += 1
        // A full speedometer update arrives ~7 times a second; only act on changes.
        let id = bytes.count > 1 ? bytes[1] : 0
        guard lastById[id] != bytes else { return }
        lastById[id] = bytes
        let frame = InboundFrame(bytes)
        if let s = Speedometer(bytes) { speedometer = s }
        recentReceived.insert((Date(), frame), at: 0)
        if recentReceived.count > 5 { recentReceived.removeLast() }
        let shape = frame.isWellFormed ? "" : "  [len \(frame.bytes.count), not 20/0xFF]"
        note(.received, "Changed \(frame.label): \(frame.hex)\(shape)")
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        finishSend(error: error)
    }
}

// MARK: - Incoming calls

extension ScooterLink: CXCallObserverDelegate {
    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        let ringing = !call.isOutgoing && !call.hasConnected && !call.hasEnded
        if ringing {
            guard callAlertsEnabled, isConnected, beforeCall == nil else { return }
            beforeCall = .some(showing)
            note(.info, "Incoming call")
            show(DashboardMessage(line1: "INCOMING", line2: "CALL", arrow: .straight,
                                  distanceMeters: 0, mode: callAlertMode))
        } else if let saved = beforeCall {
            beforeCall = nil
            note(.info, "Call answered or ended")
            if let saved { show(saved) } else { stopShowing() }
        }
    }
}
