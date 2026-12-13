import Charts
import RideCore
import SwiftData
import SwiftUI

struct FuelView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var fuelMileage: FuelMileageTracker
    @Query(sort: \FuelEntry.date, order: .reverse) private var entries: [FuelEntry]
    @State private var adding = false

    var body: some View {
        let results = Mileage.results(entries.map(\.refill))
        let average = Mileage.average(results)
        NavigationStack {
            Screen(title: "Fuel") {
                Card(title: "Mileage", trailing: "full tank to full tank") {
                    HStack {
                        Stat(value: average.map { String(format: "%.1f", $0) } ?? "—", label: "average km/L", color: Theme.accent)
                        Stat(value: results.last.map { String(format: "%.1f", $0.kmPerLitre) } ?? "—", label: "latest km/L")
                    }
                    if let e = fuelMileage.estimate {
                        Divider()
                        HStack {
                            Stat(value: String(format: "≈ %.0f", e.kmPerLitre), label: "km/L from the fuel gauge", color: Theme.accent)
                        }
                        Text(String(format: "Estimated while the scooter is connected: %.0f km on %d fuel bars. A rough figure until you log two full-tank refills.", e.distanceKm, e.barsUsed))
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                    if results.isEmpty {
                        Text("Fill the tank to full, note the odometer, and do the same next time: the app then knows exactly how far each litre took you.")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    } else if results.count > 1 {
                        Chart(Array(results.enumerated()), id: \.offset) { item in
                            LineMark(x: .value("Refill", item.element.to), y: .value("km/L", item.element.kmPerLitre))
                                .foregroundStyle(Theme.accent)
                            PointMark(x: .value("Refill", item.element.to), y: .value("km/L", item.element.kmPerLitre))
                                .foregroundStyle(Theme.accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 150)
                    }
                }

                SpendCard(entries: entries)

                Button { adding = true } label: {
                    Label("Add refill", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)

                Card(title: "Refills") {
                    if entries.isEmpty {
                        EmptyHint(icon: "fuelpump", title: "No refills yet", text: "Add one each time you buy petrol.")
                    }
                    ForEach(entries) { e in
                        FuelRow(entry: e)
                            .contextMenu {
                                Button("Delete", role: .destructive) {
                                    context.delete(e)
                                    try? context.save()
                                }
                            }
                        if e.id != entries.last?.id { Divider() }
                    }
                    if !entries.isEmpty {
                        Text("Touch and hold a refill to delete it.").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .sheet(isPresented: $adding) { AddFuelView(lastOdometer: entries.first?.odometerKm) }
        }
    }
}

private struct SpendCard: View {
    let entries: [FuelEntry]

    var body: some View {
        let cal = Calendar.current
        let month = entries.filter { cal.isDate($0.date, equalTo: Date(), toGranularity: .month) }
        let year = entries.filter { cal.isDate($0.date, equalTo: Date(), toGranularity: .year) }
        Card(title: "Petrol spending") {
            HStack {
                Stat(value: Format.money(Mileage.totalCost(month.map(\.refill))), label: "this month")
                Stat(value: Format.money(Mileage.totalCost(year.map(\.refill))), label: "this year")
            }
            HStack {
                Stat(value: String(format: "%.1f L", month.reduce(0) { $0 + $1.litres }), label: "litres this month")
                Stat(value: Format.money(Mileage.totalCost(entries.map(\.refill))), label: "all time")
            }
        }
    }
}

private struct FuelRow: View {
    let entry: FuelEntry

    var body: some View {
        HStack {
            Image(systemName: entry.isFullTank ? "fuelpump.fill" : "fuelpump")
                .foregroundStyle(entry.isFullTank ? Theme.accent : Theme.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.date.formatted(date: .abbreviated, time: .omitted)).fontWeight(.semibold)
                Text("\(String(format: "%.2f", entry.litres)) L · \(Format.money(entry.pricePerLitre))/L · \(Int(entry.odometerKm)) km\(entry.isFullTank ? " · full" : "")")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Text(Format.money(entry.totalCost)).font(.subheadline.weight(.semibold))
        }
    }
}

struct AddFuelView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var link: ScooterLink
    let lastOdometer: Double?

    @AppStorage("lastPetrolPrice") private var lastPrice = ""
    @State private var date = Date()
    @State private var litres = ""
    @State private var price = ""
    @State private var total = ""
    @State private var odometer = ""
    @State private var full = true

    private var litresValue: Double? { Double(litres.replacingOccurrences(of: ",", with: ".")) }
    private var odometerValue: Double? { Double(odometer.replacingOccurrences(of: ",", with: ".")) }

    /// Total = litres × price, unless the rider typed the total themselves.
    private var totalValue: Decimal? {
        if let t = Decimal(userText: total) { return t }
        guard let l = litresValue, let p = Decimal(userText: price) else { return nil }
        return (p * Decimal(l)).roundedToCents
    }

    private var problem: String? {
        guard let l = litresValue, l > 0, l < 20 else { return "Enter litres (the Ntorq tank is about 5.8 L)." }
        guard Decimal(userText: price) != nil || Decimal(userText: total) != nil else { return "Enter price per litre or total paid." }
        guard let o = odometerValue, o >= 0 else { return "Enter the odometer reading." }
        if let last = lastOdometer, o < last { return "Odometer is lower than the last refill (\(Int(last)) km)." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, in: ...Date())
                field("Litres", $litres, "e.g. 4.2")
                field("Price per litre", $price, "Rs")
                field("Total paid (optional)", $total, totalValue.map { Format.money($0) } ?? "Rs")
                Section {
                    field("Odometer (km)", $odometer, lastOdometer.map { "last: \(Int($0))" } ?? "km")
                    if let s = link.speedometer {
                        Button("Use dashboard reading (\(String(format: "%.1f", s.distanceKm)) km)") {
                            odometer = String(format: "%.1f", s.distanceKm)
                        }
                    }
                } footer: {
                    Text("Check that the dashboard is showing the ODO, not a trip meter.")
                }
                Section {
                    Toggle("Filled to full", isOn: $full)
                } footer: {
                    Text("Mileage is worked out between two full-tank refills. Partial refills in between are added in.")
                }
                if let problem { Text(problem).foregroundStyle(Theme.warning).font(.footnote) }
            }
            .navigationTitle("Add refill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(problem != nil) }
            }
            .onAppear { if price.isEmpty { price = lastPrice } }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ hint: String) -> some View {
        HStack {
            Text(title)
            TextField(hint, text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }

    private func save() {
        guard problem == nil, let l = litresValue, let o = odometerValue, let t = totalValue else { return }
        let perLitre = Decimal(userText: price) ?? (t / Decimal(l))
        context.insert(FuelEntry(date: date, litres: l, pricePerLitre: perLitre, totalCost: t, odometerKm: o, isFullTank: full))
        try? context.save()
        if !price.isEmpty { lastPrice = price }
        dismiss()
    }
}

private extension Decimal {
    var roundedToCents: Decimal {
        var value = self, out = Decimal()
        NSDecimalRound(&out, &value, 2, .plain)
        return out
    }
}
