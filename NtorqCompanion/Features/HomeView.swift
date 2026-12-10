import MapKit
import NtorqProtocol
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    StatusCard()
                    HealthCard()
                    FindScooterCard()
                    NavigationLink { SendTextView() } label: {
                        HStack {
                            Image(systemName: "text.bubble.fill").foregroundStyle(Theme.accent)
                            Text("Send text to the dashboard").fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
                        }
                        .padding()
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Ntorq")
        }
    }
}

// MARK: - Connection status (connects by itself)

private struct StatusCard: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        Card(title: "Scooter") {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(status.color.opacity(0.18)).frame(width: 52, height: 52)
                    Image(systemName: status.icon).font(.title2).foregroundStyle(status.color)
                        .symbolEffect(.pulse, isActive: link.phase == .waiting || link.phase == .scanning)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title).font(.title3.weight(.semibold))
                    Text(status.detail).font(.subheadline).foregroundStyle(Theme.secondary)
                }
            }
            if let s = link.speedometer, link.isConnected {
                HStack {
                    Stat(value: "\(s.speedKph)", label: "km/h")
                    Stat(value: String(format: "%.1f", s.distanceKm), label: "km (as on dashboard)")
                }
            }
            button
            if link.phase == .scanning || (link.phase == .idle && !link.hasSavedScooter && !link.found.isEmpty) {
                DeviceList()
            }
        }
    }

    @ViewBuilder private var button: some View {
        switch link.phase {
        case .idle:
            Button { link.connectTapped() } label: {
                Label(link.hasSavedScooter ? "Connect" : "Find my scooter", systemImage: "antenna.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        case .scanning:
            Button { link.stopScan() } label: { Text("Stop searching").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
        case .waiting, .connecting, .settingUp, .connected:
            Button(role: .destructive) { link.disconnect() } label: {
                Text(link.isConnected ? "Disconnect" : "Stop waiting").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
        default:
            EmptyView()
        }
    }

    private var status: (icon: String, color: Color, title: String, detail: String) {
        switch link.phase {
        case .starting:
            return ("hourglass", Theme.secondary, "Starting…", "Getting Bluetooth ready.")
        case .bluetoothOff:
            return ("exclamationmark.triangle.fill", Theme.warning, "Bluetooth is off", "Turn on Bluetooth in Control Centre.")
        case .unauthorized:
            return ("lock.fill", Theme.warning, "Bluetooth not allowed", "Settings → Ntorq Companion → Bluetooth.")
        case .unsupported:
            return ("xmark.octagon.fill", Theme.error, "Not supported", "This device has no Bluetooth LE.")
        case .idle:
            if link.hasSavedScooter {
                return ("scooter", Theme.secondary, "Not connected",
                        link.autoConnect ? "Tap Connect, or turn auto-connect on in Settings." : "Auto-connect is off. Tap Connect.")
            }
            return ("scooter", Theme.secondary, "No scooter yet",
                    "Close TVS Connect, turn the ignition ON, then tap Find my scooter.")
        case .waiting:
            return ("antenna.radiowaves.left.and.right", Theme.accent, "Waiting for scooter",
                    "Connects by itself when the ignition is on and you're nearby, even with the app in the background.")
        case .scanning:
            return ("magnifyingglass", Theme.accent, "Searching…", "Tap your scooter below (usually TVS + numbers).")
        case .connecting(let name):
            return ("arrow.triangle.2.circlepath", Theme.accent, "Connecting…", name)
        case .settingUp:
            return ("gearshape.2", Theme.accent, "Setting up…", "Almost there.")
        case .connected:
            let since = link.connectedSince.map { " · since \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
            return ("checkmark.circle.fill", Theme.success, "Connected", (link.connectedName ?? "Scooter") + since)
        }
    }
}

// MARK: - Health

private struct HealthCard: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        Card(title: "Scooter health") {
            if link.speedometer == nil && link.engine == nil {
                Text("Connect once with the ignition on to read battery, engine temperature and fuel.")
                    .font(.footnote).foregroundStyle(Theme.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    if let e = link.engine {
                        HealthTile(icon: "minus.plus.batteryblock.fill", title: "Battery",
                                   value: String(format: "%.1f V", e.batteryVolts), level: HealthRules.battery(e.batteryVolts),
                                   note: batteryNote(e.batteryVolts))
                        HealthTile(icon: "thermometer.medium", title: "Engine",
                                   value: "\(e.engineTempC) °C", level: HealthRules.engineTemp(e.engineTempC),
                                   note: e.engineTempC < 50 ? "Cold" : "Normal range")
                    }
                    if let s = link.speedometer {
                        HealthTile(icon: "fuelpump.fill", title: "Fuel",
                                   value: "\(s.fuelBars)/6 bars", level: HealthRules.fuel(s.fuelBars),
                                   note: s.fuelBars <= 1 ? "Refuel soon" : "OK")
                    }
                    if let st = link.status {
                        HealthTile(icon: "wrench.and.screwdriver.fill", title: "Service",
                                   value: st.serviceDue ? "Due" : "OK", level: st.serviceDue ? .attention : .good,
                                   note: st.serviceDue ? "Dashboard reminder is on" : "No reminder")
                        HealthTile(icon: "engine.combustion.fill", title: "Check engine",
                                   value: st.milBlinkCode == 0 ? "No fault" : "Code \(st.milBlinkCode)",
                                   level: st.milBlinkCode == 0 ? .good : .warning,
                                   note: st.milBlinkCode == 0 ? "ECU reports no fault" : "Show this code at service")
                    }
                    if let e = link.engine {
                        HealthTile(icon: "wind", title: "Intake air", value: "\(e.intakeAirC) °C", level: .good,
                                   note: "\(e.barometricKPa) kPa air pressure")
                    }
                }
                if let t = link.dataUpdatedAt {
                    Text(link.isConnected ? "Live" : "Last known · \(t.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(link.isConnected ? Theme.success : Theme.secondary)
                }
            }
        }
    }

    private func batteryNote(_ v: Double) -> String {
        if v >= 13.3 { return "Charging (engine on)" }
        if v >= 12.4 { return "Good" }
        if v >= 11.9 { return "Weak, ride or charge" }
        return "Low, check battery"
    }
}

private struct HealthTile: View {
    let icon: String
    let title: String
    let value: String
    let level: HealthLevel
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon).foregroundStyle(color)
                Text(title).font(.caption.weight(.medium)).foregroundStyle(Theme.secondary)
            }
            Text(value).font(.title3.weight(.bold).monospacedDigit())
            Text(note).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(level == .good ? 0 : 0.6), lineWidth: 1))
    }

    private var color: Color {
        switch level {
        case .good: return Theme.success
        case .attention: return Theme.warning
        case .warning: return Theme.error
        }
    }
}

