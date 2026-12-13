import CallKit
import CoreBluetooth
import Foundation
import NtorqProtocol

/// Bluetooth link to the TVS dashboard.
///
/// - Reconnects by itself: on launch, after a drop, and (via iOS state restoration) when the
///   scooter comes back in range while the app is in the background.
/// - Keepalive every 2 s keeps the link up.
/// - Text/navigation is re-sent every second, text lines first, then the control frame that
///   makes the dashboard redraw.
/// All sending goes through `ClusterWriter`, which can only send `Outbound` messages.
final class ScooterLink: NSObject, ObservableObject {

    enum Phase: Equatable {
        case starting, bluetoothOff, unauthorized, unsupported
        case idle, scanning, waiting, connecting(String), settingUp, connected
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

    enum TextMode: String, CaseIterable, Identifiable {
        case navigation = "Navigation"
        case message = "Message"
        var id: String { rawValue }
    }

    struct DashboardMessage: Equatable {
        var line1 = "HELLO"
        var line2 = "FROM IPHONE"
        var arrow: Arrow = .straight
        var distanceMeters = 200
        var mode: TextMode = .navigation
        var etaMinutes = 0
        var remainingMeters = 0

        func sameInstruction(as other: DashboardMessage?) -> Bool {
            guard let other else { return false }
            return line1 == other.line1 && line2 == other.line2 && arrow == other.arrow && mode == other.mode
        }
    }

    // MARK: Published state

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var connectedName: String?
    @Published private(set) var connectedSince: Date?
    @Published private(set) var found: [Found] = []
    @Published private(set) var log: [Entry] = []
    @Published private(set) var receivedCount = 0
    @Published private(set) var sentCount = 0
    @Published private(set) var sendErrors = 0
    @Published private(set) var lastDropAfter: TimeInterval?
    @Published private(set) var showing: DashboardMessage?

    // Live scooter data (kept after disconnect as "last known").
    @Published private(set) var speedometer: Speedometer?
    @Published private(set) var engine: EngineData?
    @Published private(set) var status: VehicleStatus?
    @Published private(set) var dataUpdatedAt: Date?

