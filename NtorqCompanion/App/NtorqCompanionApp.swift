import SwiftUI

@main
struct NtorqCompanionApp: App {
    @StateObject private var link = ScooterLink()
    @StateObject private var nav = NavigationEngine()

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("Dashboard", systemImage: "gauge.with.dots.needle.33percent") }
                NavigateView()
                    .tabItem { Label("Navigate", systemImage: "map") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .environmentObject(link)
            .environmentObject(nav)
            .onAppear {
                let scooter = link
                nav.onDashboard = { [weak scooter] message in
                    guard let scooter else { return }
                    if let message { scooter.showLive(message) } else { scooter.stopShowing() }
                }
            }
        }
    }
}
