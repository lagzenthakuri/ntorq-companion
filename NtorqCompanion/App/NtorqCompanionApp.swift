import SwiftUI

@main
struct NtorqCompanionApp: App {
    // Created in init (not lazily by a view) so that when iOS relaunches the app in the
    // background to reconnect the scooter, the Bluetooth manager exists straight away.
    private let link: ScooterLink
    private let nav: NavigationEngine
    private let parking: ParkingTracker

    init() {
        let link = ScooterLink()
        let nav = NavigationEngine()
        let parking = ParkingTracker()
        nav.onDashboard = { [weak link] message in
            guard let link else { return }
            if let message { link.showLive(message) } else { link.stopShowing() }
        }
        link.onConnected = { [weak parking] in parking?.scooterConnected() }
        link.onDisconnected = { [weak parking] in parking?.scooterDisconnected() }
        self.link = link
        self.nav = nav
        self.parking = parking
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "scooter") }
                NavigateView()
                    .tabItem { Label("Navigate", systemImage: "map") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .tint(Theme.accent)
            .preferredColorScheme(.dark)
            .environmentObject(link)
            .environmentObject(nav)
            .environmentObject(parking)
        }
    }
}
