import MapKit
import RideCore
import SwiftData
import SwiftUI

/// Home card: shows the newest unseen "used while you were away" event.
struct AwayUseCard: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<AwayUse> { !$0.seen && !$0.confirmedMine }, sort: \AwayUse.to, order: .reverse)
    private var unseen: [AwayUse]

    var body: some View {
        if let use = unseen.first {
            VStack(alignment: .leading, spacing: 12) {
                Label("Used while you were away", systemImage: "exclamationmark.shield.fill")
                    .font(.headline).foregroundStyle(Theme.warning)
                Text(use.reasons).font(.subheadline)
                Text(AwayUseRow.window(use)).font(.caption).foregroundStyle(Theme.secondary)
                HStack {
                    Button("That was me") {
                        use.confirmedMine = true
                        use.seen = true
                        try? context.save()
                    }
                    .buttonStyle(.bordered)
                    Button("OK, noted") {
                        use.seen = true
                        try? context.save()
                    }
                    .buttonStyle(.borderedProminent)
                }
                NavigationLink("See all") { AwayUseListView() }.font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.warning.opacity(0.6), lineWidth: 1))
        }
    }
}

struct AwayUseListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \AwayUse.to, order: .reverse) private var uses: [AwayUse]

    var body: some View {
        let others = uses.filter(\.byOthers)
        let monthKm = others.filter { Calendar.current.isDate($0.to, equalTo: Date(), toGranularity: .month) }
            .compactMap(\.distanceKm).reduce(0, +)
        List {
            Section {
                HStack {
                    Stat(value: "\(others.count)", label: "times by others")
                    Stat(value: Format.km(monthKm), label: "by others this month")
                }
            } footer: {
                Text("When your phone reconnects, the app compares the dashboard distance and fuel with the last reading, and checks whether the scooter is where you parked. Rides your phone recorded itself don't count. It can't show where the scooter went: it has no GPS.")
            }
            .listRowBackground(Theme.surface)

            Section("History") {
                if uses.isEmpty { Text("Nothing so far.").foregroundStyle(Theme.secondary) }
                ForEach(uses) { use in AwayUseRow(use: use) }
                    .onDelete { offsets in
                        offsets.map { uses[$0] }.forEach { context.delete($0) }
                        try? context.save()
                    }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Used while away")
        .onAppear {
            uses.filter { !$0.seen }.forEach { $0.seen = true }
            try? context.save()
        }
    }
}

struct AwayUseRow: View {
    @Bindable var use: AwayUse

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: use.byOthers ? "person.fill.questionmark" : "person.fill.checkmark")
                    .foregroundStyle(use.byOthers ? Theme.warning : Theme.success)
                Text(use.distanceKm.map { Format.km($0) } ?? (use.tripReset ? "Trip reset" : "Moved / fuel used"))
                    .fontWeight(.semibold)
                Spacer()
                Toggle("Me", isOn: $use.confirmedMine).labelsHidden().toggleStyle(.button).controlSize(.mini)
                    .tint(Theme.success)
            }
            Text(use.reasons).font(.subheadline)
            Text(Self.window(use)).font(.caption).foregroundStyle(Theme.secondary)
            if use.probablyOwner {
                Text(String(format: "Your phone recorded %.1f km of rides in this time, so this was probably you.", use.phoneRideKm))
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            if let lat = use.foundLatitude, let lon = use.foundLongitude, use.movedMeters != nil {
                Button("Show where it was found") {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: lat, longitude: lon)))
                    item.name = "Scooter found here"
                    item.openInMaps()
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }

    static func window(_ use: AwayUse) -> String {
        let f = use.from.formatted(date: .abbreviated, time: .shortened)
        let t = Calendar.current.isDate(use.from, inSameDayAs: use.to)
            ? use.to.formatted(date: .omitted, time: .shortened)
            : use.to.formatted(date: .abbreviated, time: .shortened)
        return "Between \(f) and \(t)"
    }
}
