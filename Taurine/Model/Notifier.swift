import Foundation
import UserNotifications

/// The notifications: the timer ran out (with buttons to add time), and
/// Taurine stopped by itself
enum Notifier {
    static let doneCategory = "taurine.done"
    static let add30 = "taurine.add30"
    static let add60 = "taurine.add60"

    static func setUp(delegate: UNUserNotificationCenterDelegate) {
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        let category = UNNotificationCategory(
            identifier: doneCategory,
            actions: [
                UNNotificationAction(identifier: add30, title: "30 more minutes"),
                UNNotificationAction(identifier: add60, title: "1 more hour"),
            ],
            intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    /// Asks once; macOS remembers the answer
    static func requestPermission(_ done: (@Sendable (Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            done?(granted)
        }
    }

    static func timerEnded(stillAwake: [Reason]) {
        let content = UNMutableNotificationContent()
        content.title = "Time's up"
        if stillAwake.isEmpty {
            content.body = "Your Mac can sleep again."
        } else {
            let texts = stillAwake.map(\.text)
            content.body = "Still awake: \(TriggerEvaluator.list(texts))."
        }
        content.categoryIdentifier = doneCategory
        post(content, id: "taurine.timer")
    }

    static func autoStop(_ message: String) {
        let content = UNMutableNotificationContent()
        content.title = "Taurine stopped"
        content.body = message
        post(content, id: "taurine.autostop")
    }

    private static func post(_ content: UNMutableNotificationContent, id: String) {
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
