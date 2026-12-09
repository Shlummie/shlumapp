import Foundation
import SwiftUI
import UserNotifications

/// The four tools in the shlumapp folder, in folder order.
enum ShlumAppID: String, CaseIterable, Identifiable, Hashable, Sendable {
    case remote
    case checklist
    case math
    case bot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .remote: "Remote"
        case .checklist: "Checklist"
        case .math: "Math"
        case .bot: "Bot"
        }
    }

    /// SF Symbol drawn on the folder icon.
    var symbol: String {
        switch self {
        case .remote: "av.remote.fill"
        case .checklist: "checklist"
        case .math: "multiply"
        case .bot: "chart.line.uptrend.xyaxis"
        }
    }

    var accent: Color { Blend.accent(for: self) }
}

/// One tool in the folder. Each tool has one long-lived instance, created at launch and
/// owned by `ModuleRegistry`, so it can answer notifications while its screen is closed.
///
/// Contract:
/// - `makeRootView()` returns the tool's whole UI. The tool owns its own NavigationStack(s)
///   and puts `ModuleHomeButton()` in the leading slot of its top-level toolbar.
/// - The shell sets `.tint`, `\.moduleAccent` and `\.closeModule` around the root view.
/// - Notifications the tool schedules carry `userInfo[ShlumNotificationKeys.module] = id.rawValue`
///   and use category identifiers prefixed with `"\(id.rawValue)."`.
/// - When `ShlumLaunch.isUITesting` is true the tool uses throwaway storage with synthetic
///   sample data and never asks for permissions.
@MainActor
protocol ShlumModule: AnyObject {
    var id: ShlumAppID { get }
    /// One short line under the folder icon, such as "2 due". nil shows nothing.
    var glance: String? { get }
    func makeRootView() -> AnyView
    func notificationCategories() -> Set<UNNotificationCategory>
    /// Runs for every notification response routed to this tool, before the shell opens it.
    func handle(_ response: ShlumNotificationResponse) async
    /// Runs each time the app becomes active.
    func sceneDidBecomeActive() async
}

extension ShlumModule {
    var glance: String? { nil }
    func notificationCategories() -> Set<UNNotificationCategory> { [] }
    func handle(_ response: ShlumNotificationResponse) async {}
    func sceneDidBecomeActive() async {}
}

enum ShlumNotificationKeys {
    /// `userInfo` key naming the tool that owns a notification (a `ShlumAppID` raw value).
    static let module = "shlum.module"
}

/// A notification response reduced to Sendable values.
struct ShlumNotificationResponse: Sendable, Equatable {
    let module: ShlumAppID?
    let categoryIdentifier: String
    let actionIdentifier: String
    let requestIdentifier: String
    /// The String-valued entries of the notification's userInfo.
    let payload: [String: String]

    /// True when the person tapped the notification itself rather than one of its actions.
    var opensApp: Bool { actionIdentifier == UNNotificationDefaultActionIdentifier }
}

enum ShlumLaunch {
    /// UI tests launch with this argument. Tools then use throwaway storage with synthetic
    /// sample data and never ask for permissions.
    static let uiTestingArgument = "--ui-testing"
    static let isUITesting = ProcessInfo.processInfo.arguments.contains(uiTestingArgument)
}

enum ShlumPaths {
    /// Private storage folder for one tool, created on demand. UI-test launches get a fresh
    /// temporary folder so tests never touch real data.
    static func directory(for id: ShlumAppID) throws -> URL {
        let base: URL
        if ShlumLaunch.isUITesting {
            base = uiTestRoot
        } else {
            base = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("shlumapp", isDirectory: true)
        }
        let folder = base.appendingPathComponent(id.rawValue, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static let uiTestRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("shlumapp-uitest-\(UUID().uuidString)", isDirectory: true)

    /// Keychain service name for one tool.
    static func keychainService(for id: ShlumAppID) -> String {
        "com.example.shlumapp.\(id.rawValue)"
    }
}

/// Owns the four tools and which one is open.
@MainActor
@Observable
final class ModuleRegistry {
    let remote: RemoteModule
    let checklist: ChecklistModule
    let math: MathModule
    let bot: BotModule
    /// The tool shown over the folder, or nil for the folder itself.
    var openModule: ShlumAppID?

    init() {
        remote = RemoteModule()
        checklist = ChecklistModule()
        math = MathModule()
        bot = BotModule()
    }

    func module(for id: ShlumAppID) -> any ShlumModule {
        switch id {
        case .remote: remote
        case .checklist: checklist
        case .math: math
        case .bot: bot
        }
    }

    var allModules: [any ShlumModule] {
        ShlumAppID.allCases.map(module(for:))
    }

    func notificationCategories() -> Set<UNNotificationCategory> {
        allModules.reduce(into: Set<UNNotificationCategory>()) { categories, module in
            categories.formUnion(module.notificationCategories())
        }
    }

    /// Lets the owning tool act on the response, then opens that tool when the person
    /// tapped the notification itself. Action buttons (Done, Snooze) leave the folder as it is.
    func handle(_ response: ShlumNotificationResponse) async {
        guard let id = response.module else { return }
        await module(for: id).handle(response)
        if response.opensApp {
            openModule = id
        }
    }

    func sceneDidBecomeActive() async {
        for module in allModules {
            await module.sceneDidBecomeActive()
        }
    }
}
