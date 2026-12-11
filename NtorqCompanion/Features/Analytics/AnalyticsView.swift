import Charts
import MapKit
import RideCore
import SwiftData
import SwiftUI

struct AnalyticsView: View {
    @Query(filter: #Predicate<Ride> { $0.endedAt != nil }, sort: \Ride.startedAt, order: .reverse)
    private var rides: [Ride]
    @Query private var fuel: [FuelEntry]

    @State private var period: ReportPeriod = .week
    @State private var anchor = Date()

    var body: some View {
        NavigationStack {
            Screen(title: "Analytics") {
                Picker("Period", selection: $period) {
                    ForEach(ReportPeriod.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                let report = Reports.make(period, containing: anchor, rides: rides.map(\.summary))
                let kmpl = Mileage.average(Mileage.results(fuel.map(\.refill)))

                PeriodHeader(report: report, anchor: $anchor)
                TotalsCard(report: report, kmpl: kmpl)
                ChartCard(report: report)
                InsightsCard(report: report)

                NavigationLink { RideListView() } label: {
                    RowLink(icon: "list.bullet", title: "All rides (\(rides.count))")
                }
                .buttonStyle(.plain)
            }
            .onChange(of: period) { _, _ in anchor = Date() }
        }
    }
}

private struct PeriodHeader: View {
    let report: Report
    @Binding var anchor: Date

    var body: some View {
        HStack {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(title).font(.headline)
            Spacer()
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .disabled(report.interval.end > Date())
        }
        .buttonStyle(.bordered)
    }

    private var title: String {
        let s = report.interval.start
        switch report.period {
        case .day: return Calendar.current.isDateInToday(s) ? "Today" : s.formatted(date: .abbreviated, time: .omitted)
        case .week: return "Week of " + s.formatted(.dateTime.day().month())
        case .month: return s.formatted(.dateTime.month(.wide).year())
        case .year: return s.formatted(.dateTime.year())
        }
    }

    private func move(_ step: Int) {
        anchor = Calendar.current.date(byAdding: report.period.component, value: step, to: report.interval.start) ?? anchor
    }
}

private struct TotalsCard: View {
    let report: Report
    let kmpl: Double?

    var body: some View {
        Card(title: "Totals", trailing: report.growth.map { Format.growth($0) + " vs previous" }) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                Tile(icon: "road.lanes", title: "Distance", value: Format.km(report.distanceKm), tint: Theme.accent)
                Tile(icon: "flag.checkered", title: "Rides", value: "\(report.trips)", tint: Theme.accent)
                Tile(icon: "clock", title: "Riding time", value: Format.duration(seconds: report.durationSeconds), tint: Theme.accent)
                Tile(icon: "fuelpump", title: "Fuel (estimate)",
                     value: report.fuelLitres(kmPerLitre: kmpl).map { String(format: "%.1f L", $0) } ?? "—",
                     note: kmpl.map { String(format: "at %.0f km/L", $0) } ?? "Add 2 full-tank refills",
                     tint: Theme.accent)
            }
        }
    }
}

private struct ChartCard: View {
    let report: Report

    var body: some View {
        Card(title: "Distance") {
            if report.distanceKm == 0 {
                Text("No rides in this period.").font(.footnote).foregroundStyle(Theme.secondary)
            }
            Chart(report.buckets) { b in
                BarMark(x: .value("Time", b.start, unit: report.period.bucket), y: .value("km", b.distanceKm))
                    .foregroundStyle(Theme.accent.gradient)
                    .cornerRadius(4)
            }
            .chartYAxisLabel("km")
            .frame(height: 180)
        }
    }
}

private struct InsightsCard: View {
    let report: Report

