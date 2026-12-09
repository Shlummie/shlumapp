import Foundation
import Testing
@testable import ChecklistCore

struct ChecklistCompletionTests {
    private let calendar = Zones.honolulu

    @Test func lateCompletionOfADailyTaskMovesToTheNextOccurrenceAfterNow() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 25, 8), repeatRule: .daily))
        let record = try list.complete(id, now: at(2026, 10, 28, 10), calendar: calendar)
        #expect(list.task(id)?.due == due(2026, 10, 29, 8))
        #expect(record.scheduledDue == due(2026, 10, 25, 8))
        #expect(list.history.count == 1)
        #expect(list.tasks.count == 1)
        #expect(list.todayCount(now: at(2026, 10, 28, 10), calendar: calendar) == 0)
    }

    @Test func completingBeforeTodaysTimeLandsOnToday() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 25, 8), repeatRule: .daily))
        try list.complete(id, now: at(2026, 10, 28, 7), calendar: calendar)
        #expect(list.task(id)?.due == due(2026, 10, 28, 8))
    }

    @Test func completingOnTimeMovesOneOccurrenceAhead() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), repeatRule: .daily))
        try list.complete(id, now: at(2026, 10, 28, 7, 55), calendar: calendar)
        #expect(list.task(id)?.due == due(2026, 10, 29, 8))
    }

    @Test func dateOnlyRepeats() throws {
        var (late, lateID) = try checklist(with: ChecklistDraft(title: "Plants", due: due(2026, 10, 26), repeatRule: .daily))
        try late.complete(lateID, now: at(2026, 10, 28, 10), calendar: calendar)
        // Yesterday's chore done late leaves today's still to do.
        #expect(late.task(lateID)?.due == due(2026, 10, 28))

        var (onTime, onTimeID) = try checklist(with: ChecklistDraft(title: "Plants", due: due(2026, 10, 28), repeatRule: .everyDays(3)))
        try onTime.complete(onTimeID, now: at(2026, 10, 28, 23, 59), calendar: calendar)
        #expect(onTime.task(onTimeID)?.due == due(2026, 10, 31))
    }

    @Test func weeklyLateCompletionSkipsPastOccurrences() throws {
        let rule = ChecklistRepeat.weekly([.monday, .wednesday, .friday])
        var (list, id) = try checklist(with: ChecklistDraft(title: "Gym", due: due(2026, 10, 19, 18, 30), repeatRule: rule))
        try list.complete(id, now: at(2026, 10, 28, 19), calendar: calendar)
        #expect(list.task(id)?.due == due(2026, 10, 30, 18, 30))
    }

    @Test func completingAOneOffTaskMovesItToHistory() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Call pharmacy", notes: "Refill", due: due(2026, 10, 28, 15), priority: .high))
        let record = try list.complete(id, now: at(2026, 10, 28, 14), calendar: calendar)
        #expect(list.tasks.isEmpty)
        #expect(list.history == [record])
        #expect(record.taskID == id)
        #expect(record.title == "Call pharmacy")
        #expect(record.completedAt == at(2026, 10, 28, 14))
    }

    @Test func uncompleteRestoresAOneOffTaskExactly() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Call pharmacy", notes: "Refill", due: due(2026, 10, 28, 15), priority: .high))
        let original = try #require(list.task(id))
        let record = try list.complete(id, now: at(2026, 10, 28, 14), calendar: calendar)
        let restored = try list.uncomplete(record.id, now: at(2026, 10, 28, 14, 1))
        #expect(list.history.isEmpty)
        #expect(restored.id == original.id)
        #expect(restored.title == original.title)
        #expect(restored.notes == original.notes)
        #expect(restored.due == original.due)
        #expect(restored.priority == original.priority)
        #expect(restored.createdAt == original.createdAt)
    }

    @Test func uncompleteRestoresTheRepeatingTasksPreviousDueAndSnooze() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 27, 8), repeatRule: .daily))
        let snooze = at(2026, 10, 28, 10, 10)
        try list.snooze(id, until: snooze, now: at(2026, 10, 28, 10))
        let record = try list.complete(id, now: at(2026, 10, 28, 10, 5), calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == nil)
        try list.uncomplete(record.id, now: at(2026, 10, 28, 10, 6))
        #expect(list.task(id)?.due == due(2026, 10, 27, 8))
        #expect(list.task(id)?.snoozedUntil == snooze)
        #expect(list.history.isEmpty)
        #expect(list.tasks.count == 1)
    }

    @Test func uncompleteOnlyTouchesTheTaskWithThatID() throws {
        var list = Checklist()
        let first = try list.add(ChecklistDraft(title: "Water plants", due: due(2026, 10, 28)), now: at(2026, 10, 1))
        let second = try list.add(ChecklistDraft(title: "Water plants", due: due(2026, 10, 29)), now: at(2026, 10, 1))
        let record = try list.complete(first.id, now: at(2026, 10, 28, 9), calendar: calendar)
        try list.uncomplete(record.id, now: at(2026, 10, 28, 9, 1))
        #expect(list.tasks.count == 2)
        #expect(list.task(second.id) == second)
        #expect(list.task(first.id)?.due == due(2026, 10, 28))
        #expect(throws: ChecklistError.completionNotFound) {
            try list.uncomplete(record.id, now: at(2026, 10, 28, 9, 2))
        }
    }

    @Test func uncompletingAfterDeletingARepeatingTaskBringsItBack() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), repeatRule: .daily))
        let record = try list.complete(id, now: at(2026, 10, 28, 9), calendar: calendar)
        try list.delete(id)
        #expect(list.history.count == 1)
        try list.uncomplete(record.id, now: at(2026, 10, 28, 9, 1))
        #expect(list.task(id)?.due == due(2026, 10, 28, 8))
    }

    @Test func historyKeepsTheNewestThousand() throws {
        var list = Checklist()
        let start = at(2026, 1, 1)
        for index in 0..<(Checklist.historyLimit + 5) {
            let task = try list.add(ChecklistDraft(title: "Task \(index)"), now: start)
            try list.complete(task.id, now: start.addingTimeInterval(TimeInterval(index * 60)), calendar: calendar)
        }
        #expect(list.history.count == Checklist.historyLimit)
        #expect(list.history.first?.title == "Task \(Checklist.historyLimit + 4)")
        #expect(list.history.last?.title == "Task 5")
        #expect(zip(list.history, list.history.dropFirst()).allSatisfy { $0.completedAt >= $1.completedAt })
    }

    @Test func historyStaysNewestFirstWhenCompletionsArriveOutOfOrder() throws {
        var list = Checklist()
        let a = try list.add(ChecklistDraft(title: "A"), now: at(2026, 10, 1))
        let b = try list.add(ChecklistDraft(title: "B"), now: at(2026, 10, 1))
        try list.complete(a.id, now: at(2026, 10, 28, 12), calendar: calendar)
        try list.complete(b.id, now: at(2026, 10, 28, 8), calendar: calendar)
        #expect(list.history.map(\.title) == ["A", "B"])
    }
}

