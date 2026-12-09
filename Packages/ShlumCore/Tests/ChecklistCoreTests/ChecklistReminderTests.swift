import Foundation
import Testing
@testable import ChecklistCore

struct ChecklistReminderPlanTests {
    private let calendar = Zones.honolulu

    private func plan(_ list: Checklist, at now: Date, limit: Int = Checklist.reminderLimit) -> [ChecklistReminder] {
        list.reminderPlan(now: now, calendar: calendar, locale: enUS, limit: limit)
    }

    @Test func aTimedOneOffRemindsOnceAtItsTime() throws {
        let (list, id) = try checklist(with: ChecklistDraft(title: "Call pharmacy", notes: "Refill inhaler\nAsk about generic", due: due(2026, 10, 28, 15)))
        let reminders = plan(list, at: at(2026, 10, 28, 12))
        #expect(reminders.map(\.kind) == [.due])
        #expect(reminders.map(\.fireDate) == [at(2026, 10, 28, 15)])
        #expect(reminders.allSatisfy { $0.taskID == id && $0.title == "Call pharmacy" && $0.occurrenceKey == "2026-10-28T15:00" })
        #expect(reminders.allSatisfy { $0.id.hasPrefix(ChecklistReminderIDs.requestPrefix) })
        #expect(plain(reminders[0].body) == "Due at 3:00 PM\nRefill inhaler")
    }

    @Test func dateOnlyTasksUseTheDefaultReminderTime() throws {
        var (list, _) = try checklist(with: ChecklistDraft(title: "Plants", due: due(2026, 10, 29)))
        list.settings.reminderTime = ChecklistTime(hour: 7, minute: 45)
        let reminders = plan(list, at: at(2026, 10, 28, 12))
        #expect(reminders.map(\.fireDate) == [at(2026, 10, 29, 7, 45)])
        #expect(reminders.first?.body == "Due today")
        #expect(reminders.first?.occurrenceKey == "2026-10-29")
    }

