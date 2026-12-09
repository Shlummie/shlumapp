import Foundation
import MathCore
import UserNotifications

/// The optional daily practice reminder: up to three one-shot local notifications, one per day for the next
/// three days, rescheduled whenever the time, the set, or the day changes.
@MainActor
enum MathReminder {
    static let category = "\(ShlumAppID.math.rawValue).reminder"
    static let daysAhead = 3
    static let offMessage = "Reminders are off."
    private static let identifierPrefix = "\(ShlumAppID.math.rawValue).reminder."

    static var identifiers: [String] {
        (1...daysAhead).map { "\(identifierPrefix)d\($0)" }
    }

    static func notificationCategory() -> UNNotificationCategory {
        UNNotificationCategory(identifier: category, actions: [], intentIdentifiers: [], options: [])
    }

    /// Asks for permission. Only called when the person turns the reminder on.
    static func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func removeAll() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// Replaces the scheduled reminders and returns the status line for Settings.
    static func reschedule(time: TimeOnly, questionCount: Int, todayCompleted: Bool, now: Date) async -> String {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)

        let authorization = await center.notificationSettings().authorizationStatus
        switch authorization {
        case .authorized, .provisional, .ephemeral:
            break
        case .denied:
            return "Notifications are off for shlumapp. Allow them in the Settings app."
        default:
            return "Turn the reminder off and on again to allow notifications."
        }

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        guard var first = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: startOfToday) else {
            return offMessage
        }
        if first <= now || todayCompleted {
            first = calendar.date(byAdding: .day, value: 1, to: first) ?? first
        }
        guard let end = calendar.date(byAdding: .day, value: daysAhead, to: startOfToday) else { return offMessage }

        var at = first
        var index = 0
        do {
            while at < end && index < daysAhead {
                index += 1
                let content = UNMutableNotificationContent()
                content.title = "Daily practice"
                content.body = "Your \(questionCount) questions are ready."
                content.sound = .default
                content.categoryIdentifier = category
                content.userInfo = [ShlumNotificationKeys.module: ShlumAppID.math.rawValue]
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                try await center.add(UNNotificationRequest(identifier: "\(identifierPrefix)d\(index)", content: content, trigger: trigger))
                guard let next = calendar.date(byAdding: .day, value: 1, to: at) else { break }
                at = next
            }
        } catch {
            return "Reminders could not be scheduled."
        }

        let dayText = calendar.isDate(first, inSameDayAs: now) ? "today" : "tomorrow"
        return "Next reminder: \(dayText) at \(first.formatted(date: .omitted, time: .shortened))."
    }
}
