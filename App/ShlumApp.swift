import SwiftUI
import UIKit

@main
struct ShlumApp: App {
    @UIApplicationDelegateAdaptor(ShlumAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ShellView(registry: appDelegate.registry)
                .preferredColorScheme(.dark)
        }
    }
}

/// Creates the tools at launch and installs the notification delegate early enough to
/// receive the response that launched the app.
@MainActor
final class ShlumAppDelegate: NSObject, UIApplicationDelegate {
    private(set) lazy var registry = ModuleRegistry()
    private var notificationHub: NotificationHub?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let hub = NotificationHub(registry: registry)
        hub.install()
        notificationHub = hub
        return true
    }
}
