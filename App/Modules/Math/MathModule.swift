import MathCore
import SwiftUI
import UserNotifications

/// Math: the phone port of Mentalmather, a desktop mental-multiplication trainer.
/// `init()` does no I/O; the database opens on the first `makeRootView()` or `sceneDidBecomeActive()`.
@MainActor
@Observable
final class MathModule: ShlumModule {
    let id = ShlumAppID.math

    enum LoadState {
        case idle
        case ready(MathModel)
        case failed(String)
    }

    private(set) var state: LoadState = .idle

    init() {}

    var model: MathModel? {
        if case .ready(let model) = state { return model }
        return nil
    }

    var glance: String? {
        guard let home = model?.home else { return nil }
        switch home.daily.state {
        case .notStarted:
            return "Daily set ready"
        case .inProgress:
            return "Daily set \(home.daily.answered) of \(home.daily.total)"
        case .completed:
            return home.currentStreak > 0
                ? "Streak \(home.currentStreak) · Level \(home.progressionLevel)"
                : "Level \(home.progressionLevel)"
        }
    }

    /// Opens the database and loads the home snapshot once. Safe to call repeatedly.
    @discardableResult
    func loadIfNeeded() -> MathModel? {
        if case .idle = state {
            do {
                let model = try ShlumLaunch.isUITesting ? MathModel.uiTesting() : MathModel.live()
                model.refresh()
                state = .ready(model)
            } catch {
                state = .failed("Math could not open its data: \(error.localizedDescription)")
            }
        }
        return model
    }

    /// The database opens when this view appears (or earlier, in `sceneDidBecomeActive()`), never while
    /// SwiftUI is building the view.
    func makeRootView() -> AnyView {
        AnyView(MathRootView(module: self))
    }

    func notificationCategories() -> Set<UNNotificationCategory> {
        [MathReminder.notificationCategory()]
    }

    func handle(_ response: ShlumNotificationResponse) async {
        guard response.categoryIdentifier == MathReminder.category, let model = loadIfNeeded() else { return }
        // Tapping the reminder opens the tool on Home, where today's set is one tap away.
        if response.opensApp, model.launch == nil {
            model.tab = .home
        }
        await model.rescheduleReminder()
    }

    func sceneDidBecomeActive() async {
        guard let model = loadIfNeeded() else { return }
        // A session on screen keeps its own state; everything else picks up a new day.
        if model.launch == nil {
            model.refresh()
        }
        await model.rescheduleReminderIfStale()
    }
}

/// The tool's root: tabs for Home, Practice, Progress, Techniques, and Settings, with focus mode over them.
private struct MathRootView: View {
    let module: MathModule

    var body: some View {
        Group {
            switch module.state {
            case .idle:
                BlendLoadingView()
                    .blendScreen()
            case .ready(let model):
                MathTabsView(model: model)
            case .failed(let message):
                NavigationStack {
                    BlendEmptyState(symbol: "exclamationmark.triangle", title: "Math is unavailable", message: message)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .blendScreen()
                        .navigationTitle("Math")
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) { ModuleHomeButton() }
                        }
                }
            }
        }
        .onAppear { module.loadIfNeeded() }
    }
}
