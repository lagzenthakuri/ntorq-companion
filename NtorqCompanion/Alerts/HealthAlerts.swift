import Combine
import Foundation
import NtorqProtocol

/// Turns scooter readings into inbox warnings (at most once a day per problem).
/// Battery and temperature must stay bad for a while first, so a voltage dip while the
/// starter cranks, or one hot reading, doesn't send a notification.
final class HealthAlerts {
    private var bag: Set<AnyCancellable> = []
    private var lowBattery = SustainedAlarm(seconds: 120)
    private var hotEngine = SustainedAlarm(seconds: 120)

    init(link: ScooterLink, inbox: Inbox) {
        let day = { Date().formatted(.iso8601.year().month().day()) }

        link.$engine.compactMap { $0 }
            .sink { [weak self] e in
                guard let self else { return }
                let now = Date()
                if self.lowBattery.update(bad: HealthRules.battery(e.batteryVolts) == .warning, at: now) {
                    inbox.post(.health, "Scooter battery low",
                               String(format: "%.1f V for over 2 minutes. Ride for a while or have the battery checked.", e.batteryVolts),
                               key: "battery.\(day())", push: true)
                }
                if self.hotEngine.update(bad: HealthRules.engineTemp(e.engineTempC) == .warning, at: now) {
                    inbox.post(.health, "Engine very hot", "\(e.engineTempC) °C for over 2 minutes. Stop and let it cool.",
                               key: "hot.\(day())", push: true)
                }
            }
            .store(in: &bag)

        link.$status.compactMap { $0 }
            .filter { $0.milBlinkCode != 0 }
            .sink { s in
                inbox.post(.health, "Check-engine code \(s.milBlinkCode)", "The ECU reported a fault. Show this code at service.",
                           key: "mil.\(s.milBlinkCode).\(day())", push: true)
            }
            .store(in: &bag)
    }
}
