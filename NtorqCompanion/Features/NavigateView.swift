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
                    if let line = nav.routeLine {
                        MapPolyline(line).stroke(Theme.accent, lineWidth: 6)
                    }
                    if let d = nav.destination {
                        Marker(d.name ?? "Destination", coordinate: d.placemark.coordinate)
                    }
                }
                .frame(height: nav.isNavigating ? 240 : 300)
                .onChange(of: nav.route) { _, route in
                    guard route != nil, let line = nav.routeLine, !nav.isNavigating else { return }
                    let r = line.boundingMapRect
                    withAnimation { camera = .rect(r.insetBy(dx: -r.width * 0.15 - 300, dy: -r.height * 0.15 - 300)) }
                }
                .onChange(of: nav.isNavigating) { _, on in
                    withAnimation { camera = on ? .userLocation(followsHeading: true, fallback: .automatic)
                                                : .userLocation(fallback: .automatic) }
                }

                ScrollView {
                    VStack(spacing: 16) {
                        if !link.isConnected {
                            Label("Not connected to the scooter. Directions will show here, but not on the dashboard until you connect.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(Theme.warning)
                        }
                        if nav.isNavigating {
                            CurrentStepCard()
                        } else if nav.route != nil {
                            RouteCard()
                        } else if nav.destination != nil {
                            PendingRouteCard()
                        } else {
                            SearchCard()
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
            ForEach(nav.results) { place in
                Button { nav.choose(place) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).fontWeight(.semibold)
                        Text([place.subtitle, place.source.rawValue].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            if let s = nav.status { Text(s).font(.footnote).foregroundStyle(Theme.secondary) }
            Text(PlaceSearch.hasGalliToken
                 ? "Places from Galli Maps and Apple Maps. Routes from Apple Maps, or OpenStreetMap where Apple has none (like Nepal)."
                 : "Places from Apple Maps. Add a free Galli Maps token in More → Settings for much better Nepal search. Routes from Apple Maps or OpenStreetMap.")
                .font(.caption).foregroundStyle(Theme.secondary)
        }
    }
}

/// A place is chosen but there is no route yet: finding one, or it failed.
private struct PendingRouteCard: View {
    @EnvironmentObject private var nav: NavigationEngine

    var body: some View {
        Card(title: nav.destination?.name ?? "Destination") {
            if nav.routing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding a route…").foregroundStyle(Theme.secondary)
                }
            } else {
                Label("No route found", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                if let s = nav.status { Text(s).font(.footnote).foregroundStyle(Theme.secondary) }
                Button { nav.retryRoute() } label: {
                    Label("Try again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                Button { nav.openInGoogleMaps() } label: {
                    Label("Open in Google Maps", systemImage: "map").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            Button("Change destination", role: .destructive) { nav.clearDestination() }
                .frame(maxWidth: .infinity)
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
                ForEach(Array(r.steps.prefix(5).enumerated()), id: \.offset) { _, step in
                    HStack {
                        Image(systemName: ArrowSymbol.name(Maneuver.arrow(for: step.instruction))).frame(width: 24)
                        Text(step.instruction).font(.subheadline)
                        Spacer()
                        Text(Format.distance(meters: step.distance)).font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                if r.steps.count > 5 {
                    Text("+ \(r.steps.count - 5) more turns").font(.caption).foregroundStyle(Theme.secondary)
                }
                Text(r.source == "OpenStreetMap" ? "Route: © OpenStreetMap contributors" : "Route: Apple Maps")
                    .font(.caption2).foregroundStyle(Theme.secondary)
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
            if let s = nav.status { Text(s).font(.footnote).foregroundStyle(Theme.warning) }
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
