import MapKit
import SwiftUI
import UIKit

/// Which maps app opens for directions (to the parked scooter, or the navigation destination).
/// Chosen by the user and remembered; Google Maps by default.
enum MapsApp: String, CaseIterable, Identifiable {
    case google, apple

    static let storageKey = "mapsApp"
    static var current: MapsApp {
        UserDefaults.standard.string(forKey: storageKey).flatMap(MapsApp.init) ?? .google
    }

    var id: String { rawValue }
    var title: String { self == .google ? "Google Maps" : "Apple Maps" }

    /// Directions from where you are to the coordinate.
    func directions(to c: CLLocationCoordinate2D, name: String?, walking: Bool) {
        switch self {
        case .google:
            let dest = "\(c.latitude),\(c.longitude)"
            let app = URL(string: "comgooglemaps://?daddr=\(dest)&directionsmode=\(walking ? "walking" : "driving")")!
            let web = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(dest)&travelmode=\(walking ? "walking" : "driving")")!
            // Without the Google Maps app installed, the website opens instead.
            UIApplication.shared.open(app, options: [:]) { ok in
                if !ok { UIApplication.shared.open(web) }
            }
        case .apple:
            let item = MKMapItem(placemark: MKPlacemark(coordinate: c))
            item.name = name
            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey:
                walking ? MKLaunchOptionsDirectionsModeWalking : MKLaunchOptionsDirectionsModeDriving])
        }
    }
}

/// Google Maps | Apple Maps switch; the same choice everywhere in the app.
struct MapsAppPicker: View {
    @AppStorage(MapsApp.storageKey) private var choice = MapsApp.google

    var body: some View {
        Picker("Directions in", selection: $choice) {
            ForEach(MapsApp.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}
