import ChecklistCore
import Foundation
import Testing
import UserNotifications
@testable import ShlumApp

/// Records what the module asks the notification center to do.
private actor RecordingChecklistNotifier: ChecklistNotifier {
    private(set) var updates: [ChecklistNotificationUpdate] = []
    private(set) var permissionRequests = 0

    func permission() async -> ChecklistNotificationPermission { .allowed }

    func requestPermission() async throws -> Bool {
        permissionRequests += 1
        return true
    }

    func apply(_ update: ChecklistNotificationUpdate) async {
        updates.append(update)
    }
}

/// A clock the test can move forward.
private final class ChecklistTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    var now: Date {
        lock.withLock { current }
    }

    func set(_ date: Date) {
        lock.withLock { current = date }
    }
}

@MainActor
struct ChecklistModuleTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Honolulu")!
        return calendar
    }()

    /// Wednesday 2026-10-28, 10:00 in Honolulu.
    private var now: Date {
        date(28, 10)
    }

    /// An instant in October 2026, Honolulu time.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    private func due(_ day: Int, _ hour: Int, _ minute: Int = 0) -> ChecklistDue {
        ChecklistDue(day: ChecklistDay(year: 2026, month: 10, day: day), time: ChecklistTime(hour: hour, minute: minute))
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checklist-module-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func makeModule(
        in folder: URL,
        notifier: RecordingChecklistNotifier = RecordingChecklistNotifier(),
        clock: ChecklistTestClock? = nil
    ) -> ChecklistModule {
        let clock = clock ?? ChecklistTestClock(now)
        let module = ChecklistModule(directory: folder, notifier: notifier, calendar: calendar, clock: { clock.now })
        module.loadIfNeeded()
        return module
    }

    private func reminderResponse(_ action: String, task: ChecklistTask, occurrence: String? = nil) -> ShlumNotificationResponse {
        ShlumNotificationResponse(
            module: .checklist,
            categoryIdentifier: ChecklistReminderIDs.category,
            actionIdentifier: action,
            requestIdentifier: "checklist.\(task.id.uuidString).due.0",
            payload: [
                ShlumNotificationKeys.module: ShlumAppID.checklist.rawValue,
                ChecklistReminderIDs.taskKey: task.id.uuidString,
                ChecklistReminderIDs.occurrenceKey: occurrence ?? task.occurrenceKey,
            ]
        )
    }

    private func addVitamins(to module: ChecklistModule) throws -> ChecklistTask {
        try module.save(ChecklistDraft(title: "Take vitamins", due: due(28, 8), repeatRule: .daily), for: nil)
        return try #require(module.checklist.tasks.first)
    }

    private func addNightTask(to module: ChecklistModule) throws -> ChecklistTask {
        try module.save(ChecklistDraft(title: "Brush teeth", due: due(28, 23), repeatRule: .daily), for: nil)
        return try #require(module.checklist.tasks.first)
    }

    @Test func doneFromAReminderCompletesAndSavesWithoutOpeningTheTool() async throws {
        let folder = try makeFolder()
        let module = makeModule(in: folder)
        let task = try addVitamins(to: module)

        await module.handle(reminderResponse(ChecklistReminderAction.done.rawValue, task: task))

        #expect(module.checklist.history.count == 1)
        #expect(module.checklist.task(task.id)?.due?.day == ChecklistDay(year: 2026, month: 10, day: 29))
        // Written to disk: a fresh module sees the same state.
        #expect(makeModule(in: folder).checklist == module.checklist)
    }

    @Test func snoozeButtonsSnoozeFromNow() async throws {
        let module = makeModule(in: try makeFolder())
        let task = try addVitamins(to: module)

        await module.handle(reminderResponse(ChecklistReminderAction.snooze10.rawValue, task: task))
        #expect(module.checklist.task(task.id)?.snoozedUntil == now.addingTimeInterval(600))

        await module.handle(reminderResponse(ChecklistReminderAction.snooze60.rawValue, task: task))
        #expect(module.checklist.task(task.id)?.snoozedUntil == now.addingTimeInterval(3600))
        #expect(module.checklist.history.isEmpty)
    }

    @Test func staleOrForeignResponsesChangeNothing() async throws {
        let module = makeModule(in: try makeFolder())
        let task = try addVitamins(to: module)
        let before = module.checklist

        await module.handle(reminderResponse(ChecklistReminderAction.done.rawValue, task: task, occurrence: "2026-10-27T08:00"))
        await module.handle(reminderResponse(UNNotificationDefaultActionIdentifier, task: task))
        await module.handle(reminderResponse(UNNotificationDismissActionIdentifier, task: task))
        var foreign = reminderResponse(ChecklistReminderAction.done.rawValue, task: task)
        foreign = ShlumNotificationResponse(
            module: .checklist,
            categoryIdentifier: "math.practice",
            actionIdentifier: foreign.actionIdentifier,
            requestIdentifier: foreign.requestIdentifier,
            payload: foreign.payload
        )
        await module.handle(foreign)

        #expect(module.checklist == before)
    }

    @Test func aReminderTappedTheNextDayActsOnTodaysOccurrence() async throws {
        let clock = ChecklistTestClock(now)
        let module = makeModule(in: try makeFolder(), clock: clock)
        let task = try addNightTask(to: module)

        // Left unticked on the 28th; the app wakes on the 29th for a notification button.
        clock.set(date(29, 23, 5))
        await module.handle(reminderResponse(ChecklistReminderAction.done.rawValue, task: task, occurrence: "2026-10-28T23:00"))
        #expect(module.checklist.history.isEmpty)
        #expect(module.checklist.task(task.id)?.due == due(29, 23))

        await module.handle(reminderResponse(ChecklistReminderAction.done.rawValue, task: task, occurrence: "2026-10-29T23:00"))
        #expect(module.checklist.history.first?.scheduledDue == due(29, 23))
        #expect(module.checklist.task(task.id)?.due == due(30, 23))
        #expect(module.glance == "All done today")
    }

    @Test func aNewDayStartsFreshOnActivationClockRefreshAndLoad() async throws {
        let folder = try makeFolder()
        let notifier = RecordingChecklistNotifier()
        let clock = ChecklistTestClock(now)
        let module = makeModule(in: folder, notifier: notifier, clock: clock)
        let task = try addNightTask(to: module)

        clock.set(date(29, 9))
        await module.sceneDidBecomeActive()
        await module.flushNotifications()
        #expect(module.checklist.task(task.id)?.due == due(29, 23))
        #expect(module.checklist.history.isEmpty)
        #expect(module.glance == "1 left today")
        let latest = try #require(await notifier.updates.last)
        #expect(latest.currentOccurrences == ["\(task.id.uuidString)|2026-10-29T23:00"])
        #expect(latest.reminders.first?.occurrenceKey == "2026-10-29T23:00")

        clock.set(date(30, 9))
        module.refreshClock()
        #expect(module.checklist.task(task.id)?.due == due(30, 23))

        clock.set(date(31, 9))
        let reopened = makeModule(in: folder, clock: clock)
        #expect(reopened.checklist.task(task.id)?.due == due(31, 23))
        // Saved, not just rolled in memory.
        #expect(makeModule(in: folder, clock: clock).checklist == reopened.checklist)
    }

    @Test func everyChangeReschedulesReminders() async throws {
        let notifier = RecordingChecklistNotifier()
        let module = makeModule(in: try makeFolder(), notifier: notifier)
        let task = try addVitamins(to: module)
        await module.flushNotifications()

        // 08:00 has passed at 10:00: still in Today, reminding on the coming days.
        var latest = try #require(await notifier.updates.last)
        #expect(latest.reminders.map(\.occurrenceKey) == ["2026-10-29T08:00", "2026-10-30T08:00"])
        #expect(latest.currentOccurrences == ["\(task.id.uuidString)|2026-10-28T08:00"])
        #expect(module.glance == "1 left today")

        module.complete(task.id)
        await module.flushNotifications()
        latest = try #require(await notifier.updates.last)
        #expect(latest.reminders.first?.kind == .due)
        #expect(latest.currentOccurrences == ["\(task.id.uuidString)|2026-10-29T08:00"])
        #expect(module.glance == "All done today")
        #expect(await notifier.permissionRequests == 0)
    }

    @Test func theRemindersSwitchReplans() async throws {
        let folder = try makeFolder()
        let notifier = RecordingChecklistNotifier()
        let module = makeModule(in: folder, notifier: notifier)
        try module.save(ChecklistDraft(title: "Call pharmacy", due: due(28, 15)), for: nil)

        module.setRemindersEnabled(false)
        await module.flushNotifications()
        let off = try #require(await notifier.updates.last)
        #expect(off.reminders.isEmpty)
        #expect(makeModule(in: folder).checklist.settings.remindersEnabled == false)

        module.setRemindersEnabled(true)
        await module.flushNotifications()
        let on = try #require(await notifier.updates.last)
        #expect(on.reminders.map(\.title) == ["Call pharmacy"])
    }

    @Test func completedTasksAreHiddenUntilTurnedOn() throws {
        let folder = try makeFolder()
        let module = makeModule(in: folder)
        let task = try addVitamins(to: module)
        module.complete(task.id)

        #expect(module.checklist.todaySections(now: now, calendar: calendar).done.isEmpty)
        #expect(module.checklist.sections(now: now, calendar: calendar).done.isEmpty)

        module.setShowCompleted(true)
        #expect(module.checklist.todaySections(now: now, calendar: calendar).done.map(\.taskID) == [task.id])
        #expect(module.checklist.sections(now: now, calendar: calendar).done.map(\.taskID) == [task.id])
        #expect(makeModule(in: folder).checklist.settings.showCompleted)
    }

    @Test func reminderCategoryOffersDoneAndBothSnoozes() {
        let module = ChecklistModule(directory: FileManager.default.temporaryDirectory, notifier: RecordingChecklistNotifier(), calendar: calendar, clock: { Date() })
        let categories = module.notificationCategories()
        #expect(categories.map(\.identifier) == ["checklist.reminder"])
        #expect(categories.first?.actions.map(\.identifier) == ["checklist.done", "checklist.snooze10", "checklist.snooze60"])
        // init does no I/O: nothing is loaded until first use.
        #expect(module.phase == .idle)
        #expect(module.glance == nil)
    }

    @Test func aCorruptFileIsReportedAndKeptAside() throws {
        let folder = try makeFolder()
        let file = folder.appendingPathComponent(ChecklistFileStore.fileName)
        try Data("{ broken".utf8).write(to: file)

        let module = makeModule(in: folder)
        guard case .failed(message: _, canStartFresh: let canStartFresh) = module.phase else {
            Issue.record("Expected the load to fail")
            return
        }
        #expect(canStartFresh)
        #expect(try Data(contentsOf: file) == Data("{ broken".utf8))

        module.startFresh()
        #expect(module.phase == .ready)
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("checklist.unreadable-") }
        #expect(kept.count == 1)
    }

    @Test func quickAddPutsATaskUnderToday() throws {
        let module = makeModule(in: try makeFolder())
        #expect(module.quickAdd("  Buy stamps "))
        #expect(!module.quickAdd("   "))
        let sections = module.checklist.sections(now: now, calendar: calendar)
        #expect(sections.today.map(\.title) == ["Buy stamps"])
        #expect(module.errorMessage == ChecklistError.emptyTitle.errorDescription)
    }

    @Test func quickAddIsWheneverAndRowsLabelTheirFrame() throws {
        let module = makeModule(in: try makeFolder())
        #expect(module.quickAdd("Buy stamps"))
        let stamps = try #require(module.checklist.tasks.first)
        #expect(stamps.timeFrame == .whenever)
        #expect(ChecklistFormat.detailText(for: stamps, now: now, calendar: calendar) == "Today")

        try module.save(ChecklistDraft(title: "Vitamins", due: due(28, 8), timeFrame: .morning, repeatRule: .daily), for: nil)
        let vitamins = try #require(module.checklist.tasks.first(where: { $0.title == "Vitamins" }))
        let detail = try #require(ChecklistFormat.detailText(for: vitamins, now: now, calendar: calendar))
        #expect(detail.hasPrefix("Morning · Today, "))
        #expect(detail.hasSuffix(" · Daily"))
    }

    @Test func sampleDataFillsEveryGroup() {
        var sample = ChecklistSampleData.make(now: now, calendar: calendar)
        let rolled = sample.rollForward(now: now, calendar: calendar)
        #expect(!rolled)
        let sections = sample.sections(now: now, calendar: calendar)
        let todayTitles = sections.today.map(\.title)
        #expect(todayTitles.contains("Take vitamins")) // timed, its time has passed
        #expect(todayTitles.contains("Return library books")) // carried over from yesterday
        #expect(sections.today.count >= 4)
        // Today shows every frame, in Morning, Midday, Whenever, Night order.
        let frames = sections.today.map(\.timeFrame)
        #expect(frames == frames.sorted())
        #expect(Set(frames) == Set(ChecklistTimeFrame.allCases))
        #expect(!sections.upcoming.isEmpty)
        #expect(!sections.noDate.isEmpty)
        #expect(sections.done.isEmpty)
        #expect(sample.tasks.contains { $0.repeatRule == .weekly([.monday, .wednesday, .friday]) })

        sample.settings.showCompleted = true
        #expect(sample.sections(now: now, calendar: calendar).done.count == 3)
        #expect(sample.todaySections(now: now, calendar: calendar).done.map(\.title) == ["Stretch for 10 minutes", "Reply to Sam about Saturday"])
    }

    @Test func sampleDataHasACompletionTodayJustAfterMidnight() {
        let justAfterMidnight = date(28, 0, 20)
        var sample = ChecklistSampleData.make(now: justAfterMidnight, calendar: calendar)
        sample.settings.showCompleted = true
        let today = sample.todaySections(now: justAfterMidnight, calendar: calendar)
        #expect(today.done.map(\.title) == ["Stretch for 10 minutes"])
        #expect(today.today.map(\.title).contains("Take vitamins"))
        #expect(sample.glance(now: justAfterMidnight, calendar: calendar).hasSuffix("left today"))
    }
}
