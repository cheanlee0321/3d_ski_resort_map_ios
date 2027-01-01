import Foundation
import UserNotifications
import Combine

struct WatchSession: Codable, Equatable {
    let id: String
    let label: String
    let startedAt: Date
    let deadline: Date
}

/// Manages safety check-in ("Watch") session deadlines and overdue local notifications.
@MainActor
final class WatchSessionManager: ObservableObject {
    @Published private(set) var activeSession: WatchSession?
    @Published private(set) var remainingSec: Int64 = 0

    private let notificationId = "skiresort3d.watch.overdue"
    private let storageKey = "skiresort3d.ios.watch_session.v1"
    private var countdownTimer: Timer?

    var isActive: Bool { activeSession != nil }

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(WatchSession.self, from: data) {
            activeSession = decoded
            startTimer()
        }
    }

    func startSession(label: String, durationMinutes: Int) {
        let now = Date()
        let deadline = now.addingTimeInterval(TimeInterval(max(5, durationMinutes) * 60))
        let session = WatchSession(id: UUID().uuidString, label: label, startedAt: now, deadline: deadline)
        activeSession = session
        save(session)
        scheduleNotification(for: session)
        startTimer()
    }

    func extendSession(minutes: Int) {
        guard let current = activeSession else { return }
        let base = max(Date(), current.deadline)
        let updated = WatchSession(
            id: current.id,
            label: current.label,
            startedAt: current.startedAt,
            deadline: base.addingTimeInterval(TimeInterval(max(1, minutes) * 60))
        )
        activeSession = updated
        save(updated)
        updateRemaining()
        scheduleNotification(for: updated)
    }

    func stopSession() {
        activeSession = nil
        remainingSec = 0
        countdownTimer?.invalidate()
        countdownTimer = nil
        UserDefaults.standard.removeObject(forKey: storageKey)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationId])
    }

    private func startTimer() {
        countdownTimer?.invalidate()
        updateRemaining()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateRemaining() }
        }
    }

    private func updateRemaining() {
        guard let deadline = activeSession?.deadline else {
            remainingSec = 0
            return
        }
        remainingSec = Int64(deadline.timeIntervalSinceNow)
    }

    private func save(_ session: WatchSession) {
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func scheduleNotification(for session: WatchSession) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            center.removePendingNotificationRequests(withIdentifiers: [self.notificationId])
            let content = UNMutableNotificationContent()
            content.title = "SkiResort3D Watch Reminder"
            content.body = "Check-in deadline reached for \(session.label). Confirm you are safe or extend your session."
            content.sound = .default
            let interval = max(5, session.deadline.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let req = UNNotificationRequest(identifier: self.notificationId, content: content, trigger: trigger)
            center.add(req)
        }
    }
}