    @Test func aRepeatingTaskRemindsForTodayAndTheNextTwoDays() throws {
        let (list, _) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), repeatRule: .daily))
        let early = plan(list, at: at(2026, 10, 28, 7))
        #expect(Checklist.reminderDays == 3)
        #expect(early.map(\.kind) == [.due, .due, .due])
        #expect(early.map(\.fireDate) == [at(2026, 10, 28, 8), at(2026, 10, 29, 8), at(2026, 10, 30, 8)])
        #expect(early.map(\.occurrenceKey) == ["2026-10-28T08:00", "2026-10-29T08:00", "2026-10-30T08:00"])
        #expect(Set(early.map(\.id)).count == 3)
        // After today's time only the coming days are left; the window does not grow.
        let late = plan(list, at: at(2026, 10, 28, 9))
        #expect(late.map(\.fireDate) == [at(2026, 10, 29, 8), at(2026, 10, 30, 8)])
    }

    @Test func aWeeklyTaskRemindsOnlyOnItsDaysInTheWindow() throws {
        // Wednesday 2026-10-28; Mon/Wed/Fri gives today and Friday, Monday is outside the window.
        let (list, _) = try checklist(with: ChecklistDraft(title: "Gym", due: due(2026, 10, 28, 18, 30), repeatRule: .weekly([.monday, .wednesday, .friday])))
        let reminders = plan(list, at: at(2026, 10, 28, 10))
        #expect(reminders.map(\.fireDate) == [at(2026, 10, 28, 18, 30), at(2026, 10, 30, 18, 30)])
    }

    @Test func aRepeatingTaskLeftOnAnEarlierDayRemindsForTheOccurrencesItRollsTo() throws {
        let (list, _) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 23, 8), repeatRule: .daily))
        let reminders = plan(list, at: at(2026, 10, 28, 7))
        #expect(reminders.map(\.occurrenceKey) == ["2026-10-28T08:00", "2026-10-29T08:00", "2026-10-30T08:00"])
    }

    @Test func pastTimesAreNeverPlanned() throws {
        var list = Checklist()
        let now = at(2026, 10, 28, 10)
        try list.add(ChecklistDraft(title: "This morning", due: due(2026, 10, 28, 9)), now: now)
        try list.add(ChecklistDraft(title: "Carried over", due: due(2026, 10, 25)), now: now)
        #expect(plan(list, at: now).isEmpty)
    }

    @Test func aPendingSnoozeRemindsAtTheSnooze() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Stretch", due: due(2026, 10, 28, 9)))
        let now = at(2026, 10, 28, 9, 30)
        try list.snooze(id, for: .tenMinutes, now: now, calendar: calendar)
        let reminders = plan(list, at: now)
        #expect(reminders.map(\.kind) == [.snoozed])
        #expect(reminders[0].fireDate == at(2026, 10, 28, 9, 40))
        #expect(reminders[0].occurrenceKey == "2026-10-28T09:00")
        #expect(plain(reminders[0].body) == "Snoozed reminder, due today at 9:00 AM")
    }

    @Test func snoozingBeforeAFutureDueKeepsTheDueReminder() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Pay rent", due: due(2026, 11, 1, 18)))
        let now = at(2026, 10, 28, 9)
        try list.snooze(id, for: .oneHour, now: now, calendar: calendar)
        #expect(plan(list, at: now).map(\.kind) == [.snoozed, .due])
    }

    @Test func undatedTasksOnlyRemindWhenSnoozed() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Renew passport"))
        let now = at(2026, 10, 28, 9)
        #expect(plan(list, at: now).isEmpty)
        try list.snooze(id, for: .oneHour, now: now, calendar: calendar)
        let reminders = plan(list, at: now)
        #expect(reminders.map(\.kind) == [.snoozed])
        #expect(reminders[0].body == "Snoozed reminder")
        #expect(plan(list, at: at(2026, 10, 28, 11)).isEmpty)
    }

    @Test func planIsSoonestFirstAndCapped() throws {
        var list = Checklist()
        let now = at(2026, 10, 28, 0, 1)
        for index in 0..<100 {
            let fire = now.addingTimeInterval(TimeInterval((100 - index) * 600))
            let time = ChecklistTime(fire, calendar: calendar)
            try list.add(ChecklistDraft(title: "Task \(index)", due: ChecklistDue(day: ChecklistDay(fire, calendar: calendar), time: time)), now: now)
        }
        let reminders = plan(list, at: now)
        #expect(reminders.count == 60)
        #expect(zip(reminders, reminders.dropFirst()).allSatisfy { $0.fireDate <= $1.fireDate })
        #expect(reminders.allSatisfy { $0.fireDate > now })
        #expect(reminders.first?.title == "Task 99")
        #expect(plan(list, at: now, limit: 5).map(\.id) == Array(reminders.prefix(5)).map(\.id))
        // Deterministic.
        #expect(plan(list, at: now) == reminders)
    }

    @Test func remindersFollowTheWallClockAcrossDaylightSaving() throws {
        let (list, _) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 3, 8, 8), repeatRule: .daily))
        let ny = list.reminderPlan(now: at(2026, 3, 7, 20, in: Zones.newYork), calendar: Zones.newYork, locale: enUS)
        #expect(ny.map(\.fireDate) == [at(2026, 3, 8, 12, in: Zones.utc), at(2026, 3, 9, 12, in: Zones.utc)]) // 08:00 EDT both days
        let hawaii = list.reminderPlan(now: at(2026, 3, 7, 20, in: Zones.honolulu), calendar: Zones.honolulu, locale: enUS)
        #expect(hawaii.first?.fireDate == at(2026, 3, 8, 18, in: Zones.utc))
    }

    @Test func theMasterSwitchOffPlansNothing() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Call pharmacy", due: due(2026, 10, 28, 15), repeatRule: .daily))
        let now = at(2026, 10, 28, 12)
        try list.snooze(id, for: .tenMinutes, now: now, calendar: calendar)
        #expect(!plan(list, at: now).isEmpty)
        list.settings.remindersEnabled = false
        #expect(plan(list, at: now).isEmpty)
    }

    @Test func aTaskWithRemindersOffIsLeftOut() throws {
        var list = Checklist()
        let now = at(2026, 10, 28, 9, 30)
        let quiet = try list.add(ChecklistDraft(title: "Quiet", due: due(2026, 10, 28, 15), repeatRule: .daily, remindersEnabled: false), now: now)
        try list.snooze(quiet.id, for: .tenMinutes, now: now, calendar: calendar)
        try list.add(ChecklistDraft(title: "Loud", due: due(2026, 10, 28, 16)), now: now)
        let reminders = plan(list, at: now)
        #expect(reminders.map(\.kind) == [.due])
        #expect(reminders.map(\.title) == ["Loud"])
    }
}

