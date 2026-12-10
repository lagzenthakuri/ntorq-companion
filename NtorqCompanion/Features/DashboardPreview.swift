import SwiftUI
import NtorqProtocol

/// Rough picture of what the dashboard should show. Not a promise: how the real
/// dashboard lays out the two lines is exactly what the test is finding out.
struct DashboardPreview: View {
    let message: ScooterLink.DashboardMessage
    let live: Bool

    private let lcd = Color(red: 0.55, green: 0.85, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Preview").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if live {
                    Label("Showing on dashboard", systemImage: "dot.radiowaves.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.green)
                }
            }
            HStack(spacing: 14) {
                if message.mode == .navigation {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).font(.system(size: 34, weight: .bold))
                        Text(distance).font(.system(.caption, design: .monospaced).weight(.bold))
                    }
                    .frame(width: 70)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(line(message.line1, DashboardText.line1Width))
                    Text(line(message.line2, DashboardText.line2Width))
                }
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(lcd)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(live ? Color.green : Color.gray.opacity(0.4), lineWidth: live ? 2 : 1))
        }
    }

    private func line(_ text: String, _ width: Int) -> String {
        let cleaned = DashboardText.sanitize(text).uppercased()
        return cleaned.isEmpty ? " " : String(cleaned.prefix(width))
    }

    private var distance: String {
        message.distanceMeters >= 1000
            ? String(format: "%.1f km", Double(message.distanceMeters) / 1000)
            : "\(message.distanceMeters) m"
    }

    private var symbol: String {
        switch message.arrow {
        case .left, .sharpLeft: return "arrow.turn.up.left"
        case .slightLeft: return "arrow.up.left"
        case .right, .sharpRight: return "arrow.turn.up.right"
        case .slightRight: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .straight: return "arrow.up"
        case .destination: return "flag.checkered"
        }
    }
}
