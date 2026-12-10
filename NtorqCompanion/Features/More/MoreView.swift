import SwiftData
import SwiftUI

struct MoreView: View {
    @EnvironmentObject private var inbox: Inbox

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { InboxView() } label: {
                        Label("Notifications", systemImage: "bell.fill")
                            .badge(inbox.unread)
                    }
                    NavigationLink { MaintenanceView() } label: { Label("Maintenance", systemImage: "wrench.and.screwdriver.fill") }
                    NavigationLink { ExpensesView() } label: { Label("Other expenses", systemImage: "banknote.fill") }
                    NavigationLink { RideListView() } label: { Label("Ride history", systemImage: "road.lanes") }
                    NavigationLink { AwayUseListView() } label: { Label("Used while away", systemImage: "person.fill.questionmark") }
                }
                Section {
                    NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gearshape.fill") }
                    NavigationLink { PrivacyView() } label: { Label("Data & privacy", systemImage: "hand.raised.fill") }
                    NavigationLink { LogView() } label: { Label("Technical log", systemImage: "doc.text.magnifyingglass") }
                    NavigationLink { AboutView() } label: { Label("About", systemImage: "info.circle.fill") }
                }
            }
            .listRowBackground(Theme.surface)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("More")
        }
    }
}

// MARK: - Notifications

struct InboxView: View {
    @EnvironmentObject private var inbox: Inbox