    @Published var showAllDevices = false
    @Published var keepaliveEnabled = true {
        didSet {
            guard keepaliveEnabled != oldValue else { return }
            note(.info, "Keepalive \(keepaliveEnabled ? "on" : "off")")
            restartKeepalive()
        }
    }
    /// Connect automatically to the saved scooter on launch and after drops.
    @Published var autoConnect = UserDefaults.standard.object(forKey: "autoConnect") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoConnect, forKey: "autoConnect")
            if autoConnect { connectToSaved() }
        }
    }
    @Published var callAlertsEnabled = UserDefaults.standard.object(forKey: "callAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(callAlertsEnabled, forKey: "callAlerts") }
    }
    @Published var callAlertMode: TextMode = TextMode(rawValue: UserDefaults.standard.string(forKey: "callAlertMode") ?? "") ?? .navigation {
        didSet { UserDefaults.standard.set(callAlertMode.rawValue, forKey: "callAlertMode") }
    }

    /// Called when the link goes down (used to remember where the scooter was parked).
    var onDisconnected: (() -> Void)?
    /// Called when the link comes up.
    var onConnected: (() -> Void)?

    // MARK: Private

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var target: CBPeripheral?
    private var writer: ClusterWriter?
    private var keepaliveTimer: Timer?
    private var dashboardTimer: Timer?
    private var keepaliveTicks = 0
    private var dashboardTicks = 0
    /// Newest message per slot; text and control ahead of keepalive.
    private var pending: [Outbound] = []
    private var pendingLog: Set<String> = []
    private var lastById: [UInt8: [UInt8]] = [:]
    /// The user tapped Disconnect: don't reconnect until they tap Connect again.
    private var userDisconnected = false

    /// Last-known scooter health, kept on disk so the health card isn't blank after the
    /// app is relaunched or reinstalled (the live readings otherwise live only in memory).
    private struct HealthSnapshot: Codable {
        var speedometer: Speedometer?
        var engine: EngineData?
        var status: VehicleStatus?
        var updatedAt: Date?
    }
    private static let healthKey = "lastHealth"
    private var lastHealthSaved = Date.distantPast

    private let serviceUUID = CBUUID(string: NtorqGatt.service)
    private let notifyUUID = CBUUID(string: NtorqGatt.notify)
    private let writeUUID = CBUUID(string: NtorqGatt.write)
    private static let restoreId = "ntorq-companion-central"
    private let callObserver = CXCallObserver()
    private var beforeCall: DashboardMessage??

    private var savedScooterId: UUID? {
        get { UserDefaults.standard.string(forKey: "savedScooterId").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "savedScooterId") }
    }

    var hasSavedScooter: Bool { savedScooterId != nil }
    var isConnected: Bool { phase == .connected }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreId])
        callObserver.setDelegate(self, queue: nil)
        loadHealth()
    }

    // MARK: - Last-known health (persisted)

    private func loadHealth() {
        guard let data = UserDefaults.standard.data(forKey: Self.healthKey),
              let snap = try? JSONDecoder().decode(HealthSnapshot.self, from: data) else { return }
        speedometer = snap.speedometer
        engine = snap.engine
        status = snap.status
        dataUpdatedAt = snap.updatedAt
    }

    /// Writes the latest readings to disk, at most every 15 s while connected and always on
    /// disconnect, so what the rider last saw is there the next time they open the app.
    private func saveHealth(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastHealthSaved) > 15 else { return }
        lastHealthSaved = Date()
        let snap = HealthSnapshot(speedometer: speedometer, engine: engine, status: status, updatedAt: dataUpdatedAt)
        if let data = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(data, forKey: Self.healthKey) }
    }

    var visibleDevices: [Found] {
        let list = showAllDevices ? found : found.filter(\.likely)
        return list.sorted { ($0.likely ? 1 : 0, $0.rssi) > ($1.likely ? 1 : 0, $1.rssi) }
    }

    // MARK: - Connection

    /// Manual "Connect": reconnect to the saved scooter, or search for one.
    func connectTapped() {
        userDisconnected = false
        if hasSavedScooter { connectToSaved() } else { startScan() }
    }

    /// Asks iOS to connect to the saved scooter. The request never times out: iOS connects
    /// as soon as the scooter is in range, even while the app is in the background.
    private func connectToSaved() {
        guard central.state == .poweredOn, !userDisconnected, let id = savedScooterId else { return }
        switch phase {
        case .connected, .settingUp, .connecting, .waiting: return
        default: break
        }
        let known = central.retrievePeripherals(withIdentifiers: [id]).first
            ?? central.retrieveConnectedPeripherals(withServices: [serviceUUID]).first { $0.identifier == id }
        guard let p = known else { return startScan() }
        peripherals[id] = p
        target = p
        p.delegate = self
        phase = .waiting
        note(.info, "Waiting for your scooter…")
        central.connect(p)
    }

    func startScan() {
        guard central.state == .poweredOn else { return }
        userDisconnected = false
        found.removeAll()
        for p in central.retrieveConnectedPeripherals(withServices: [serviceUUID]) {
            remember(p, rssi: 0, advertisesService: true, alreadyConnected: true)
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
        userDisconnected = false
        target = p
        p.delegate = self
        let name = found.first { $0.id == id }?.name ?? p.name ?? "scooter"
        phase = .connecting(name)
        note(.info, "Connecting to \(name)")
        central.connect(p)
    }

    /// Stops connecting/connected. Auto-connect stays off until the user taps Connect.
    func disconnect() {
        userDisconnected = true
        if showing != nil { stopShowing() }
        central.stopScan()
        if let p = target { central.cancelPeripheralConnection(p) }
        if !isConnected { phase = .idle }
    }

    func forgetScooter() {
        disconnect()
        savedScooterId = nil
        phase = .idle
    }

    // MARK: - Dashboard text

    func show(_ message: DashboardMessage) {
        guard isConnected else { return }
        let isNew = showing == nil
        showing = message
        dashboardTicks = 0
        note(.info, "\(isNew ? "Showing" : "Updated"): \"\(DashboardText.sanitize(message.line1))\" / \"\(DashboardText.sanitize(message.line2))\"")
        dashboardTimer?.invalidate()
        sendDashboard()
        // Navigation: control frame every 1.5 s like the official app. Message rows: every 1 s.
        let interval = message.mode == .navigation ? 1.5 : 1.0
        dashboardTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.sendDashboard()
        }
    }

    /// Live navigation: distance changes update silently; new instructions go out at once.
    func showLive(_ message: DashboardMessage) {
        guard isConnected, beforeCall == nil else { return }
        if message.sameInstruction(as: showing) {
            showing = message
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
        let logThis = dashboardTicks == 0
        switch msg.mode {
        case .navigation:
            // Text only when it changes (plus once more, and every ~15 s as a safety net).
            // Re-sending text every tick made the dashboard redraw the text alone, without the
            // distance and arrow, so they flickered or went missing.
            let sendText = dashboardTicks < 2 || dashboardTicks % 10 == 0
            if sendText {
                send(.navText(msg.line1, .primary), log: logThis)
                if rows == 2 { send(.navText(msg.line2, .secondary), log: logThis) }
            }
            // The control frame carries distance/arrow and keeps navigation open.
            send(.navControl(NavControl(distanceMeters: msg.distanceMeters, etaMinutes: msg.etaMinutes,
                                        remainingMeters: msg.remainingMeters, arrow: msg.arrow,
                                        rows: rows, active: true)), log: logThis)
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
        send(.keepalive(Date()), log: keepaliveTicks % 30 == 0)
        keepaliveTicks += 1
    }

    // MARK: - Sending

    private func send(_ message: Outbound, log logIt: Bool) {
        guard writer != nil else { return }
        pending.removeAll { $0.slot == message.slot }
        if case .keepalive = message {
            pending.append(message)
        } else if let k = pending.firstIndex(where: { if case .keepalive = $0 { return true } else { return false } }) {
            pending.insert(message, at: k)
        } else {
            pending.append(message)
        }
        if logIt { pendingLog.insert(message.slot) }
        drain()
    }

    /// Sends as much as iOS takes now; the rest goes when iOS calls `peripheralIsReady`.
    private func drain() {
        guard let writer else { return }
        while !pending.isEmpty, writer.canSend {
            let message = pending.removeFirst()
            let bytes = writer.send(message)
            sentCount += 1
            if pendingLog.remove(message.slot) != nil {
                note(.sent, "Sent \(message.name): \(InboundFrame(bytes).hex)")
            }
        }
    }

    // MARK: - Log

    func clearLog() {
        log.removeAll()
        lastById.removeAll()
        receivedCount = 0
        sentCount = 0
        sendErrors = 0
    }

    func exportText() -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let header = "# Ntorq Companion log\n# received=\(receivedCount) sent=\(sentCount) errors=\(sendErrors)\n# received messages are logged only when their content changes\n"
        return header + log.map { e in
            let el = e.elapsed.map { String(format: "%.2f", $0) } ?? "-"
            return "\(fmt.string(from: e.time))\t+\(el)s\t\(e.kind.rawValue)\t\(e.text)"
        }.joined(separator: "\n")
    }

    private func note(_ kind: Entry.Kind, _ text: String) {
        let now = Date()
        log.append(Entry(time: now, elapsed: connectedSince.map { now.timeIntervalSince($0) }, kind: kind, text: text))
        if log.count > 3000 { log.removeFirst(log.count - 3000) }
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
        let wasConnected = isConnected
        keepaliveTimer?.invalidate(); keepaliveTimer = nil
        dashboardTimer?.invalidate(); dashboardTimer = nil
        showing = nil
        pending.removeAll()
        pendingLog.removeAll()
        if wasConnected { lastDropAfter = connectedSince.map { Date().timeIntervalSince($0) } }
        note(reason == nil ? .info : .error, "Disconnected" + (reason.map { ": \($0)" } ?? ""))
        writer = nil
        connectedSince = nil
        connectedName = nil
        phase = .idle
        if wasConnected { saveHealth(force: true); onDisconnected?() }
        // Ask iOS to reconnect whenever the scooter is back (no timeout, works in background).
        if autoConnect, !userDisconnected { connectToSaved() }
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

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        // iOS relaunched the app in the background for the scooter connection.
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for p in restored {
            peripherals[p.identifier] = p
            p.delegate = self
            target = p
        }
        note(.info, "Restored by iOS (\(restored.count) device)")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if let p = target, p.state == .connected, !isConnected {
                centralManager(central, didConnect: p)          // restored while connected
            } else if let p = target, p.state == .connecting {
                phase = .waiting                                // restored pending connection
            } else if !isConnected {
                phase = .idle
                if autoConnect { connectToSaved() }
            }
        case .poweredOff:
            if isConnected { linkDropped("Bluetooth turned off") }
            phase = .bluetoothOff
        case .unauthorized: phase = .unauthorized
        case .unsupported: phase = .unsupported
        default: break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        remember(peripheral, rssi: RSSI.intValue, advertisesService: services.contains(serviceUUID),
                 alreadyConnected: false, advName: advName)
        if phase == .scanning, peripheral.identifier == savedScooterId {
            connect(id: peripheral.identifier)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedSince = Date()
        lastById.removeAll()          // so the first readings after reconnecting always come through
        target = peripheral
        peripheral.delegate = self
        phase = .settingUp
        note(.info, "Connected. Setting up…")
        peripheral.discoverServices([serviceUUID])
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
        guard let svc = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            return note(.error, "This device has no TVS dashboard service")
        }
        peripheral.discoverCharacteristics([writeUUID, notifyUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { return note(.error, "Characteristics: \(error.localizedDescription)") }
        for c in service.characteristics ?? [] {
            note(.gatt, "Char \(c.uuid.uuidString) [\(Self.describe(c.properties))]")
            if c.uuid == writeUUID { writer = ClusterWriter(peripheral: peripheral, characteristic: c) }
            if c.uuid == notifyUUID { peripheral.setNotifyValue(true, for: c) }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error { return note(.error, "Could not listen: \(error.localizedDescription)") }
        guard c.uuid == notifyUUID, phase != .connected else { return }
        phase = .connected
        connectedName = peripheral.name ?? found.first { $0.id == peripheral.identifier }?.name ?? "Scooter"
        savedScooterId = peripheral.identifier
        note(.info, "Ready")
        restartKeepalive()
        onConnected?()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let error { return note(.error, "Receive: \(error.localizedDescription)") }
        guard let data = c.value else { return }
        let bytes = [UInt8](data)
        receivedCount += 1
        let id = bytes.count > 1 ? bytes[1] : 0
        guard lastById[id] != bytes else { return }      // ~30 frames/s, mostly repeats
        lastById[id] = bytes
        var changed = false
        if let s = Speedometer(bytes) { speedometer = s; dataUpdatedAt = Date(); changed = true }
        if let e = EngineData(bytes) { engine = e; dataUpdatedAt = Date(); changed = true }
        if let v = VehicleStatus(bytes) { status = v; changed = true }
        if changed { saveHealth() }
        note(.received, "Changed \(InboundFrame(bytes).label): \(InboundFrame(bytes).hex)")
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        drain()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let error {
            sendErrors += 1
            note(.error, "Send failed: \(error.localizedDescription)")
        }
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
            if let saved { show(saved) } else { stopShowing() }
        }
    }
}
