import Combine
import Foundation
import NtorqProtocol
import RideCore

/// Builds the fuel-gauge mileage estimate (see `FuelGauge`) from live dashboard readings.
///
/// It records one sample each time the fuel level changes while connected — the odometer at
/// that moment — so the distance ridden at each bar level is known. The samples are kept on
/// disk, so the estimate survives the app being closed.
final class FuelMileageTracker: ObservableObject {

    @Published private(set) var estimate: FuelGauge.Estimate?

    private let link: ScooterLink
    private var bag: Set<AnyCancellable> = []
    private var samples: [FuelGauge.Sample] = FuelMileageTracker.load()
    private static let key = "fuelGaugeSamples"
    private static let maxSamples = 400

    init(link: ScooterLink) {
        self.link = link
        estimate = FuelGauge.estimate(samples)
        link.$speedometer.compactMap { $0 }
            .sink { [weak self] s in self?.received(s) }
            .store(in: &bag)
    }

    private func received(_ s: Speedometer) {
        guard link.isConnected, s.distanceKm > 0 else { return }
        // Only the points where the level changes matter; the gauge updates many times a second.
        if let last = samples.last, last.fuelBars == s.fuelBars { return }
        samples.append(.init(date: Date(), distanceKm: s.distanceKm, fuelBars: s.fuelBars))
        if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
        estimate = FuelGauge.estimate(samples)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(samples) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private static func load() -> [FuelGauge.Sample] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([FuelGauge.Sample].self, from: $0) } ?? []
    }
}