// MARK: - Find my scooter

private struct FindScooterCard: View {
    @EnvironmentObject private var link: ScooterLink
    @EnvironmentObject private var parking: ParkingTracker

    var body: some View {
        Card(title: "Find my scooter") {
            if link.isConnected {
                Label("With you: connected right now.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success).font(.subheadline)
            }
            if let spot = parking.spot {
                Map(initialPosition: .region(MKCoordinateRegion(center: spot.coordinate,
                                                                latitudinalMeters: 400, longitudinalMeters: 400))) {
                    Annotation("My scooter", coordinate: spot.coordinate) {
                        Image(systemName: "scooter")
                            .padding(8)
                            .background(Theme.accent, in: Circle())
                            .foregroundStyle(.white)
                    }
                    UserAnnotation()
                }
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .id(spot)

                HStack {
                    Stat(value: spot.time.formatted(date: .omitted, time: .shortened), label: "parked " + dayText(spot.time))
                    if let d = parking.distanceMeters {
                        Stat(value: d >= 1000 ? String(format: "%.1f km", d / 1000) : "\(Int(d)) m", label: "from you")
                    }
                }
                HStack {
                    Button { parking.walkThere() } label: {
                        Label("Walk there", systemImage: "figure.walk").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { parking.markHere() } label: { Text("Parked here").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
            } else {
                Text("When the scooter disconnects (you switch off and walk away), the app saves where you parked.")
                    .font(.footnote).foregroundStyle(Theme.secondary)
                Button { parking.markHere() } label: {
                    Label("Save parking spot now", systemImage: "mappin.and.ellipse").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            Text("The scooter has no GPS: this is where your phone was when it disconnected, not a live tracker.")
                .font(.caption2).foregroundStyle(Theme.secondary)
        }
        .onAppear { parking.startWatchingPhone() }
        .onDisappear { parking.stopWatchingPhone() }
    }

    private func dayText(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "today" : d.formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - Send text

struct SendTextView: View {
    var body: some View {
        ScrollView { SendCard().padding() }
            .background(Theme.background)
            .navigationTitle("Dashboard text")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DeviceList: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if link.visibleDevices.isEmpty {
                Text(link.phase == .scanning ? "Looking for TVS devices…" : "No TVS devices found.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(link.visibleDevices) { d in
                Button { link.connect(id: d.id) } label: {
                    HStack {
                        Image(systemName: d.likely ? "scooter" : "dot.radiowaves.left.and.right")
                            .frame(width: 28)
                        VStack(alignment: .leading) {
                            Text(d.name).fontWeight(d.likely ? .semibold : .regular)
                            Text(d.advertisesTvsService ? "TVS dashboard" : "Other device")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(signal(d.rssi)).font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Toggle("Show other Bluetooth devices", isOn: $link.showAllDevices)
                .font(.subheadline)
        }
    }

    private func signal(_ rssi: Int) -> String {
        switch rssi {
        case 0: return "Linked"
        case -65...0: return "Strong"
        case -80 ..< -65: return "Good"
        default: return "Weak / far"
        }
    }
}

// MARK: - 2. Send

private struct SendCard: View {
    @EnvironmentObject private var link: ScooterLink
    @State private var message = ScooterLink.DashboardMessage()

    private static let arrows: [(Arrow, String, String)] = [
        (.left, "arrow.turn.up.left", "Left"),
        (.slightLeft, "arrow.up.left", "Slight L"),
        (.straight, "arrow.up", "Straight"),
        (.slightRight, "arrow.up.right", "Slight R"),
        (.right, "arrow.turn.up.right", "Right"),
        (.uTurn, "arrow.uturn.down", "U-turn"),
        (.destination, "flag.checkered", "Arrive"),
    ]

    var body: some View {
        Card(title: "Show text on the dashboard") {
            Picker("Send as", selection: $message.mode) {
                ForEach(ScooterLink.TextMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(message.mode == .navigation
                 ? "Navigation: arrow + distance + text, like Google Maps directions."
                 : "Message: plain text rows, the channel used for caller name / notifications. Try this if Navigation shows nothing.")
                .font(.caption).foregroundStyle(.secondary)

            DashboardPreview(message: message, live: link.showing != nil)

            LineField(title: "Line 1", text: $message.line1, fits: DashboardText.line1Width)
            LineField(title: "Line 2 (optional)", text: $message.line2, fits: DashboardText.line2Width)

            if message.mode == .navigation {
            VStack(alignment: .leading, spacing: 6) {
                Text("Arrow").font(.subheadline.weight(.medium))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.arrows, id: \.0) { item in
                            let (arrow, symbol, label) = item
                            Button { message.arrow = arrow } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: symbol).font(.title3)
                                    Text(label).font(.caption2)
                                }
                                .frame(width: 64, height: 54)
                                .background(message.arrow == arrow ? Color.accentColor.opacity(0.2) : Theme.elevated,
                                            in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(message.arrow == arrow ? Color.accentColor : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Stepper(value: $message.distanceMeters, in: 0...9950, step: 50) {
                Text("Distance: **\(message.distanceMeters) m**")
            }
            }

            HStack {
                Text("Try:").font(.subheadline).foregroundStyle(.secondary)
                Button("HELLO") { message = .init(line1: "HELLO", line2: "FROM IPHONE", arrow: .straight, distanceMeters: 200, mode: message.mode) }
                Button("TAKE RIGHT") { message = .init(line1: "TAKE RIGHT", line2: "KANTIPATH", arrow: .right, distanceMeters: 300, mode: message.mode) }
            }
            .buttonStyle(.bordered).controlSize(.small)

            if link.showing == nil {
                Button { link.show(message) } label: {
                    Label("Show on dashboard", systemImage: "paperplane.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!link.isConnected || DashboardText.sanitize(message.line1).isEmpty)
            } else {
                HStack {
                    Button { link.show(message) } label: { Text("Update").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .disabled(message == link.showing)
                    Button(role: .destructive) { link.stopShowing() } label: { Text("Stop").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }

            Text(link.isConnected
                 ? "Repeated every second until you tap Stop."
                 : "Connect first.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .opacity(link.isConnected ? 1 : 0.6)
    }
}

private struct LineField: View {
    let title: String
    @Binding var text: String
    let fits: Int

    var body: some View {
        let cleaned = DashboardText.sanitize(text)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(cleaned.count)/\(fits)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(cleaned.count > fits ? .orange : .secondary)
            }
            TextField(title, text: $text)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .onChange(of: text) { _, new in
                    if new.count > DashboardText.maxBytes { text = String(new.prefix(DashboardText.maxBytes)) }
                }
            if cleaned.count > fits {
                Text("The dashboard shows about \(fits) characters on this line; extra may be cut off.")
                    .font(.caption).foregroundStyle(.orange)
            } else if cleaned != text.trimmingCharacters(in: .whitespaces), !text.isEmpty {
                Text("Will be sent as \"\(cleaned)\" (dashboard can only show A–Z, 0–9, + - < > ^).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading) {
            Text(value).font(.title2.weight(.bold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Card

struct Card<Content: View>: View {
    let step: Int?
    let title: String
    @ViewBuilder var content: Content

    init(step: Int? = nil, title: String, @ViewBuilder content: () -> Content) {
        self.step = step
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if let step {
                    Text("\(step)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Theme.accent, in: Circle())
                }
                Text(title).font(.headline)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}
