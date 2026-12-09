import ChecklistCore
import Foundation
import SwiftUI
import UserNotifications

/// The Checklist tool: tasks with dues, priorities, notes and repeats, reminders with Done and
/// Snooze, and a kept history. It owns the JSON store and keeps the pending notifications in
/// step with every change.
@MainActor
@Observable
final class ChecklistModule: ShlumModule {
    enum Phase: Equatable {
        case idle
        case ready
        /// The saved file could not be read. `canStartFresh` is true when the file is corrupt and
        /// can be moved aside.
        case failed(message: String, canStartFresh: Bool)
    }

    let id = ShlumAppID.checklist

    private(set) var checklist = Checklist()
    private(set) var phase: Phase = .idle
    /// The time the screens group by. Refreshed each minute while open and on every change.
    private(set) var now: Date
    private(set) var permission: ChecklistNotificationPermission = .unknown
    /// A failed save or action, shown as a banner.
    var errorMessage: String?

    let calendar: Calendar
    private let makeStore: () throws -> ChecklistFileStore
    private let notifier: any ChecklistNotifier
    private let clock: @Sendable () -> Date
    private let seedsSampleData: Bool
    @ObservationIgnored private var store: ChecklistFileStore?
    @ObservationIgnored private var syncTask: Task<Void, Never>?

    /// Does no I/O. The store loads on first use.
    convenience init() {
        self.init(
            makeStore: { ChecklistFileStore(directory: try ShlumPaths.directory(for: .checklist)) },
            notifier: ShlumLaunch.isUITesting ? SilentChecklistNotifier() : LiveChecklistNotifier(),
            calendar: .checklistDevice,
            clock: { Date() },
            seedsSampleData: ShlumLaunch.isUITesting
        )
    }

    /// For tests: a store in `directory`, a fake notifier, a fixed calendar and clock.
    convenience init(directory: URL, notifier: any ChecklistNotifier, calendar: Calendar, clock: @escaping @Sendable () -> Date) {
        self.init(
            makeStore: { ChecklistFileStore(directory: directory) },
            notifier: notifier,
            calendar: calendar,
            clock: clock,
            seedsSampleData: false
        )
    }

    private init(
        makeStore: @escaping () throws -> ChecklistFileStore,
        notifier: any ChecklistNotifier,
        calendar: Calendar,
        clock: @escaping @Sendable () -> Date,
        seedsSampleData: Bool
    ) {
        self.makeStore = makeStore
        self.notifier = notifier
        self.calendar = calendar
        self.clock = clock
        self.seedsSampleData = seedsSampleData
        self.now = clock()
    }

    // MARK: ShlumModule

    var glance: String? {
        guard phase == .ready else { return nil }
        return checklist.glance(now: now, calendar: calendar)
    }

    func makeRootView() -> AnyView {
        AnyView(ChecklistRootView(module: self))
    }