struct ChecklistSkipSnoozeEditTests {
    private let calendar = Zones.honolulu

    @Test func skipAdvancesWithoutHistory() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Gym", due: due(2026, 10, 26, 18, 30), repeatRule: .weekly([.monday, .wednesday, .friday])))
        try list.skip(id, now: at(2026, 10, 26, 10), calendar: calendar)
        #expect(list.task(id)?.due == due(2026, 10, 28, 18, 30))
        #expect(list.history.isEmpty)
    }

    @Test func skipALongUnopenedTaskLandsOnTheNextPendingOccurrence() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Plants", due: due(2026, 10, 1), repeatRule: .daily))
        try list.skip(id, now: at(2026, 10, 28, 10), calendar: calendar)
        #expect(list.task(id)?.due == due(2026, 10, 28))
    }

    @Test func skipIsOnlyForRepeatingTasks() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Once", due: due(2026, 10, 28)))
        #expect(throws: ChecklistError.notRepeating) {
            try list.skip(id, now: at(2026, 10, 28, 10), calendar: calendar)
        }
    }

    @Test func snoozeOptions() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Stretch", due: due(2026, 10, 28, 9)))
        let now = at(2026, 10, 28, 9, 5)
        try list.snooze(id, for: .tenMinutes, now: now, calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == at(2026, 10, 28, 9, 15))
        try list.snooze(id, for: .oneHour, now: now, calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == at(2026, 10, 28, 10, 5))
        list.settings.reminderTime = ChecklistTime(hour: 7, minute: 30)
        try list.snooze(id, for: .tomorrow, now: now, calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == at(2026, 10, 29, 7, 30))
        try list.snooze(id, for: .until(at(2026, 11, 2, 14)), now: now, calendar: calendar)
        #expect(list.task(id)?.snoozedUntil == at(2026, 11, 2, 14))
        #expect(throws: ChecklistError.snoozeInPast) {
            try list.snooze(id, until: now, now: now)
        }
        try list.clearSnooze(id, now: now)
        #expect(list.task(id)?.snoozedUntil == nil)
    }

    @Test func aSnoozedTaskComesBackToTodayWhenTheSnoozeEnds() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Stretch", due: due(2026, 10, 28, 9)))
        let now = at(2026, 10, 28, 9, 30)
        let task = try #require(list.task(id))
        #expect(Checklist.group(of: task, now: now, calendar: calendar) == .today)
        try list.snooze(id, for: .tomorrow, now: now, calendar: calendar)
        #expect(list.sections(now: now, calendar: calendar).upcoming.map(\.id) == [id])
        try list.snooze(id, for: .tenMinutes, now: now, calendar: calendar)
        #expect(list.sections(now: now, calendar: calendar).today.map(\.id) == [id])
        // When the snooze runs out the task is simply in Today again.
        #expect(list.sections(now: at(2026, 10, 28, 9, 41), calendar: calendar).today.map(\.id) == [id])
    }

    @Test func editingTheDueClearsASnoozeButEditingTheTitleDoesNot() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Stretch", due: due(2026, 10, 28, 9)))
        let now = at(2026, 10, 28, 9, 30)
        try list.snooze(id, for: .oneHour, now: now, calendar: calendar)
        var draft = ChecklistDraft(try #require(list.task(id)))
        draft.title = "  Stretch legs  "
        let renamed = try list.update(id, with: draft, now: now)
        #expect(renamed.title == "Stretch legs")
        #expect(renamed.snoozedUntil != nil)
        #expect(renamed.updatedAt == now)
        draft.due = due(2026, 10, 29, 9)
        #expect(try list.update(id, with: draft, now: now).snoozedUntil == nil)
    }

    @Test func theTimeFrameIsSavedAndKeptAcrossEdits() throws {
        let (fresh, freshID) = try checklist(with: ChecklistDraft(title: "Anything"))
        #expect(fresh.task(freshID)?.timeFrame == .whenever)

        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), timeFrame: .morning, repeatRule: .daily))
        let task = try #require(list.task(id))
        #expect(task.timeFrame == .morning)
        #expect(ChecklistDraft(task).timeFrame == .morning)
        let now = at(2026, 10, 28, 9)
        var draft = ChecklistDraft(task)
        draft.timeFrame = .night
        try list.update(id, with: draft, now: now)
        #expect(list.task(id)?.timeFrame == .night)
        // Completing, rolling forward and undoing keep it.
        let record = try list.complete(id, now: now, calendar: calendar)
        #expect(list.task(id)?.timeFrame == .night)
        let rolled = list.rollForward(now: at(2026, 10, 31, 9), calendar: calendar)
        #expect(rolled)
        #expect(list.task(id)?.timeFrame == .night)
        let restored = try list.uncomplete(record.id, now: now)
        #expect(restored.timeFrame == .night)
    }

    @Test func theReminderSwitchIsSavedAndKeptAcrossEdits() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Stretch", due: due(2026, 10, 28, 9)))
        #expect(list.task(id)?.remindersEnabled == true)
        let now = at(2026, 10, 28, 9, 30)
        var draft = ChecklistDraft(try #require(list.task(id)))
        draft.remindersEnabled = false
        try list.update(id, with: draft, now: now)
        #expect(list.task(id)?.remindersEnabled == false)
        // A draft made from the task carries the switch, so other edits keep it.
        var renamed = ChecklistDraft(try #require(list.task(id)))
        renamed.title = "Stretch legs"
        #expect(try list.update(id, with: renamed, now: now).remindersEnabled == false)
        // Completing and undoing restores the task as it was, switch included.
        let record = try list.complete(id, now: now, calendar: calendar)
        #expect(try list.uncomplete(record.id, now: now).remindersEnabled == false)
        let (quiet, quietID) = try checklist(with: ChecklistDraft(title: "Quiet", remindersEnabled: false))
        #expect(quiet.task(quietID)?.remindersEnabled == false)
    }

    @Test func deleteRemovesTheTaskButKeepsItsHistory() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 10, 28, 8), repeatRule: .daily))
        try list.complete(id, now: at(2026, 10, 28, 9), calendar: calendar)
        try list.delete(id)
        #expect(list.tasks.isEmpty)
        #expect(list.history.count == 1)
        #expect(throws: ChecklistError.taskNotFound) { try list.delete(id) }
    }

    @Test func validation() {
        var list = Checklist()
        let now = at(2026, 10, 28)
        #expect(throws: ChecklistError.emptyTitle) { try list.add(ChecklistDraft(title: "   "), now: now) }
        #expect(throws: ChecklistError.repeatNeedsDate) { try list.add(ChecklistDraft(title: "A", repeatRule: .daily), now: now) }
        #expect(throws: ChecklistError.noWeekdays) { try list.add(ChecklistDraft(title: "A", due: due(2026, 10, 28), repeatRule: .weekly([])), now: now) }
        #expect(throws: ChecklistError.invalidInterval) { try list.add(ChecklistDraft(title: "A", due: due(2026, 10, 28), repeatRule: .everyDays(0)), now: now) }
        #expect(list.tasks.isEmpty)
    }
}

