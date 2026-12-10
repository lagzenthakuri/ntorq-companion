import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Show incoming calls", isOn: $link.callAlertsEnabled)
                    Picker("Show calls as", selection: $link.callAlertMode) {
                        ForEach(ScooterLink.TextMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                } header: {
                    Text("Calls")
                } footer: {
                    Text("While the phone rings, the dashboard shows INCOMING CALL. iOS does not tell apps who is calling, so no name or number. Works while this app is open or navigating.")
                }

                Section {
                    Label("WhatsApp, Instagram, SMS and other app notifications", systemImage: "bell.slash")
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Not possible on iPhone: Apple does not let any app read other apps' notifications. Only accessories with Apple's notification service (like smartwatches) get them, and this TVS dashboard doesn't support it.")
                }

                Section {
                    Toggle("Connect automatically", isOn: $link.autoConnect)
                    Toggle("Keep connection alive", isOn: $link.keepaliveEnabled)
                    Button("Forget saved scooter", role: .destructive) { link.forgetScooter() }
                } header: {
                    Text("Connection")
                } footer: {
                    Text("Auto-connect: once you've connected one time, the app reconnects by itself when the scooter is on and nearby, also in the background. Keepalive sends the phone's time every 2 s; without it the dashboard disconnects.")
                }

                Section {
                    Text("Ntorq Companion 0.7 · open source (MIT)").foregroundStyle(.secondary)
                    NavigationLink { LogView() } label: { Label("Technical log", systemImage: "doc.text.magnifyingglass") }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
