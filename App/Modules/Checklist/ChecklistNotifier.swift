import ChecklistCore
import Foundation
import UserNotifications

/// What the Settings screen shows about notification permission.
enum ChecklistNotificationPermission: Sendable, Equatable {
    case unknown
    case notDetermined
    case denied
    case allowed

    var title: String {
        switch self {
        case .unknown: "Checking…"
        case .notDetermined: "Not set up"
        case .denied: "Off"
        case .allowed: "On"
        }
    }
}

/// Everything the notification center should reflect after a change.
struct ChecklistNotificationUpdate: Sendable, Equatable {
    var reminders: [ChecklistReminder]
    /// `"<task uuid>|<occurrence key>"` for every open task. Delivered reminders for anything
    /// else (completed, skipped, moved or deleted occurrences) are cleared.
    var currentOccurrences: Set<String>

    static func token(taskID: String, occurrenceKey: String) -> String {
        "\(taskID)|\(occurrenceKey)"
    }
}

protocol ChecklistNotifier: Sendable {
    func permission() async -> ChecklistNotificationPermission
    /// Shows the system prompt. Call only from an explicit user action.
    func requestPermission() async throws -> Bool
    func apply(_ update: ChecklistNotificationUpdate) async
}

/// Schedules Checklist reminders with `UNUserNotificationCenter`. Every call runs off the main
/// actor and only exchanges Sendable values with it.
struct LiveChecklistNotifier: ChecklistNotifier {
    func permission() async -> ChecklistNotificationPermission {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized, .provisional, .ephemeral:
            return .allowed
        @unknown default:
            return .unknown
        }
    }

    func requestPermission() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func apply(_ update: ChecklistNotificationUpdate) async {
        let center = UNUserNotificationCenter.current()
        let prefix = ChecklistReminderIDs.requestPrefix

        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        if !ours.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ours)
        }
        // Checklist no longer shows a count; clear any count an older version left behind.
        try? await center.setBadgeCount(0)

        let delivered = await center.deliveredNotifications()
        let stale = delivered.compactMap { notification -> String? in
            let request = notification.request
            guard request.identifier.hasPrefix(prefix) else { return nil }
            let info = request.content.userInfo
            let taskID = info[ChecklistReminderIDs.taskKey] as? String ?? ""
            let occurrence = info[ChecklistReminderIDs.occurrenceKey] as? String ?? ""
            let token = ChecklistNotificationUpdate.token(taskID: taskID, occurrenceKey: occurrence)
            return update.currentOccurrences.contains(token) ? nil : request.identifier
        }
        if !stale.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }

        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        default:
            return
        }
        let calendar = Calendar.current

        for reminder in update.reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.categoryIdentifier = ChecklistReminderIDs.category
            content.threadIdentifier = "checklist"
            content.userInfo = [
                ShlumNotificationKeys.module: ShlumAppID.checklist.rawValue,
                ChecklistReminderIDs.taskKey: reminder.taskID.uuidString,
                ChecklistReminderIDs.occurrenceKey: reminder.occurrenceKey,
            ]
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }
}

/// Used for UI tests: never touches the notification center and never asks for permission.
struct SilentChecklistNotifier: ChecklistNotifier {
    func permission() async -> ChecklistNotificationPermission { .notDetermined }
    func requestPermission() async throws -> Bool { false }
    func apply(_ update: ChecklistNotificationUpdate) async {}
}
