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
            if nav.isNavigating {
                NavigatingView()
            } else {
                planner
            }
        }
    }

    /// Search, pick a place, look at the route, start.
    private var planner: some View {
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
            .frame(height: 300)
            .onChange(of: nav.route) { _, route in
                guard route != nil, let line = nav.routeLine else { return }
                let r = line.boundingMapRect
                withAnimation { camera = .rect(r.insetBy(dx: -r.width * 0.15 - 300, dy: -r.height * 0.15 - 300)) }
            }

            ScrollView {
                VStack(spacing: 16) {
                    if !link.isConnected {
                        Label("Not connected to the scooter. Directions will show on the phone, but not on the dashboard until you connect.",
                              systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(Theme.warning)
                    }
                    if nav.route != nil {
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

// MARK: - While riding

/// Full-screen riding view: map following you, the next turn big at the top,
/// arrival time and controls at the bottom. Keeps the screen on.
private struct NavigatingView: View {
    @EnvironmentObject private var nav: NavigationEngine
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        ZStack {
            Map(position: $camera) {
                UserAnnotation()
                if let line = nav.routeLine {
                    MapPolyline(line).stroke(Theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                }
                if let d = nav.destination {
                    Marker(d.name ?? "Destination", systemImage: "flag.checkered", coordinate: d.placemark.coordinate)
                        .tint(Theme.error)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls { MapCompass() }
            .ignoresSafeArea()

            VStack(spacing: 12) {
                TurnBanner()
                Spacer()
                if !camera.followsUserLocation {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation { camera = .userLocation(followsHeading: true, fallback: .automatic) }
                        } label: {
                            Label("Re-centre", systemImage: "location.north.line.fill")
                                .font(.headline).padding(.horizontal, 16).padding(.vertical, 12)
                                .background(Theme.surface, in: Capsule())
                        }
                    }
                }
                TripBar()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

/// The next manoeuvre: arrow, distance, what to do, and the one after it.
private struct TurnBanner: View {
    @EnvironmentObject private var nav: NavigationEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let c = nav.current {
                HStack(alignment: .center, spacing: 16) {
                    Image(systemName: ArrowSymbol.name(c.arrow))
                        .font(.system(size: 46, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 76, height: 76)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.arrow == .destination ? "Arrived" : Format.distance(meters: Double(c.distanceMeters)))
                            .font(.system(size: 40, weight: .heavy).monospacedDigit())
                            .minimumScaleFactor(0.6).lineLimit(1)
                        Text(c.instruction)
                            .font(.title3.weight(.semibold))
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)

                if let status = nav.status {
                    Divider().overlay(Theme.elevated)
                    Label(status, systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.warning)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                } else if let next = c.next {
                    Divider().overlay(Theme.elevated)
                    HStack(spacing: 8) {
                        Text("Then").font(.subheadline).foregroundStyle(Theme.secondary)
                        Image(systemName: ArrowSymbol.name(Maneuver.arrow(for: next)))
                        Text(next).font(.subheadline.weight(.medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(nav.status ?? "Finding your position…").font(.headline)
                }
                .padding(20)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.97), in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    }
}

/// Arrival time, time and distance left, and the controls.
private struct TripBar: View {
    @AppStorage(MapsApp.storageKey) private var mapsApp = MapsApp.google
    @EnvironmentObject private var nav: NavigationEngine
    @EnvironmentObject private var link: ScooterLink

    var body: some View {
        VStack(spacing: 12) {
            if let c = nav.current {
                HStack {
                    big(Date().addingTimeInterval(Double(c.etaMinutes) * 60).formatted(date: .omitted, time: .shortened), "arrival")
                    big("\(c.etaMinutes) min", "left")
                    big(Format.distance(meters: Double(c.remainingMeters)), "to go")
                }
            }
            HStack(spacing: 10) {
                Button { nav.voiceOn.toggle() } label: {
                    Image(systemName: nav.voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(nav.voiceOn ? "Mute voice" : "Unmute voice")

                Label(link.showing != nil ? "Dashboard" : "Dashboard off",
                      systemImage: link.showing != nil ? "checkmark.circle.fill" : "xmark.circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(link.showing != nil ? Theme.success : Theme.secondary)
                    .frame(maxWidth: .infinity)

                Button { nav.openInMapsApp() } label: { Image(systemName: "map").frame(width: 24, height: 24) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Open in \(mapsApp.title)")

                Button(role: .destructive) { nav.stop() } label: {
                    Text("End").fontWeight(.bold).frame(width: 64)
                }
                .buttonStyle(.borderedProminent).tint(Theme.error)
            }
            .controlSize(.large)
        }
        .padding(16)
        .background(Theme.surface.opacity(0.97), in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    }

    private func big(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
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
            PasteButton(payloadType: String.self) { strings in
                guard let text = strings.first else { return }
                DispatchQueue.main.async { nav.useGoogleMaps(text) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            Text("Can't find it here? Open the place in Google Maps, tap Share → Copy, then Paste. The app goes to Google's exact pin.")
                .font(.caption).foregroundStyle(Theme.secondary)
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
    @AppStorage(MapsApp.storageKey) private var mapsApp = MapsApp.google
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
                Button { nav.openInMapsApp() } label: {
                    Label("Open in \(mapsApp.title)", systemImage: "map").frame(maxWidth: .infinity)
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