    var body: some View {
        List {
            if inbox.items.isEmpty {
                EmptyHint(icon: "bell", title: "Nothing yet",
                          text: "Saved rides, service reminders and scooter warnings show up here.")
                    .listRowBackground(Color.clear)
            }
            ForEach(inbox.items) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol).foregroundStyle(Theme.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).fontWeight(item.read ? .regular : .semibold)
                        if !item.body.isEmpty { Text(item.body).font(.subheadline).foregroundStyle(Theme.secondary) }
                        Text(item.date.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .onDelete(perform: inbox.delete)
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Notifications")
        .toolbar {
            if !inbox.items.isEmpty { Button("Clear", role: .destructive) { inbox.clear() } }
        }
        .onDisappear { inbox.markAllRead() }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var link: ScooterLink
    @EnvironmentObject private var rides: RideTracker
    @EnvironmentObject private var inbox: Inbox

    var body: some View {
        List {
            Section {
                Toggle("Connect automatically", isOn: $link.autoConnect)
                Toggle("Keep connection alive", isOn: $link.keepaliveEnabled)
                Button("Forget saved scooter", role: .destructive) { link.forgetScooter() }
            } header: {
                Text("Scooter connection")
            } footer: {
                Text("After the first connection the app reconnects by itself whenever the scooter is on and nearby, also in the background. Keepalive sends the phone's time every 2 s; without it the dashboard disconnects.")
            }

            GalliTokenSection()

            Section {
                MapsAppPicker()
            } header: {
                Text("Maps app")
            } footer: {
                Text("Opens for directions to your parked scooter, and for \"Open in maps\" while navigating. Google Maps opens in Safari if its app isn't installed.")
            }

            Section {
                Toggle("Record rides automatically", isOn: $rides.autoDetect)
                Toggle("Also without the scooter connected", isOn: $rides.detectWithoutScooter)
                    .disabled(!rides.autoDetect)
            } header: {
                Text("Rides")
            } footer: {
                Text("A ride starts after 20 s above 8 km/h (5 s with the scooter connected) and ends after 10 min stopped, or 1 min after the scooter switches off. Without the scooter the app needs location \"Always\" and may also record car or bus trips.")
            }

            Section {
                Toggle("Show incoming calls", isOn: $link.callAlertsEnabled)
                Picker("Show calls as", selection: $link.callAlertMode) {
                    ForEach(ScooterLink.TextMode.allCases) { Text($0.rawValue).tag($0) }
                }
            } header: {
                Text("Calls")
            } footer: {
                Text("While the phone rings, the dashboard shows INCOMING CALL. iOS does not tell apps who is calling.")
            }

            Section {
                Toggle("iPhone notifications", isOn: $inbox.pushEnabled)
                Label("WhatsApp, Instagram, SMS on the dashboard", systemImage: "bell.slash")
                    .foregroundStyle(Theme.secondary)
            } header: {
                Text("Notifications")
            } footer: {
                Text("Service reminders and scooter warnings can also appear as iPhone notifications. Other apps' notifications can't be shown on the dashboard: Apple doesn't let any app read them.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
    }
}

/// Paste-in field for the user's own Galli Maps token (kept in the Keychain, never in code).
private struct GalliTokenSection: View {
    @State private var hasToken = PlaceSearch.hasGalliToken
    @State private var draft = ""

    var body: some View {
        Section {
            if hasToken {
                Label("Token saved on this iPhone", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.success)
                Button("Remove token", role: .destructive) {
                    Keychain.set(nil, for: PlaceSearch.tokenKey)
                    hasToken = false
                }
            } else {
                SecureField("Paste your access token", text: $draft)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save token") {
                    let token = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if Keychain.set(token, for: PlaceSearch.tokenKey) { hasToken = !token.isEmpty }
                    draft = ""
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text("Galli Maps (Nepal place search)")
        } footer: {
            Text("Optional. Create a free account at gallimaps.com, generate an access token in its dashboard and paste it here. It's stored encrypted in the iPhone Keychain and only sent to Galli Maps with your searches.")
        }
    }
}

// MARK: - Privacy

struct PrivacyView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var parking: ParkingTracker
    @EnvironmentObject private var inbox: Inbox
    @Query private var rides: [Ride]
    @Query private var fuel: [FuelEntry]
    @Query private var records: [MaintenanceRecord]
    @Query private var expenses: [Expense]
    @Query private var awayUses: [AwayUse]
    @AppStorage("routeRetentionMonths") private var retention = 0
    @State private var confirm: Confirm?

    enum Confirm: String, Identifiable {
        case locations, everything
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                Label("Everything is stored only on this iPhone. No account, no server, no tracking.", systemImage: "iphone")
            } footer: {
                Text("Only when you search or ask for directions: the search text and your approximate location go to Apple Maps (and Galli Maps, if you added a token); a route's start and destination go to Apple Maps or, where Apple has no directions (like Nepal), to routing.openstreetmap.de. Nothing else leaves the phone.")
            }
            Section("Export (CSV, opens in Excel / Numbers / Sheets)") {
                ShareLink(item: DataTools.ridesCSV(rides), preview: SharePreview("Rides")) {
                    Label("Rides (\(rides.count))", systemImage: "road.lanes")
                }
                ShareLink(item: DataTools.fuelCSV(fuel), preview: SharePreview("Fuel")) {
                    Label("Fuel (\(fuel.count))", systemImage: "fuelpump")
                }
                ShareLink(item: DataTools.serviceCSV(records, expenses), preview: SharePreview("Service & expenses")) {
                    Label("Service & expenses (\(records.count + expenses.count))", systemImage: "wrench")
                }
                ShareLink(item: DataTools.awayCSV(awayUses), preview: SharePreview("Used while away")) {
                    Label("Used while away (\(awayUses.count))", systemImage: "person.fill.questionmark")
                }
            }
            Section {
                Picker("Keep ride routes", selection: $retention) {
                    Text("Forever").tag(0)
                    Text("1 year").tag(12)
                    Text("3 months").tag(3)
                    Text("1 month").tag(1)
                }
            } footer: {
                Text("Older routes are removed; distances and times stay for your reports.")
            }
            Section {
                Button("Delete all location history", role: .destructive) { confirm = .locations }
                Button("Delete all data", role: .destructive) { confirm = .everything }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Data & privacy")
        .onChange(of: retention) { _, months in DataTools.applyRetention(months: months, context: context) }
        .confirmationDialog(confirm == .everything ? "Delete all rides, refills, services, expenses, away-use records and notifications? This can't be undone."
                                                   : "Delete every ride route and the parking spot? Distances and times stay. This can't be undone.",
                            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if confirm == .everything {
                    DataTools.deleteEverything(context: context, parking: parking, inbox: inbox)
                } else {
                    DataTools.deleteLocationHistory(context: context, parking: parking)
                }
                confirm = nil
            }
        }
    }
}

// MARK: - About

struct AboutView: View {
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        Screen(title: "About") {
            Image("Logo")
                .resizable().scaledToFit().frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 27))
            Text("Ntorq Companion").font(.title2.weight(.bold))
            Text("Version \(version)").foregroundStyle(Theme.secondary)
            Card(title: "Open source") {
                Text("An independent app for the TVS Ntorq: dashboard navigation, rides, fuel and maintenance. Not made by or affiliated with TVS Motor Company. MIT licence.")
                    .font(.subheadline)
                Link("github.com/lagzenthakuri/ntorq-companion", destination: URL(string: "https://github.com/lagzenthakuri/ntorq-companion")!)
            }
            Card(title: "Ride safely") {
                Text("Don't use the phone while riding. Directions on the dashboard are a convenience; always follow road signs and traffic.")
                    .font(.subheadline)
            }
        }
    }
}
