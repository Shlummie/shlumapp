import Foundation
import MathCore
import Observation

/// What the session cover shows.
enum MathLaunchKind: Hashable {
    case daily
    case endless(EndlessConfig)
    case results(UUID)
}

/// One trip into focus mode. A new id per launch, so starting again always presents fresh state.
struct MathLaunch: Identifiable, Hashable {
    let id = UUID()
    let kind: MathLaunchKind
}

/// Shared state of the Math tool: the training service, its stores, settings, and the home snapshot.
/// Lives on the main actor; MathCore's service and stores are main-actor-confined, non-Sendable classes.
@MainActor
@Observable
final class MathModel {
    enum Tab: Hashable {
        case home
        case practice
        case progress
        case techniques
        case settings
    }

    var tab: Tab = .home
    private(set) var settings: AppSettings
    private(set) var home: HomeSnapshot?
    /// The open focus-mode flow (session, then results), or nil.
    var launch: MathLaunch?
    var errorMessage: String?
    var noticeMessage: String?
    private(set) var reminderStatus = MathReminder.offMessage
    /// Bumped after anything changes stored progress, so screens that cache data reload.
    private(set) var revision = 0

    @ObservationIgnored let training: TrainingService
    @ObservationIgnored let store: any ProgressStore
    @ObservationIgnored let settingsStore: any SettingsStore
    @ObservationIgnored let clock: any MathCore.Clock
    @ObservationIgnored private let backup: (() throws -> Void)?
    @ObservationIgnored let culture = NumberCulture.current
    @ObservationIgnored private var lastReminderDay: DateOnly?

    init(
        training: TrainingService,
        store: any ProgressStore,
        settingsStore: any SettingsStore,
        clock: any MathCore.Clock,
        backup: (() throws -> Void)?
    ) throws {
        self.training = training
        self.store = store
        self.settingsStore = settingsStore
        self.clock = clock
        self.backup = backup
        settings = try settingsStore.load()
    }

    /// The real tool: `mentalmather.db` in the Math storage folder.
    static func live() throws -> MathModel {
        let store = try MathSQLiteStore.openDefault()
        let clock = SystemClock()
        let training = try TrainingService(store: store, settings: store, clock: clock, rng: SystemRandomSource())
        // At startup, as on the PC: active endless sessions end and unfinished past daily sets expire.
        try training.closeOrphanedSessions()
        return try MathModel(
            training: training,
            store: store,
            settingsStore: store,
            clock: clock,
            backup: { try store.createBackup() }
        )
    }

    /// UI tests: in-memory stores seeded with a week of synthetic practice. Nothing touches disk or permissions.
    static func uiTesting() throws -> MathModel {
        let clock = MathSampleClock()
        let store = InMemoryTrainingStore(seededAt: Date().addingTimeInterval(-30 * 86_400))
        let settingsStore = InMemorySettingsStore(AppSettings())
        let training = try TrainingService(store: store, settings: settingsStore, clock: clock, rng: SeededRandomSource(seed: 42))
        try MathSampleData.seed(training: training, clock: clock)
        return try MathModel(training: training, store: store, settingsStore: settingsStore, clock: clock, backup: nil)
    }

    // MARK: Refresh

    func refresh() {
        do {
            home = try training.getHomeSnapshot()
        } catch {
            report(error)
        }
    }

    /// Called whenever stored progress changed: reloads the home snapshot and lets cached screens reload.
    func progressChanged() {
        revision += 1
        refresh()
    }

    func report(_ error: Error) {
        errorMessage = "Something went wrong: \(error.localizedDescription)"
    }

    // MARK: Launching

    func startDaily() {
        // Reads the status again, so a screen left open over midnight never opens yesterday's results.
        do {
            let status = try training.getDailyStatus()
            if status.state == .completed, let id = status.sessionId {
                launch = MathLaunch(kind: .results(id))
                return
            }
        } catch {
            report(error)
            return
        }
        launch = MathLaunch(kind: .daily)
    }

    func startEndless(_ config: EndlessConfig) {
        launch = MathLaunch(kind: .endless(config))
    }

    func startAdaptive() {
        startEndless(.adaptiveAt(training.progressionLevel))
    }

    func closeLaunch() {
        launch = nil
        progressChanged()
    }

    // MARK: Settings

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        do {
            try settingsStore.save(next)
            settings = next
        } catch {
            report(error)
        }
    }

    // MARK: Reminder

    /// Turns the daily reminder on or off. Turning it on is the only place that asks for permission.
    func setReminderEnabled(_ enabled: Bool) async {
        updateSettings { $0.reminderEnabled = enabled }
        if enabled {
            if !ShlumLaunch.isUITesting {
                _ = await MathReminder.requestAuthorization()
            }
            await rescheduleReminder()
        } else {
            MathReminder.removeAll()
            reminderStatus = MathReminder.offMessage
        }
    }

    func setReminderTime(_ time: TimeOnly) async {
        updateSettings { $0.reminderTime = time }
        await rescheduleReminder()
    }

    /// Schedules the next three reminders, skipping today when its set is done or the time has passed.
    func rescheduleReminder() async {
        lastReminderDay = clock.today
        guard settings.reminderEnabled, !ShlumLaunch.isUITesting else {
            reminderStatus = MathReminder.offMessage
            return
        }
        let completed = (try? training.getDailyStatus().state) == .completed
        reminderStatus = await MathReminder.reschedule(
            time: settings.reminderTime,
            questionCount: settings.dailyQuestionCount,
            todayCompleted: completed,
            now: Date()
        )
    }

    /// Keeps the three-day window filled; at most once per day unless something changed.
    func rescheduleReminderIfStale() async {
        if lastReminderDay != clock.today {
            await rescheduleReminder()
        }
    }

    // MARK: Data

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    /// Writes an export to a temporary file named like the PC's exports and returns its URL.
    func exportFile() throws -> URL {
        let data = try ProgressPorter.export(store: store, settings: settingsStore, now: Date(), appVersion: Self.appVersion)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("math-export", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("mentalmather-progress-\(formatter.string(from: Date())).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Replaces all progress with an export file. A backup of the database is saved first.
    func importProgress(_ data: Data) async {
        do {
            try backup?()
            let result = try ProgressPorter.import(data, store: store, settings: settingsStore, now: Date())
            guard result.isValid else {
                errorMessage = result.error ?? ImportResult.invalidMessage
                return
            }
            try training.reloadFromStore()
            settings = try settingsStore.load()
            progressChanged()
            await rescheduleReminder()
            noticeMessage = "Progress imported."
        } catch {
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    /// Deletes all sessions, answers, and level progress after a backup. Settings stay.
    func resetProgress() async {
        do {
            try backup?()
            try ProgressPorter.resetProgress(store: store, now: Date())
            try training.reloadFromStore()
            progressChanged()
            await rescheduleReminder()
            noticeMessage = backup == nil ? "Progress reset." : "Progress reset. A backup was saved."
        } catch {
            errorMessage = "Reset failed: \(error.localizedDescription)"
        }
    }
}

/// A clock the UI-test seeding can move back in time. Without an override it is the system time.
final class MathSampleClock: MathCore.Clock {
    var override: Date?

    var utcNow: Date { override ?? Date() }

    var today: DateOnly { DateOnly.local(utcNow) }
}
