import MapKit
import NtorqProtocol
import RideCore
import SwiftUI

struct NavigateView: View {
    @EnvironmentObject private var nav: NavigationEngine
    @EnvironmentObject private var link: ScooterLink
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Map(position: $camera) {
                    UserAnnotation()
                    if let route = nav.route {
                        MapPolyline(route.polyline).stroke(.blue, lineWidth: 6)
                    }
                    if let d = nav.destination {
                        Marker(d.name ?? "Destination", coordinate: d.placemark.coordinate)
                    }
                }
                .frame(height: nav.isNavigating ? 240 : 300)

                ScrollView {
                    VStack(spacing: 16) {
                        if !link.isConnected {
                            Label("Not connected to the scooter. Directions will show here, but not on the dashboard until you connect.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                        if nav.isNavigating {
                            CurrentStepCard()
                        } else if nav.route != nil {
                            RouteCard()
                        } else {
                            SearchCard()
                        }
                        if let s = nav.status {
                            Text(s).font(.footnote).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding()
                }
                .background(Theme.background)
            }
            .navigationTitle("Navigate")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { nav.requestLocation() }
        }
    }
}

private struct SearchCard: View {
    @EnvironmentObject private var nav: NavigationEngine

    var body: some View {
        Card(title: "Where to?") {
            HStack {
                TextField("Search a place, e.g. Thamel", text: $nav.query)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.search)
                    .onSubmit { nav.search() }
                Button { nav.search() } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.borderedProminent)
            }
            if nav.searching { ProgressView() }
            ForEach(nav.results, id: \.self) { item in
                Button { nav.choose(item) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name ?? "Place").fontWeight(.semibold)
                        Text(item.placemark.title ?? "").font(.caption).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            Text("Routes come from Apple Maps. iOS does not let other apps read Google Maps' directions; you can still open Google Maps for voice once navigation starts.")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
    }
}

private struct RouteCard: View {
    @EnvironmentObject private var nav: NavigationEngine

    var body: some View {
        Card(title: nav.destination?.name ?? "Route") {
            if let r = nav.route {
                HStack {
                    Stat(value: Format.distance(meters: r.distance), label: "distance")
                    Stat(value: Format.duration(seconds: r.expectedTravelTime), label: "by car (scooter similar)")
                }
                ForEach(Array(r.steps.filter { !$0.instructions.isEmpty }.prefix(4).enumerated()), id: \.offset) { _, step in
                    HStack {
                        Image(systemName: ArrowSymbol.name(Maneuver.arrow(for: step.instructions))).frame(width: 24)
                        Text(step.instructions).font(.subheadline)
                    }
                }
            }
            Button { nav.start() } label: {
                Label("Start navigation", systemImage: "location.north.line.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            Button("Change destination", role: .destructive) { nav.clearDestination() }
                .frame(maxWidth: .infinity)
        }
    }
}

private struct CurrentStepCard: View {
    @EnvironmentObject private var nav: NavigationEngine
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        Card(title: "Navigating") {
            if let c = nav.current {
                HStack(spacing: 16) {
                    Image(systemName: ArrowSymbol.name(c.arrow))
                        .font(.system(size: 54, weight: .bold))
                        .foregroundStyle(.blue)
                        .frame(width: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Format.distance(meters: Double(c.distanceMeters))).font(.largeTitle.weight(.bold).monospacedDigit())
                        Text(c.instruction).font(.headline)
                    }
                }
                if let next = c.next {
                    Text("Then: \(next)").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                HStack {
                    Stat(value: Format.distance(meters: Double(c.remainingMeters)), label: "remaining")
                    Stat(value: "\(c.etaMinutes) min", label: "time left")
                }
            } else {
                ProgressView("Waiting for GPS…")
            }
            Label(link.showing != nil ? "Sending to dashboard" : "Not on dashboard (connect first)",
                  systemImage: link.showing != nil ? "checkmark.circle.fill" : "xmark.circle")
                .font(.footnote).foregroundStyle(link.showing != nil ? .green : .secondary)
            HStack {
                Button { nav.openInGoogleMaps() } label: {
                    Label("Google Maps voice", systemImage: "speaker.wave.2.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) { nav.stop() } label: { Text("Stop").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            Text("Keep this app running in the background (blue location pill) so the dashboard keeps updating while Google Maps speaks.")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
    }

}
