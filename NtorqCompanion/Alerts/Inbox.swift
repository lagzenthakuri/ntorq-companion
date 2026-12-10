import Foundation
import UserNotifications

/// The app's own notification centre: things Ntorq Companion noticed (ride saved, service
/// due, battery low…), kept on the phone. Important ones also become iOS notifications.
final class Inbox: ObservableObject {

    struct Item: Codable, Identifiable, Equatable {
        enum Kind: String, Codable { case ride, service, health, parking, info }
        var id = UUID()
        var date: Date
        var kind: Kind
        var title: String
        var body: String
        var read = false

        var symbol: String {
            switch kind {
            case .ride: return "road.lanes"
            case .service: return "wrench.and.screwdriver.fill"
            case .health: return "heart.text.square.fill"
            case .parking: return "parkingsign.circle.fill"
            case .info: return "info.circle.fill"
            }
        }
    }

    @Published private(set) var items: [Item] = Inbox.load()
    @Published var pushEnabled = UserDefaults.standard.object(forKey: "pushAlerts") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(pushEnabled, forKey: "pushAlerts")
            if pushEnabled { requestPermission() }
        }
    }

    var unread: Int { items.filter { !$0.read }.count }

    /// Adds an item. `key` stops repeats (e.g. one "battery low" per day).
    func post(_ kind: Item.Kind, _ title: String, _ body: String, key: String? = nil, push: Bool = false) {
        if let key {
            let k = "inbox.once.\(key)"
            guard !UserDefaults.standard.bool(forKey: k) else { return }
            UserDefaults.standard.set(true, forKey: k)
        }
        items.insert(Item(date: Date(), kind: kind, title: title, body: body), at: 0)
        if items.count > 200 { items.removeLast(items.count - 200) }
        save()
        if push && pushEnabled { Self.notify(id: key ?? UUID().uuidString, title: title, body: body, at: nil) }
    }

    func markAllRead() {
        guard unread > 0 else { return }
        for i in items.indices { items[i].read = true }
        save()
    }

    func delete(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// iOS notification now (`at` nil) or at a date. Same id replaces the earlier one.
    static func notify(id: String, title: String, body: String, at date: Date?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var trigger: UNNotificationTrigger?
        if let date {
            guard date > Date() else { return }
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel(prefix: String) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix(prefix) })
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: "inbox") }
    }

    private static func load() -> [Item] {
        UserDefaults.standard.data(forKey: "inbox").flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }
}
