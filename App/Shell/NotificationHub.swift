import Foundation
import UserNotifications

/// The app's single notification delegate. It registers every tool's categories and routes
/// each response to the tool named in the notification's userInfo.
@MainActor
final class NotificationHub: NSObject, UNUserNotificationCenterDelegate {
    private let registry: ModuleRegistry

    init(registry: ModuleRegistry) {
        self.registry = registry
        super.init()
    }

    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories(registry.notificationCategories())
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let routed = Self.route(response)
        await registry.handle(routed)
    }

    nonisolated private static func route(_ response: UNNotificationResponse) -> ShlumNotificationResponse {
        let request = response.notification.request
        var payload: [String: String] = [:]
        for (key, value) in request.content.userInfo {
            if let key = key as? String, let value = value as? String {
                payload[key] = value
            }
        }
        return ShlumNotificationResponse(
            module: payload[ShlumNotificationKeys.module].flatMap(ShlumAppID.init(rawValue:)),
            categoryIdentifier: request.content.categoryIdentifier,
            actionIdentifier: response.actionIdentifier,
            requestIdentifier: request.identifier,
            payload: payload
        )
    }
}
