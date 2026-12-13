import RideCore
import SwiftData
import SwiftUI

@main
struct NtorqCompanionApp: App {
    // Everything is created in init (not lazily by a view) so that when iOS relaunches the
    // app in the background, for the scooter or a location wake-up, it all exists at once.
    private let container: ModelContainer
    private let link: ScooterLink
    private let location: LocationHub
    private let nav: NavigationEngine
    private let parking: ParkingTracker
    private let rides: RideTracker
    private let inbox: Inbox
    private let healthAlerts: HealthAlerts
    private let usageWatcher: UsageWatcher
    private let fuelMileage: FuelMileageTracker

    init() {
        let container = Store.makeContainer()
        let inbox = Inbox()
        let link = ScooterLink()
        let location = LocationHub()
        let nav = NavigationEngine(location: location)
        let parking = ParkingTracker(location: location)
        let rides = RideTracker(location: location, context: container.mainContext)

        nav.onDashboard = { [weak link] message in
            guard let link else { return }
            if let message { link.showLive(message) } else { link.stopShowing() }
        }
        link.onConnected = { [weak parking, weak rides] in
            parking?.scooterConnected()
            rides?.scooter(connected: true)
        }
        link.onDisconnected = { [weak parking, weak rides] in
            parking?.scooterDisconnected()
            rides?.scooter(connected: false)
        }
        rides.onRideSaved = { [weak inbox] ride in
            inbox?.post(.ride, "Ride saved: \(Format.km(ride.distanceKm))",
                        "\(Format.duration(seconds: ride.durationSeconds)) · top \(Int(ride.maxSpeedKph)) km/h")
        }
        DataTools.applyRetention(months: UserDefaults.standard.integer(forKey: "routeRetentionMonths"),
                                 context: container.mainContext)

        self.container = container
        self.inbox = inbox
        self.link = link
        self.location = location
        self.nav = nav
        self.parking = parking
        self.rides = rides
        self.healthAlerts = HealthAlerts(link: link, inbox: inbox)
        self.usageWatcher = UsageWatcher(link: link, parking: parking, location: location,
                                         context: container.mainContext, inbox: inbox)
        self.fuelMileage = FuelMileageTracker(link: link)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
            .preferredColorScheme(.dark)
            .environmentObject(link)
            .environmentObject(location)
            .environmentObject(nav)
            .environmentObject(parking)
            .environmentObject(rides)
            .environmentObject(inbox)
            .environmentObject(fuelMileage)
        }
        .modelContainer(container)
    }
}

/// The five tabs from the product spec.
private struct RootView: View {
    @EnvironmentObject private var inbox: Inbox

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "scooter") }
            NavigateView()
                .tabItem { Label("Navigate", systemImage: "map.fill") }
            AnalyticsView()
                .tabItem { Label("Analytics", systemImage: "chart.bar.fill") }
            FuelView()
                .tabItem { Label("Fuel", systemImage: "fuelpump.fill") }
            MoreView()
                .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
                .badge(inbox.unread)
        }
    }
}