struct ChecklistReminderActionTests {
    private let calendar = Zones.honolulu

    @Test func doneFromANotificationCompletesThatOccurrence() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), repeatRule: .daily))
        let applied = try list.apply(.done, taskID: id, occurrenceKey: "2026-10-28T08:00", now: at(2026, 10, 28, 8, 2), calendar: calendar)
        #expect(applied)
        #expect(list.task(id)?.due == due(2026, 10, 29, 8))
        #expect(list.history.count == 1)
    }

    @Test func aStaleNotificationNeverTouchesTheNextOccurrence() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), repeatRule: .daily))
        try list.complete(id, now: at(2026, 10, 28, 8, 1), calendar: calendar)
        let before = list
        for action in ChecklistReminderAction.allCases {
            #expect(try list.apply(action, taskID: id, occurrenceKey: "2026-10-28T08:00", now: at(2026, 10, 28, 8, 5), calendar: calendar) == false)
        }
        #expect(list == before)
        #expect(!list.isCurrentOccurrence(taskID: id, occurrenceKey: "2026-10-28T08:00"))
        #expect(list.isCurrentOccurrence(taskID: id, occurrenceKey: "2026-10-29T08:00"))
        #expect(try list.apply(.done, taskID: UUID(), occurrenceKey: nil, now: at(2026, 10, 28, 8, 5), calendar: calendar) == false)
    }

    @Test func doneTheNextDayAppliesToTheRolledOccurrence() throws {
        // Planned on the 28th, the reminder for the 29th's occurrence is tapped on the 29th
        // before the app has opened that day.
        var (list, id) = try checklist(with: ChecklistDraft(title: "Brush teeth", due: due(2026, 10, 28, 23), repeatRule: .daily))
        let planned = list.reminderPlan(now: at(2026, 10, 28, 22), calendar: calendar, locale: enUS)
        let nextDay = try #require(planned.first { $0.occurrenceKey == "2026-10-29T23:00" })
        let now = at(2026, 10, 29, 23, 5)
        #expect(try list.apply(.done, taskID: id, occurrenceKey: nextDay.occurrenceKey, now: now, calendar: calendar))
        #expect(list.history.first?.scheduledDue == due(2026, 10, 29, 23))
        #expect(list.task(id)?.due == due(2026, 10, 30, 23))
    }

    @Test func yesterdaysReminderIsIgnoredAfterRollingForward() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Brush teeth", due: due(2026, 10, 28, 23), repeatRule: .daily))
        let now = at(2026, 10, 29, 9)
        #expect(try list.apply(.done, taskID: id, occurrenceKey: "2026-10-28T23:00", now: now, calendar: calendar) == false)
        // The day still rolled forward, with nothing completed.
        #expect(list.history.isEmpty)
        #expect(list.task(id)?.due == due(2026, 10, 29, 23))
    }

    @Test func snoozeButtons() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Stretch", due: due(2026, 10, 28, 9)))
        let now = at(2026, 10, 28, 9, 1)
        try list.apply(.snooze10, taskID: id, occurrenceKey: "2026-10-28T09:00", now: now, calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == at(2026, 10, 28, 9, 11))
        // Snoozing again from the snoozed reminder still matches: the occurrence did not change.
        try list.apply(.snooze60, taskID: id, occurrenceKey: "2026-10-28T09:00", now: now, calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == at(2026, 10, 28, 10, 1))
        #expect(list.history.isEmpty)
    }

    @Test func actionIdentifiersMatchTheNotificationContract() {
        #expect(ChecklistReminderAction.allCases.map(\.rawValue) == ["checklist.done", "checklist.snooze10", "checklist.snooze60"])
        #expect(ChecklistReminderIDs.category == "checklist.reminder")
    }
}
