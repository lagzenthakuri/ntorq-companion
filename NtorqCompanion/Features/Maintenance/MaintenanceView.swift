import RideCore
import SwiftData
import SwiftUI

/// Due status of every service item, from the last record of each kind.
struct ServiceOverview {
    struct Item: Identifiable {
        let kind: MaintenanceKind
        let last: MaintenanceRecord?
        let status: ServiceStatus
        var id: String { kind.id }
    }

    let items: [Item]
    let odometerKm: Double?

    init(records: [MaintenanceRecord], fuel: [FuelEntry], rides: [Ride], now: Date = Date()) {
        let odo = OdometerEstimate.km(fuel: fuel, service: records, rides: rides)
        odometerKm = odo
        items = MaintenanceKind.allCases.filter { $0 != .repair }.map { kind in
            let last = records.filter { $0.kind == kind }.max { $0.date < $1.date }
            return Item(kind: kind, last: last,
                        status: ServiceSchedule.status(kind: kind, lastDate: last?.date, lastOdometerKm: last?.odometerKm,
                                                       currentOdometerKm: odo, now: now))
        }
        .sorted { a, b in
            a.status.level != b.status.level ? a.status.level > b.status.level : a.kind.rawValue < b.kind.rawValue
        }
    }

    /// Posts due items to the inbox and schedules iOS reminders for date-based ones.
    func refreshReminders(_ inbox: Inbox) {
        Inbox.cancel(prefix: "service.")
        for item in items {
            let s = item.status
            if s.level == .overdue || s.level == .dueSoon {
                let when = s.dueDate.map { $0.formatted(date: .abbreviated, time: .omitted) }
                let detail = [s.kmLeft.map { $0 < 0 ? "\(Int(-$0)) km overdue" : "in \(Int($0)) km" },
                              when.map { "due \($0)" }].compactMap { $0 }.joined(separator: " · ")
                inbox.post(.service, "\(item.kind.rawValue) \(s.level == .overdue ? "overdue" : "due soon")", detail,
                           key: "service.\(item.kind.rawValue).\(s.dueDate?.timeIntervalSince1970 ?? s.dueOdometerKm ?? 0)",
                           push: true)
            }
            if inbox.pushEnabled, let due = s.dueDate,
               let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: due) {
                Inbox.notify(id: "service.\(item.kind.rawValue)", title: "\(item.kind.rawValue) due today",
                             body: "Ntorq Companion reminder", at: morning)
            }
        }
    }
}

struct MaintenanceView: View {
    @EnvironmentObject private var inbox: Inbox
    @Query(sort: \MaintenanceRecord.date, order: .reverse) private var records: [MaintenanceRecord]
    @Query private var fuel: [FuelEntry]
    @Query private var rides: [Ride]
    @State private var adding: MaintenanceKind?

    var body: some View {
        let overview = ServiceOverview(records: records, fuel: fuel, rides: rides)
        Screen(title: "Maintenance") {
            Card(title: "Odometer (estimate)") {
                Text(overview.odometerKm.map { "\(Int($0)) km" } ?? "Unknown")
                    .font(.title.weight(.bold).monospacedDigit())
                Text("Your last typed reading (refill or service) plus GPS rides since then.")
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Card(title: "Service items") {
                ForEach(overview.items) { item in
                    NavigationLink { ServiceHistoryView(kind: item.kind) } label: { ServiceRow(item: item) }
                        .buttonStyle(.plain)
                    if item.id != overview.items.last?.id { Divider() }
                }
            }
            Card(title: "Spent on maintenance") {
                let year = records.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .year) }
                HStack {
                    Stat(value: Format.money(year.reduce(Decimal(0)) { $0 + $1.cost }), label: "this year")
                    Stat(value: Format.money(records.reduce(Decimal(0)) { $0 + $1.cost }), label: "all time")
                }
            }
            Menu {
                ForEach(MaintenanceKind.allCases) { k in Button(k.rawValue) { adding = k } }
            } label: {
                Label("Add service / repair", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            Text("Intervals are general reminders for a 125 cc scooter. Follow your TVS owner's manual where it differs.")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
        .sheet(item: $adding) { kind in AddServiceView(kind: kind, odometer: overview.odometerKm) }
        .onAppear { overview.refreshReminders(inbox) }
        .onChange(of: records.count) { _, _ in
            ServiceOverview(records: records, fuel: fuel, rides: rides).refreshReminders(inbox)
        }
    }
}

private struct ServiceRow: View {
    let item: ServiceOverview.Item

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind.symbol).frame(width: 26).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.kind.rawValue).fontWeight(.semibold)
                Text(detail).font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Text(label).font(.caption.weight(.bold)).foregroundStyle(color)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondary)
        }
        .contentShape(Rectangle())
    }

    private var label: String {
        switch item.status.level {
        case .unknown: return "No record"
        case .ok: return "OK"
        case .dueSoon: return "Due soon"
        case .overdue: return "Overdue"
        }
    }

    private var color: Color {
        switch item.status.level {
        case .unknown: return Theme.secondary
        case .ok: return Theme.success
        case .dueSoon: return Theme.warning
        case .overdue: return Theme.error
        }
    }

    private var detail: String {
        let s = item.status
        var parts: [String] = []
        if let km = s.kmLeft { parts.append(km < 0 ? "\(Int(-km)) km over" : "\(Int(km)) km left") }
        if let d = s.daysLeft { parts.append(d < 0 ? "\(-d) days over" : "\(d) days left") }
        if parts.isEmpty, let last = item.last { parts.append("Last: " + last.date.formatted(date: .abbreviated, time: .omitted)) }
        return parts.isEmpty ? "Add your last service to start reminders" : parts.joined(separator: " · ")
    }
}

