import Foundation
import UserNotifications

@MainActor
final class CheckInReminder {
    static let shared = CheckInReminder()
    static let hour = 19
    private let center = UNUserNotificationCenter.current()
    private let savedIDKey = "gigi.daily-check-in.notification"
    private var account: String?
    private var session = UUID()

    private func prefix(for owner: String) -> String { "gigi.daily-check-in." + owner.lowercased() + "." }

    private var savedID: String? {
        get { UserDefaults.standard.string(forKey: savedIDKey) }
        set { UserDefaults.standard.set(newValue, forKey: savedIDKey) }
    }

    func setAccount(_ owner: String?) {
        if account != owner { session = UUID() }
        account = owner
        if let id = savedID, owner.map({ id.hasPrefix(prefix(for: $0)) }) != true { cancel(id) }
    }

    struct Status {
        let authorization: UNAuthorizationStatus
        let scheduled: Bool
        var canDeliver: Bool {
            switch authorization {
            case .authorized, .provisional, .ephemeral: return true
            default: return false
            }
        }
    }

    func status(for owner: String) async -> Status {
        let settings = await center.notificationSettings()
        let pending = await center.pendingNotificationRequests()
        let scheduled = account == owner && pending.contains { $0.identifier.hasPrefix(prefix(for: owner)) }
        return Status(authorization: settings.authorizationStatus, scheduled: scheduled)
    }

    func enable(for owner: String) async throws {
        guard owner == account else { throw CancellationError() }
        let currentSession = session
        let status = await status(for: owner)
        guard currentSession == session else { throw CancellationError() }
        if status.authorization == .notDetermined {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
        } else if !status.canDeliver || status.scheduled { return }
        guard currentSession == session else { throw CancellationError() }
        if let oldID = savedID { cancel(oldID) }
        let id = prefix(for: owner) + UUID().uuidString.lowercased()
        let content = UNMutableNotificationContent()
        content.title = "Daily check-in"
        content.body = "View your daily check-in in Gigi."
        content.sound = .default
        var time = DateComponents()
        time.hour = Self.hour
        time.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        savedID = id
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            guard currentSession == session, savedID == id else { throw CancellationError() }
        } catch {
            cancel(id)
            throw error
        }
    }

    func disable(for owner: String) async {
        guard owner == account else { return }
        let revision = UUID()
        session = revision
        if let id = savedID { cancel(id) }
        let pending = await center.pendingNotificationRequests()
        guard session == revision else { return }
        for request in pending where request.identifier.hasPrefix(prefix(for: owner)) { cancel(request.identifier) }
    }

    private func cancel(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
        if savedID == id { savedID = nil }
    }
}
