import Testing
import UserNotifications
@testable import ShlumApp

@MainActor
struct ModuleRegistryTests {
    @Test func tappingANotificationOpensItsTool() async {
        let registry = ModuleRegistry()
        await registry.handle(response(module: .checklist, action: UNNotificationDefaultActionIdentifier))
        #expect(registry.openModule == .checklist)
    }

    @Test func actionButtonsLeaveTheFolderAsItIs() async {
        let registry = ModuleRegistry()
        await registry.handle(response(module: .checklist, action: "checklist.done"))
        #expect(registry.openModule == nil)
    }

    @Test func notificationsWithoutAToolAreIgnored() async {
        let registry = ModuleRegistry()
        await registry.handle(response(module: nil, action: UNNotificationDefaultActionIdentifier))
        #expect(registry.openModule == nil)
    }

    private func response(module: ShlumAppID?, action: String) -> ShlumNotificationResponse {
        ShlumNotificationResponse(
            module: module,
            categoryIdentifier: "\(module?.rawValue ?? "none").reminder",
            actionIdentifier: action,
            requestIdentifier: "test",
            payload: [:]
        )
    }
}
