import Combine
import Foundation
import NtorqProtocol

/// Turns scooter readings into inbox warnings (at most once a day per problem).
final class HealthAlerts {
    private var bag: Set<AnyCancellable> = []

    init(link: ScooterLink, inbox: Inbox) {
        let day = { Date().formatted(.iso8601.year().month().day()) }

        link.$engine.compactMap { $0 }
            .removeDuplicates { HealthRules.battery($0.batteryVolts) == HealthRules.battery($1.batteryVolts) }
            .sink { e in
                guard HealthRules.battery(e.batteryVolts) == .warning else { return }
                inbox.post(.health, "Scooter battery low",
                           String(format: "%.1f V. Ride for a while or have the battery checked.", e.batteryVolts),
                           key: "battery.\(day())", push: true)
            }
            .store(in: &bag)

        link.$engine.compactMap { $0 }
            .filter { HealthRules.engineTemp($0.engineTempC) == .warning }
            .sink { e in
                inbox.post(.health, "Engine very hot", "\(e.engineTempC) °C. Stop and let it cool.",
                           key: "hot.\(day())", push: true)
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