    func notificationCategories() -> Set<UNNotificationCategory> {
        let done = UNNotificationAction(
            identifier: ChecklistReminderAction.done.rawValue,
            title: ChecklistReminderAction.done.title,
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")
        )
        let snooze10 = UNNotificationAction(
            identifier: ChecklistReminderAction.snooze10.rawValue,
            title: ChecklistReminderAction.snooze10.title,
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "zzz")
        )
        let snooze60 = UNNotificationAction(
            identifier: ChecklistReminderAction.snooze60.rawValue,
            title: ChecklistReminderAction.snooze60.title,
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "clock")
        )
        let category = UNNotificationCategory(
            identifier: ChecklistReminderIDs.category,
            actions: [done, snooze10, snooze60],
            intentIdentifiers: [],
            options: []
        )
        return [category]
    }

    /// Applies Done or Snooze from a reminder without opening the tool. Repeating tasks roll
    /// forward to today first, so a reminder for an occurrence that was already handled or left
    /// on an earlier day changes nothing.
    func handle(_ response: ShlumNotificationResponse) async {
        guard response.categoryIdentifier == ChecklistReminderIDs.category,
              let action = ChecklistReminderAction(rawValue: response.actionIdentifier),
              let taskID = response.payload[ChecklistReminderIDs.taskKey].flatMap(UUID.init(uuidString:))
        else { return }
        loadIfNeeded()
        let occurrence = response.payload[ChecklistReminderIDs.occurrenceKey]
        perform { list, time in
            try list.apply(action, taskID: taskID, occurrenceKey: occurrence, now: time, calendar: calendar)
        }
        await flushNotifications()
    }

    /// Cheap and idempotent: loads once, then refreshes the clock, starts a new day if one has
    /// begun, rebuilds the reminder plan and rereads the permission.
    func sceneDidBecomeActive() async {
        if phase == .idle {
            loadIfNeeded() // rolls forward and schedules reminders itself
        } else {
            refreshClock()
            rollForward()
        }
        await refreshPermission()
    }

    // MARK: Loading

    func loadIfNeeded() {
        guard phase == .idle else { return }
        do {
            let store = try self.store ?? makeStore()
            self.store = store
            var loaded = try store.load()
            if seedsSampleData, !store.fileExists {
                loaded = ChecklistSampleData.make(now: clock(), calendar: calendar)
                try store.save(loaded)
            }
            checklist = loaded
            now = clock()
            phase = .ready
            rollForward()
        } catch let error as ChecklistStoreError {
            if case .corrupt = error {
                phase = .failed(message: error.localizedDescription, canStartFresh: true)
            } else {
                phase = .failed(message: error.localizedDescription, canStartFresh: false)
            }
        } catch {
            phase = .failed(message: error.localizedDescription, canStartFresh: false)
        }
    }

    func retryLoad() {
        phase = .idle
        loadIfNeeded()
    }

    /// Moves an unreadable file aside (it is kept next to the new one) and starts empty.
    func startFresh() {
        guard case .failed(message: _, canStartFresh: true) = phase, let store else { return }
        do {
            try store.moveAside(now: clock())
            retryLoad()
        } catch {
            phase = .failed(message: error.localizedDescription, canStartFresh: true)
        }
    }

    // MARK: Editing

    /// Saves the editor's draft as a new task (`id == nil`) or over an existing one.
    func save(_ draft: ChecklistDraft, for id: UUID?) throws {
        try change { list, time in
            if let id {
                try list.update(id, with: draft, now: time)
            } else {
                try list.add(draft, now: time)
            }
        }
    }

    /// Adds a task due today, without a time, from the quick-add field.
    @discardableResult
    func quickAdd(_ title: String) -> Bool {
        perform { list, time in
            try list.add(ChecklistDraft(title: title, due: ChecklistDue(day: ChecklistDay(time, calendar: calendar))), now: time)
        } != nil
    }

    func complete(_ id: UUID) {
        perform { list, time in try list.complete(id, now: time, calendar: calendar) }
    }

    func uncomplete(_ completionID: UUID) {
        perform { list, time in try list.uncomplete(completionID, now: time) }
    }

    func skip(_ id: UUID) {
        perform { list, time in try list.skip(id, now: time, calendar: calendar) }
    }

    func snooze(_ id: UUID, _ option: ChecklistSnooze) {
        perform { list, time in try list.snooze(id, for: option, now: time, calendar: calendar) }
    }

    func clearSnooze(_ id: UUID) {
        perform { list, time in try list.clearSnooze(id, now: time) }
    }

    func delete(_ id: UUID) {
        perform { list, _ in try list.delete(id) }
    }

    func setReminderTime(_ time: ChecklistTime) {
        perform { list, _ in list.settings.reminderTime = time }
    }

    /// Master switch for Checklist notifications. Off clears every pending reminder.
    func setRemindersEnabled(_ enabled: Bool) {
        perform { list, _ in list.settings.remindersEnabled = enabled }
    }

    func setShowCompleted(_ show: Bool) {
        perform { list, _ in list.settings.showCompleted = show }
    }

    func dismissError() {
        errorMessage = nil
    }

    /// Advances the grouping clock when the minute changes, and starts the new day when the
    /// day changes.
    func refreshClock() {
        let current = clock()
        guard Int(current.timeIntervalSinceReferenceDate / 60) != Int(now.timeIntervalSinceReferenceDate / 60) else { return }
        let newDay = ChecklistDay(current, calendar: calendar) != ChecklistDay(now, calendar: calendar)
        now = current
        if newDay {
            rollForward()
        }
    }

    /// Moves repeating tasks left on an earlier day to today's occurrence (saving when anything
    /// moved) and rebuilds the reminder plan. Every change also rolls forward first.
    func rollForward() {
        guard phase == .ready else { return }
        do {
            try change { list, time in list.rollForward(now: time, calendar: calendar) }
        } catch {
            errorMessage = error.localizedDescription
            syncNotifications()
        }
    }

    // MARK: Notifications

    func refreshPermission() async {
        permission = await notifier.permission()
    }

    /// Asks for notification permission. Called only from the Settings button.
    func requestNotificationPermission() async {
        do {
            _ = try await notifier.requestPermission()
        } catch {
            errorMessage = error.localizedDescription
        }
        await refreshPermission()
        syncNotifications()
    }

    /// Waits until the latest notification update has been applied.
    func flushNotifications() async {
        await syncTask?.value
    }

    /// Rebuilds the pending reminders from the current checklist. Updates run one after
    /// another, so a newer plan never interleaves with an older one.
    private func syncNotifications() {
        guard phase == .ready else { return }
        let time = clock()
        let update = ChecklistNotificationUpdate(
            reminders: checklist.reminderPlan(now: time, calendar: calendar),
            currentOccurrences: Set(checklist.tasks.map {
                ChecklistNotificationUpdate.token(taskID: $0.id.uuidString, occurrenceKey: $0.occurrenceKey)
            })
        )
        let previous = syncTask
        let notifier = notifier
        syncTask = Task {
            await previous?.value
            await notifier.apply(update)
        }
    }

    // MARK: Changes

    /// Rolls repeating tasks forward to today, runs `body` on a copy, saves it, then publishes it
    /// and reschedules reminders. Nothing changes in memory unless the save succeeded.
    @discardableResult
    private func change<Result>(_ body: (inout Checklist, Date) throws -> Result) throws -> Result {
        loadIfNeeded()
        guard phase == .ready, let store else {
            throw ChecklistStoreError.readFailed(file: ChecklistFileStore.fileName, reason: "The checklist isn't loaded.")
        }
        let time = clock()
        var updated = checklist
        updated.rollForward(now: time, calendar: calendar)
        let result = try body(&updated, time)
        if updated != checklist {
            try store.save(updated)
            checklist = updated
        }
        now = time
        syncNotifications()
        return result
    }

    /// `change`, reporting any error as a banner.
    @discardableResult
    private func perform<Result>(_ body: (inout Checklist, Date) throws -> Result) -> Result? {
        do {
            let result = try change(body)
            errorMessage = nil
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

extension Calendar {
    /// Gregorian (ChecklistCore's day math is Gregorian), following the device's time zone,
    /// locale and first weekday as they change.
    static var checklistDevice: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.locale = .autoupdatingCurrent
        calendar.firstWeekday = Calendar.autoupdatingCurrent.firstWeekday
        return calendar
    }
}