    var body: some View {
        Card(title: "Insights") {
            row("Longest ride", Format.km(report.longestRideKm))
            row("Average ride", Format.km(report.averageTripKm))
            row("Average speed", String(format: "%.0f km/h", report.averageSpeedKph))
            row("Top speed", String(format: "%.0f km/h", report.maxSpeedKph))
            if report.period != .day {
                row("Riding days", "\(report.ridingDays)")
                row("Most active day", report.mostActiveWeekday.map { Calendar.current.weekdaySymbols[$0 - 1] } ?? "—")
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.subheadline)
    }
}

// MARK: - Ride history

struct RideListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Ride> { $0.endedAt != nil }, sort: \Ride.startedAt, order: .reverse)
    private var rides: [Ride]

    var body: some View {
        List {
            if rides.isEmpty {
                EmptyHint(icon: "road.lanes", title: "No rides yet",
                          text: "Rides appear here automatically after you ride with the scooter connected.")
                    .listRowBackground(Color.clear)
            }
            ForEach(rides) { ride in
                NavigationLink { RideDetailView(ride: ride) } label: { RideRow(ride: ride) }
            }
            .onDelete { offsets in
                offsets.map { rides[$0] }.forEach { context.delete($0) }
                try? context.save()
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Rides")
    }
}

private struct RideRow: View {
    let ride: Ride

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(ride.startedAt.formatted(date: .abbreviated, time: .shortened)).fontWeight(.semibold)
                Text("\(Format.duration(seconds: ride.durationSeconds)) · avg \(String(format: "%.0f", ride.averageSpeedKph)) · max \(String(format: "%.0f", ride.maxSpeedKph)) km/h")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Text(Format.km(ride.distanceKm)).font(.headline.monospacedDigit())
        }
    }
}

struct RideDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var ride: Ride
    @State private var confirmDelete = false

    var body: some View {
        let points = TrackFilter.clean(ride.points)
        Screen(title: ride.startedAt.formatted(date: .abbreviated, time: .shortened)) {
            if points.count > 1 {
                Map {
                    MapPolyline(coordinates: points.map { .init(latitude: $0.latitude, longitude: $0.longitude) })
                        .stroke(Theme.accent, lineWidth: 5)
                    if let a = points.first { Marker("Start", systemImage: "play.fill", coordinate: .init(latitude: a.latitude, longitude: a.longitude)).tint(Theme.success) }
                    if let b = points.last { Marker("End", systemImage: "flag.checkered", coordinate: .init(latitude: b.latitude, longitude: b.longitude)).tint(Theme.error) }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            Card(title: "Ride", trailing: ride.source == .manual ? "Started by hand" : "Automatic") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    Tile(icon: "road.lanes", title: "Distance", value: Format.km(ride.distanceKm), tint: Theme.accent)
                    Tile(icon: "clock", title: "Duration", value: Format.duration(seconds: ride.durationSeconds), tint: Theme.accent)
                    Tile(icon: "speedometer", title: "Average", value: String(format: "%.0f km/h", ride.averageSpeedKph), note: "while moving", tint: Theme.accent)
                    Tile(icon: "gauge.with.needle.fill", title: "Top speed", value: String(format: "%.0f km/h", ride.maxSpeedKph), tint: Theme.accent)
                    Tile(icon: "pause.circle", title: "Stopped", value: Format.duration(seconds: ride.stationarySeconds), tint: Theme.accent)
                    Tile(icon: "point.topleft.down.to.point.bottomright.curvepath", title: "GPS points", value: "\(ride.points.count)", tint: Theme.accent)
                }
            }
            Card(title: "Correct this ride") {
                HStack {
                    Text("Distance (km)")
                    Spacer()
                    TextField("km", value: $ride.distanceKm, format: .number.precision(.fractionLength(1)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                }
                TextField("Note", text: $ride.note)
                Button("Delete route points (keep totals)") {
                    ride.track = nil
                    try? context.save()
                }
                .disabled(ride.track == nil)
                Button("Delete ride", role: .destructive) { confirmDelete = true }
            }
            .textFieldStyle(.roundedBorder)
        }
        .confirmationDialog("Delete this ride?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(ride)
                try? context.save()
                dismiss()
            }
        }
        .onDisappear { try? context.save() }
    }
}
