import SwiftUI

struct ConnectionView: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Status", value: statusText)
                    LabeledContent("Frames received", value: "\(link.frameCount)")
                    LabeledContent("Challenges seen", value: "\(link.challengeCount)")
                    LabeledContent("Keepalives sent", value: "\(link.sentCount)")
                    Toggle("Send keepalive every 2 s", isOn: $link.keepaliveEnabled)
                    controls
                } footer: {
                    Text(link.keepaliveEnabled
                         ? "Sending the keepalive (phone time and date). Nothing else is ever sent."
                         : "Listen-only. Turn on the keepalive to send the phone's time and date to the dashboard.")
                }

                if showDevices {
                    Section {
                        Toggle("Show all Bluetooth devices", isOn: $link.showAllDevices)
                        ForEach(link.visibleDevices) { d in
                            Button { link.connect(d) } label: { deviceRow(d) }
                        }
                        if link.visibleDevices.isEmpty {
                            Text("No TVS-looking device yet. Turn the ignition on, or show all devices.")
                                .foregroundStyle(.secondary)
                        }
                    } header: { Text("Devices") }
                }

                Section {
                    ForEach(link.log.suffix(300).reversed()) { e in
                        Text(e.display)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(color(e.kind))
                            .textSelection(.enabled)
                    }
                } header: {
                    HStack {
                        Text("Log (newest first)")
                        Spacer()
                        ShareLink(item: link.exportText()) { Image(systemName: "square.and.arrow.up") }
                        Button("Clear", role: .destructive) { link.clearLog() }.font(.caption)
                    }
                }
            }
            .navigationTitle("Ntorq Companion")
        }
    }

    private var showDevices: Bool {
        switch link.phase {
        case .idle, .scanning, .disconnected: return true
        default: return false
        }
    }

    @ViewBuilder private var controls: some View {
        switch link.phase {
        case .idle, .disconnected:
            Button("Scan for scooter") { link.startScan() }
        case .scanning:
            Button("Stop scanning") { link.stopScan() }
        case .connecting, .discovering, .listening:
            Button("Disconnect", role: .destructive) { link.disconnect() }
        default:
            EmptyView()
        }
    }

    private func deviceRow(_ d: ScooterLink.Found) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(d.name).fontWeight(d.likely ? .semibold : .regular)
                Text(d.id.uuidString).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                if d.advertisesTvsService { Text("TVS service").font(.caption2).foregroundStyle(.green) }
                if d.alreadyConnected { Text("connected to iOS").font(.caption2).foregroundStyle(.orange) }
                Text(d.rssi == 0 ? "—" : "\(d.rssi) dBm").font(.caption)
            }
        }
    }

    private var statusText: String {
        switch link.phase {
        case .starting: return "Starting Bluetooth…"
        case .bluetoothOff: return "Bluetooth is off"
        case .unauthorized: return "Bluetooth permission denied (Settings)"
        case .unsupported: return "Bluetooth LE unsupported"
        case .idle: return "Ready"
        case .scanning: return "Scanning"
        case .connecting(let n): return "Connecting to \(n)"
        case .discovering: return "Discovering services"
        case .listening: return "Listening"
        case .disconnected: return "Disconnected"
        }
    }

    private func color(_ k: ScooterLink.Entry.Kind) -> Color {
        switch k {
        case .info: return .primary
        case .gatt: return .blue
        case .frame: return .green
        case .sent: return .orange
        case .error: return .red
        }
    }
}
