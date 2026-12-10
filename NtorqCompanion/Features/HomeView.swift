import SwiftUI
import NtorqProtocol

struct HomeView: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ConnectCard()
                    SendCard()
                    ReceivedCard()
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Ntorq Companion")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { LogView() } label: {
                        Label("Technical log", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }
        }
    }
}

// MARK: - 1. Connect

private struct ConnectCard: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        Card(step: 1, title: "Connect to your scooter") {
            HStack(spacing: 12) {
                Image(systemName: status.icon)
                    .font(.title)
                    .foregroundStyle(status.color)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title).font(.title3.weight(.semibold))
                    Text(status.detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }

            mainButton

            if link.phase == .scanning || link.phase == .idle && !link.found.isEmpty || link.phase == .disconnected && !link.found.isEmpty {
                DeviceList()
            }
        }
    }

    @ViewBuilder private var mainButton: some View {
        switch link.phase {
        case .idle, .disconnected:
            Button { link.startScan() } label: {
                Label("Connect", systemImage: "antenna.radiowaves.left.and.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        case .scanning:
            Button { link.stopScan() } label: { Text("Stop searching").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
        case .connecting, .settingUp, .connected:
            Button(role: .destructive) { link.disconnect() } label: { Text("Disconnect").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
        default:
            EmptyView()
        }
    }

    private var status: (icon: String, color: Color, title: String, detail: String) {
        switch link.phase {
        case .starting:
            return ("hourglass", .secondary, "Starting…", "Getting Bluetooth ready.")
        case .bluetoothOff:
            return ("exclamationmark.triangle.fill", .orange, "Bluetooth is off", "Turn on Bluetooth in Control Centre.")
        case .unauthorized:
            return ("lock.fill", .orange, "Bluetooth not allowed", "Settings → Ntorq Companion → turn on Bluetooth.")
        case .unsupported:
            return ("xmark.octagon.fill", .red, "Not supported", "This device has no Bluetooth LE.")
        case .idle:
            return ("scooter", .secondary, "Not connected",
                    "Close the TVS Connect app, turn the scooter's ignition ON, then tap Connect.")
        case .disconnected:
            let after = link.lastDropAfter.map { String(format: "Last connection lasted %.0f s. ", $0) } ?? ""
            return ("bolt.horizontal.circle", .orange, "Disconnected", after + "Tap Connect to try again.")
        case .scanning:
            return ("magnifyingglass", .blue, "Searching…", "Tap your scooter below. It's usually named TVS followed by numbers.")
        case .connecting(let name):
            return ("arrow.triangle.2.circlepath", .blue, "Connecting…", name)
        case .settingUp:
            return ("gearshape.2", .blue, "Setting up…", "Almost there.")
        case .connected:
            return ("checkmark.circle.fill", .green, "Connected",
                    "\(link.connectedName ?? "Scooter")" + (link.keepaliveEnabled ? " · keeping connection alive" : " · keepalive OFF"))
        }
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
        Card(step: 2, title: "Show text on the dashboard") {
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
                                .background(message.arrow == arrow ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill),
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
                 ? "The text is sent like a navigation instruction and repeated every 1.5 s until you tap Stop. Look at the dashboard and tell us what appears."
                 : "Connect first (step 1).")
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

// MARK: - 3. Received

private struct ReceivedCard: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        Card(step: 3, title: "Scooter data (live)") {
            if let s = link.speedometer {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Stat(value: "\(s.speedKph) km/h", label: "Speed")
                        Stat(value: String(format: "%.1f km", s.distanceKm), label: "Trip / odometer (as shown)")
                    }
                    GridRow {
                        Stat(value: "\(s.fuelBars)/6", label: "Fuel bars")
                        Stat(value: s.ignitionText, label: "Ignition")
                    }
                }
            } else {
                Text(link.isConnected ? "Waiting for data…" : "Connect to see speed, distance and fuel.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Divider()
            Text("Messages to the dashboard").font(.subheadline.weight(.medium))
            HStack {
                Stat(value: "\(link.acceptedCount)", label: "accepted")
                Stat(value: "\(link.rejectedCount)", label: "refused")
                Stat(value: "\(link.receivedCount)", label: "received")
            }
            if let why = link.lastRejection {
                Text("Last refusal: \(why)").font(.caption).foregroundStyle(.red)
            }
        }
    }
}

private struct Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading) {
            Text(value).font(.title2.weight(.bold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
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
                        .background(Color.accentColor, in: Circle())
                }
                Text(title).font(.headline)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}