struct ChecklistRollForwardTests {
    private let calendar = Zones.honolulu

    @Test func aDailyDateOnlyTaskFromYesterdayStartsTodayFresh() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Plants", due: due(2026, 10, 27), repeatRule: .daily))
        let now = at(2026, 10, 28, 10)
        let moved = list.rollForward(now: now, calendar: calendar)
        #expect(moved)
        #expect(list.task(id)?.due == due(2026, 10, 28))
        #expect(list.task(id)?.updatedAt == now)
        #expect(list.history.isEmpty)
        #expect(list.sections(now: now, calendar: calendar).today.map(\.id) == [id])
    }

    @Test func aDailyTimedTaskKeepsItsTimeEvenWhenItHasPassed() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Brush teeth", due: due(2026, 10, 27, 23), repeatRule: .daily))
        var later = list
        let moved = list.rollForward(now: at(2026, 10, 28, 9), calendar: calendar)
        #expect(moved)
        #expect(list.task(id)?.due == due(2026, 10, 28, 23))
        // Opened only after today's time: still today's occurrence, still in Today.
        let lateNow = at(2026, 10, 28, 23, 30)
        let movedLate = later.rollForward(now: lateNow, calendar: calendar)
        #expect(movedLate)
        #expect(later.task(id)?.due == due(2026, 10, 28, 23))
        #expect(later.sections(now: lateNow, calendar: calendar).today.map(\.id) == [id])
    }

    @Test func aWeeklyTaskMovesToItsNextChosenDay() throws {
        // Due Monday 2026-10-26; today is Thursday 2026-10-29, so the next is Friday.
        var (list, id) = try checklist(with: ChecklistDraft(title: "Gym", due: due(2026, 10, 26, 18, 30), repeatRule: .weekly([.monday, .wednesday, .friday])))
        let now = at(2026, 10, 29, 10)
        let moved = list.rollForward(now: now, calendar: calendar)
        #expect(moved)
        #expect(list.task(id)?.due == due(2026, 10, 30, 18, 30))
        #expect(list.sections(now: now, calendar: calendar).upcoming.map(\.id) == [id])
    }

    @Test func aPastSnoozeIsClearedAndAPendingOneKept() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        let ended = try list.add(ChecklistDraft(title: "Ended", due: due(2026, 10, 27, 9), repeatRule: .daily), now: created)
        let pending = try list.add(ChecklistDraft(title: "Pending", due: due(2026, 10, 27, 9), repeatRule: .daily), now: created)
        try list.snooze(ended.id, until: at(2026, 10, 28, 8), now: at(2026, 10, 27, 22))
        try list.snooze(pending.id, until: at(2026, 10, 28, 12), now: at(2026, 10, 27, 22))
        let moved = list.rollForward(now: at(2026, 10, 28, 10), calendar: calendar)
        #expect(moved)
        #expect(list.task(ended.id)?.snoozedUntil == nil)
        #expect(list.task(ended.id)?.due == due(2026, 10, 28, 9))
        #expect(list.task(pending.id)?.snoozedUntil == at(2026, 10, 28, 12))
        #expect(list.task(pending.id)?.due == due(2026, 10, 28, 9))
    }

    @Test func oneOffTasksAreUntouchedAndCarryOverIntoToday() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Return books", due: due(2026, 10, 25)))
        let before = list
        let now = at(2026, 10, 28, 10)
        let moved = list.rollForward(now: now, calendar: calendar)
        #expect(!moved)
        #expect(list == before)
        #expect(list.sections(now: now, calendar: calendar).today.map(\.id) == [id])
    }

    @Test func nothingToMoveReturnsFalse() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        try list.add(ChecklistDraft(title: "Today", due: due(2026, 10, 28, 8), repeatRule: .daily), now: created)
        try list.add(ChecklistDraft(title: "Later", due: due(2026, 10, 30), repeatRule: .everyDays(3)), now: created)
        try list.add(ChecklistDraft(title: "Undated"), now: created)
        let before = list
        let moved = list.rollForward(now: at(2026, 10, 28, 23, 59), calendar: calendar)
        #expect(!moved)
        #expect(list == before)
        // Rolling twice changes nothing the second time.
        var stale = try checklist(with: ChecklistDraft(title: "Plants", due: due(2026, 10, 1), repeatRule: .daily)).0
        let first = stale.rollForward(now: at(2026, 10, 28, 10), calendar: calendar)
        let second = stale.rollForward(now: at(2026, 10, 28, 11), calendar: calendar)
        #expect(first)
        #expect(!second)
    }

    @Test func tickingAfterANewDayCompletesTodaysOccurrence() throws {
        // A daily 23:00 task left unticked on Oct 28 and ticked on Oct 29.
        var (list, id) = try checklist(with: ChecklistDraft(title: "Brush teeth", due: due(2026, 10, 28, 23), repeatRule: .daily))
        let now = at(2026, 10, 29, 22)
        list.rollForward(now: now, calendar: calendar)
        let record = try list.complete(id, now: now, calendar: calendar)
        #expect(record.scheduledDue == due(2026, 10, 29, 23))
        #expect(list.task(id)?.due == due(2026, 10, 30, 23))
        #expect(list.todayCount(now: now, calendar: calendar) == 0)
    }
}
