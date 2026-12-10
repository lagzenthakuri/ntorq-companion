import SwiftUI

/// Everything that happened, for debugging. Share this with whoever is helping you.
struct LogView: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        List {
            Section("Colours: received = green · sent = orange · error = red") {
                if link.log.isEmpty {
                    Text("Empty").foregroundStyle(Theme.secondary)
                }
                ForEach(link.log.suffix(400).reversed()) { e in
                    Text(e.display)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(color(e.kind))
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Technical log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: link.exportText()) { Image(systemName: "square.and.arrow.up") }
                Button("Clear", role: .destructive) { link.clearLog() }
            }
        }
    }

    private func color(_ k: ScooterLink.Entry.Kind) -> Color {
        switch k {
        case .info: return .primary
        case .gatt: return .blue
        case .received: return .green
        case .sent: return .orange
        case .error: return .red
        }
    }
}