struct ServiceHistoryView: View {
    @Environment(\.modelContext) private var context
    let kind: MaintenanceKind
    @Query(sort: \MaintenanceRecord.date, order: .reverse) private var all: [MaintenanceRecord]
    @State private var adding = false

    var body: some View {
        let records = all.filter { $0.kind == kind }
        List {
            if records.isEmpty {
                EmptyHint(icon: kind.symbol, title: "No records", text: "Add the last time this was done.")
                    .listRowBackground(Color.clear)
            }
            ForEach(records) { r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(r.date.formatted(date: .abbreviated, time: .omitted)).fontWeight(.semibold)
                        Spacer()
                        Text(Format.money(r.cost))
                    }
                    Text([r.odometerKm.map { "\(Int($0)) km" }, r.notes.isEmpty ? nil : r.notes].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            .onDelete { offsets in
                offsets.map { records[$0] }.forEach { context.delete($0) }
                try? context.save()
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(kind.rawValue)
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
        .sheet(isPresented: $adding) { AddServiceView(kind: kind, odometer: records.first?.odometerKm) }
    }
}

struct AddServiceView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let kind: MaintenanceKind
    let odometer: Double?

    @State private var date = Date()
    @State private var odo = ""
    @State private var cost = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                HStack {
                    Text("Odometer (km)")
                    TextField(odometer.map { "about \(Int($0))" } ?? "optional", text: $odo)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("Cost")
                    TextField("Rs", text: $cost).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                TextField("Notes (garage, parts…)", text: $notes, axis: .vertical)
                let interval = kind.defaultInterval
                if interval.km != nil || interval.months != nil {
                    Text("Next reminder: " + [interval.km.map { "every \(Int($0)) km" }, interval.months.map { "every \($0) months" }]
                        .compactMap { $0 }.joined(separator: " or "))
                        .font(.footnote).foregroundStyle(Theme.secondary)
                }
            }
            .navigationTitle(kind.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
    }

    private func save() {
        let km = Double(odo.replacingOccurrences(of: ",", with: "."))
        context.insert(MaintenanceRecord(kind: kind, date: date, odometerKm: km, cost: Decimal(userText: cost) ?? 0, notes: notes))
        try? context.save()
        dismiss()
    }
}

// MARK: - Other expenses

struct ExpensesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @State private var adding = false

    var body: some View {
        List {
            Section {
                HStack {
                    Stat(value: Format.money(total(thisMonth: true)), label: "this month")
                    Stat(value: Format.money(total(thisMonth: false)), label: "all time")
                }
            }
            .listRowBackground(Theme.surface)
            Section("Expenses") {
                if expenses.isEmpty { Text("Parking, accessories, washing, fines…").foregroundStyle(Theme.secondary) }
                ForEach(expenses) { e in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(e.category.rawValue).fontWeight(.semibold)
                            Text([e.date.formatted(date: .abbreviated, time: .omitted), e.note].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Text(Format.money(e.amount))
                    }
                }
                .onDelete { offsets in
                    offsets.map { expenses[$0] }.forEach { context.delete($0) }
                    try? context.save()
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Other expenses")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
        .sheet(isPresented: $adding) { AddExpenseView() }
    }

    private func total(thisMonth: Bool) -> Decimal {
        expenses.filter { !thisMonth || Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            .reduce(Decimal(0)) { $0 + $1.amount }
    }
}

private struct AddExpenseView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var amount = ""
    @State private var category: Expense.Category = .parking
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $category) {
                    ForEach(Expense.Category.allCases) { Text($0.rawValue).tag($0) }
                }
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                HStack {
                    Text("Amount")
                    TextField("Rs", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                TextField("Note", text: $note)
            }
            .navigationTitle("Add expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let a = Decimal(userText: amount) else { return }
                        context.insert(Expense(date: date, amount: a, category: category, note: note))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(Decimal(userText: amount) == nil)
                }
            }
        }
    }
}
