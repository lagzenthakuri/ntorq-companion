import MapKit
import NtorqProtocol
import RideCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var inbox: Inbox

    var body: some View {
        NavigationStack {
            Screen(title: "Ntorq") {
                StatusCard()
                AwayUseCard()
                RideCard()
                TodayCard()
                HealthCard()
                FindScooterCard()
                NavigationLink { SendTextView() } label: {
                    RowLink(icon: "text.bubble.fill", title: "Send text to the dashboard")
                }
                .buttonStyle(.plain)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { InboxView() } label: {
                        Image(systemName: inbox.unread > 0 ? "bell.badge.fill" : "bell")
                    }
                }
            }
        }
    }
}

struct RowLink: View {
    let icon: String
    let title: String

    var body: some View {
        HStack {
            Image(systemName: icon).foregroundStyle(Theme.accent)
            Text(title).fontWeight(.semibold)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Ride

private struct RideCard: View {
    @EnvironmentObject private var rides: RideTracker

    var body: some View {
        Card(title: "Ride", trailing: rides.autoDetect ? "Automatic" : "Manual") {
            if rides.isRecording {
                HStack {
                    Image(systemName: "record.circle").foregroundStyle(Theme.error)
                        .symbolEffect(.pulse)
                    Text("Recording").fontWeight(.semibold)
                }
                HStack {
                    Stat(value: Format.km(rides.live.distanceKm), label: "distance")
                    Stat(value: Format.duration(seconds: rides.live.durationSeconds), label: "time")
                }
                HStack {
                    Stat(value: String(format: "%.0f", rides.live.averageSpeedKph), label: "avg km/h")
                    Stat(value: String(format: "%.0f", rides.live.maxSpeedKph), label: "max km/h")
                }
                Button(role: .destructive) { rides.stopManually() } label: {
                    Text("End ride").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
            } else {
                Text(rides.autoDetect
                     ? "Rides start by themselves when you ride off with the scooter connected."
                     : "Automatic rides are off (More → Settings).")
                    .font(.footnote).foregroundStyle(Theme.secondary)
                if let last = rides.lastSaved {
                    Text("Last ride: \(Format.km(last.distanceKm)) · \(Format.duration(seconds: last.durationSeconds))")
                        .font(.subheadline)
                }
                Button { rides.startManually() } label: {
                    Label("Start ride now", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Today

private struct TodayCard: View {
    @Query(sort: \Ride.startedAt, order: .reverse) private var allRides: [Ride]

    var body: some View {
        let report = Reports.make(.day, containing: Date(), rides: allRides.filter { $0.endedAt != nil }.map(\.summary))
        Card(title: "Today") {
            HStack {
                Stat(value: Format.km(report.distanceKm), label: "ridden")
                Stat(value: "\(report.trips)", label: report.trips == 1 ? "ride" : "rides")
                Stat(value: Format.duration(seconds: report.durationSeconds), label: "on the road")
            }
            HStack {
                Stat(value: String(format: "%.0f", report.averageSpeedKph), label: "avg km/h")
                Stat(value: String(format: "%.0f", report.maxSpeedKph), label: "max km/h")
            }
            NavigationLink { RideListView() } label: {
                HStack {
                    Text("See every ride").font(.subheadline.weight(.medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            .buttonStyle(.plain)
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
                if link.isConnected {
                    Label("Connected — waiting for readings from the dashboard.", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                    Text("If this stays empty, make sure the TVS Connect app is fully closed, then check More → Technical log for green lines (look for \"0x10 odometer/fuel/speed\").")
                        .font(.caption).foregroundStyle(Theme.secondary)
                } else {
                    Text("Connect with the ignition on to read battery, engine temperature and fuel.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    if let e = link.engine {
                        tile("minus.plus.batteryblock.fill", "Battery", String(format: "%.1f V", e.batteryVolts),
                             HealthRules.battery(e.batteryVolts), HealthRules.batteryNote(e.batteryVolts))
                        tile("thermometer.medium", "Engine", "\(e.engineTempC) °C",
                             HealthRules.engineTemp(e.engineTempC), HealthRules.engineNote(e.engineTempC))
                    }
                    if let s = link.speedometer {
                        tile("fuelpump.fill", "Fuel", "\(s.fuelBars)/6 bars",
                             HealthRules.fuel(s.fuelBars), s.fuelBars <= 1 ? "Refuel soon" : "OK")
                    }
                    if let st = link.status {
                        tile("wrench.and.screwdriver.fill", "Service", st.serviceDue ? "Due" : "OK",
                             st.serviceDue ? .attention : .good, st.serviceDue ? "Dashboard reminder is on" : "No reminder")
                        tile("engine.combustion.fill", "Check engine",
                             st.milBlinkCode == 0 ? "No fault" : "Code \(st.milBlinkCode)",
                             st.milBlinkCode == 0 ? .good : .warning,
                             st.milBlinkCode == 0 ? "ECU reports no fault" : "Show this code at service")
                    }
                    if let e = link.engine {
                        tile("wind", "Intake air", "\(e.intakeAirC) °C", .good, "\(e.barometricKPa) kPa air pressure")
                    }
                }
                if let t = link.dataUpdatedAt {
                    Text(link.isConnected ? "Live" : "Last known · \(t.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(link.isConnected ? Theme.success : Theme.secondary)
                }
            }
        }
    }

    private func tile(_ icon: String, _ title: String, _ value: String, _ level: HealthLevel, _ note: String) -> Tile {
        Tile(icon: icon, title: title, value: value, note: note, tint: level.color, highlighted: level != .good)
    }
}

extension HealthLevel {
    var color: Color {
        switch self {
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
    @EnvironmentObject private var location: LocationHub   // redraws the distance as you walk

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
                        Stat(value: Format.distance(meters: d), label: "from you")
                    }
                }
                Button { parking.walkThere() } label: {
                    Label("Directions to my scooter", systemImage: "figure.walk")
                        .font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                MapsAppPicker()
                Button { parking.markHere() } label: { Text("I parked here instead").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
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
                    .font(.subheadline).foregroundStyle(Theme.secondary)
            }
            ForEach(link.visibleDevices) { d in
                Button { link.connect(id: d.id) } label: {
                    HStack {
                        Image(systemName: d.likely ? "scooter" : "dot.radiowaves.left.and.right")
                            .frame(width: 28)
                        VStack(alignment: .leading) {
                            Text(d.name).fontWeight(d.likely ? .semibold : .regular)
                            Text(d.advertisesTvsService ? "TVS dashboard" : "Other device")
                                .font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Text(signal(d.rssi)).font(.caption).foregroundStyle(Theme.secondary)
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
    @State private var arrowTest: Task<Void, Never>?
    @State private var testingArrow: Arrow?

    var body: some View {
        Card(title: "Show text on the dashboard") {
            Picker("Send as", selection: $message.mode) {
                ForEach(ScooterLink.TextMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(message.mode == .navigation
                 ? "Navigation: arrow + distance + text, like Google Maps directions."
                 : "Message: plain text rows, the channel used for caller name / notifications. Try this if Navigation shows nothing.")
                .font(.caption).foregroundStyle(Theme.secondary)

            DashboardPreview(message: message, live: link.showing != nil)

            LineField(title: "Line 1", text: $message.line1, fits: DashboardText.line1Width)
            LineField(title: "Line 2 (optional)", text: $message.line2, fits: DashboardText.line2Width)

            if message.mode == .navigation {
            VStack(alignment: .leading, spacing: 6) {
                Text("Arrow").font(.subheadline.weight(.medium))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ArrowSymbol.pickable, id: \.0) { item in
                            let (arrow, label) = item
                            Button { message.arrow = arrow } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: ArrowSymbol.name(arrow)).font(.title3)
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

            Button { arrowTest == nil ? startArrowTest() : stopArrowTest() } label: {
                Label(arrowTest == nil ? "Test all arrows" : "Stop arrow test (\(testingArrow.map { "\($0.rawValue)" } ?? "-")/8)",
                      systemImage: "arrow.triangle.turn.up.right.diamond")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!link.isConnected)
            Text("Shows ARROW 0 to ARROW 8, 5 seconds each. Photograph the dashboard for each one so we can see which arrows it draws.")
                .font(.caption).foregroundStyle(Theme.secondary)
            }

            HStack {
                Text("Try:").font(.subheadline).foregroundStyle(Theme.secondary)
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

            Text(!link.isConnected ? "Connect first."
                 : message.mode == .navigation ? "Stays on until you tap Stop."
                 : "The dashboard shows messages for about 3 seconds, like a call alert. Use Navigation for text that stays.")
                .font(.footnote).foregroundStyle(Theme.secondary)
        }
        .opacity(link.isConnected ? 1 : 0.6)
        .onDisappear { stopArrowTest() }
    }

    private func startArrowTest() {
        arrowTest = Task { @MainActor in
            for arrow in Arrow.allCases {
                testingArrow = arrow
                link.show(.init(line1: "ARROW \(arrow.rawValue)", line2: "", arrow: arrow,
                                distanceMeters: (Int(arrow.rawValue) + 1) * 100, mode: .navigation))
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { return }
            }
            stopArrowTest()
        }
    }

    private func stopArrowTest() {
        arrowTest?.cancel()
        arrowTest = nil
        if testingArrow != nil { link.stopShowing() }
        testingArrow = nil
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
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
        }
    }
}
