import Foundation
import Testing
@testable import ChecklistCore

struct ChecklistSectionTests {
    private let calendar = Zones.honolulu

    private func group(_ due: ChecklistDue?, at now: Date, calendar: Calendar = Zones.honolulu) -> ChecklistGroup {
        Checklist.group(of: ChecklistTask(title: "T", due: due, createdAt: at(2026, 1, 1)), now: now, calendar: calendar)
    }

    @Test func nothingIsEverOverdue() {
        #expect(ChecklistGroup.allCases == [.today, .upcoming, .noDate])
        #expect(ChecklistGroup.allCases.map(\.title) == ["Today", "Upcoming", "No date"])
    }

    @Test func dateOnlyTasksStayInTodayUntilDone() {
        #expect(group(due(2026, 10, 28), at: at(2026, 10, 28, 0, 0, 0)) == .today)
        #expect(group(due(2026, 10, 28), at: at(2026, 10, 28, 23, 59, 59)) == .today)
        // A one-off left unfinished carries over into the next day's Today.
        #expect(group(due(2026, 10, 28), at: at(2026, 10, 29, 0, 0, 0)) == .today)
        #expect(group(due(2026, 10, 20), at: at(2026, 10, 29, 9)) == .today)
        #expect(group(due(2026, 10, 29), at: at(2026, 10, 28, 23, 59, 59)) == .upcoming)
    }

    @Test func timedTasksStayInTodayAfterTheirTime() {
        #expect(group(due(2026, 10, 28, 23, 30), at: at(2026, 10, 28, 23, 29)) == .today)
        #expect(group(due(2026, 10, 28, 23, 30), at: at(2026, 10, 28, 23, 31)) == .today)
        #expect(group(due(2026, 10, 28, 23, 30), at: at(2026, 10, 29, 0, 10)) == .today)
        #expect(group(due(2026, 10, 29, 0, 0), at: at(2026, 10, 28, 23, 59)) == .upcoming)
        #expect(group(due(2026, 10, 29, 0, 0), at: at(2026, 10, 29, 0, 0)) == .today)
        #expect(group(nil, at: at(2026, 10, 28)) == .noDate)
    }

    @Test func midnightDependsOnTheCalendarsZone() {
        let instant = at(2026, 10, 29, 5, 30, in: Zones.utc) // 01:30 on the 29th in New York, 19:30 on the 28th in Honolulu
        #expect(group(due(2026, 10, 29), at: instant, calendar: Zones.newYork) == .today)
        #expect(group(due(2026, 10, 29), at: instant, calendar: Zones.honolulu) == .upcoming)
    }

    @Test func groupsAreOrderedByDueThenPriorityThenTitle() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        let now = at(2026, 10, 28, 12)
        try list.add(ChecklistDraft(title: "banana", due: due(2026, 10, 28, 18)), now: created)
        try list.add(ChecklistDraft(title: "Apple", due: due(2026, 10, 28, 18)), now: created)
        try list.add(ChecklistDraft(title: "Zebra", due: due(2026, 10, 28, 18), priority: .high), now: created)
        try list.add(ChecklistDraft(title: "Early", due: due(2026, 10, 28, 13), priority: .low), now: created)
        try list.add(ChecklistDraft(title: "All day", due: due(2026, 10, 28)), now: created)
        try list.add(ChecklistDraft(title: "Carried over", due: due(2026, 10, 27, 9)), now: created)
        try list.add(ChecklistDraft(title: "Passed", due: due(2026, 10, 28, 11)), now: created)
        try list.add(ChecklistDraft(title: "Next week", due: due(2026, 11, 4)), now: created)
        try list.add(ChecklistDraft(title: "Tomorrow", due: due(2026, 10, 29, 9)), now: created)
        try list.add(ChecklistDraft(title: "someday", priority: .low), now: created)
        try list.add(ChecklistDraft(title: "Important someday", priority: .high), now: created)
        try list.add(ChecklistDraft(title: "Another someday"), now: created)

        let sections = list.sections(now: now, calendar: calendar)
        #expect(sections.today.map(\.title) == ["Carried over", "All day", "Passed", "Early", "Zebra", "Apple", "banana"])
        #expect(sections.upcoming.map(\.title) == ["Tomorrow", "Next week"])
        #expect(sections.noDate.map(\.title) == ["Important someday", "Another someday", "someday"])
        #expect(sections.openCount == 12)
        // Same input, same order, regardless of insertion order.
        var reversed = Checklist()
        for task in list.tasks.reversed() {
            try reversed.add(ChecklistDraft(task), id: task.id, now: created)
        }
        #expect(reversed.sections(now: now, calendar: calendar).today.map(\.id) == sections.today.map(\.id))
    }

    @Test func timeFramesSortMorningMiddayWheneverNight() {
        #expect(ChecklistTimeFrame.allCases == [.morning, .midday, .whenever, .night])
        #expect(ChecklistTimeFrame.allCases.map(\.title) == ["Morning", "Midday", "Whenever", "Night"])
        #expect(ChecklistTimeFrame.allCases.sorted(by: >).sorted() == ChecklistTimeFrame.allCases)
    }

    @Test func todaySortsByTimeFrameBeforeTime() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        try list.add(ChecklistDraft(title: "Early night", due: due(2026, 10, 28, 6), timeFrame: .night), now: created)
        try list.add(ChecklistDraft(title: "Whenever", due: due(2026, 10, 28, 3)), now: created)
        try list.add(ChecklistDraft(title: "Carried over", due: due(2026, 10, 27)), now: created)
        try list.add(ChecklistDraft(title: "Lunch", due: due(2026, 10, 28), timeFrame: .midday), now: created)
        try list.add(ChecklistDraft(title: "Late breakfast", due: due(2026, 10, 28, 20), timeFrame: .morning), now: created)
        let today = list.todaySections(now: at(2026, 10, 28, 5), calendar: calendar).today
        #expect(today.map(\.title) == ["Late breakfast", "Lunch", "Carried over", "Whenever", "Early night"])
    }

    @Test func insideATimeFrameTasksSortByTimeThenPriority() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        try list.add(ChecklistDraft(title: "A", due: due(2026, 10, 28, 9), priority: .low, timeFrame: .morning), now: created)
        try list.add(ChecklistDraft(title: "B", due: due(2026, 10, 28, 8), timeFrame: .morning), now: created)
        try list.add(ChecklistDraft(title: "C", due: due(2026, 10, 28), priority: .high, timeFrame: .morning), now: created)
        try list.add(ChecklistDraft(title: "D", due: due(2026, 10, 28, 8), priority: .high, timeFrame: .morning), now: created)
        let today = list.sections(now: at(2026, 10, 28, 7), calendar: calendar).today
        #expect(today.map(\.title) == ["C", "D", "B", "A"])
    }

    @Test func upcomingSortsByDayThenTimeFrame() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        try list.add(ChecklistDraft(title: "Fri night", due: due(2026, 10, 30, 6), timeFrame: .night), now: created)
        try list.add(ChecklistDraft(title: "Thu night", due: due(2026, 10, 29, 21), timeFrame: .night), now: created)
        try list.add(ChecklistDraft(title: "Thu morning", due: due(2026, 10, 29, 22), timeFrame: .morning), now: created)
        try list.add(ChecklistDraft(title: "Fri morning", due: due(2026, 10, 30), timeFrame: .morning), now: created)
        try list.add(ChecklistDraft(title: "Thu whenever", due: due(2026, 10, 29)), now: created)
        let snoozed = try list.add(ChecklistDraft(title: "Snoozed to Thu", due: due(2026, 10, 28, 9), timeFrame: .midday), now: created)
        try list.snooze(snoozed.id, until: at(2026, 10, 29, 23), now: at(2026, 10, 28, 9, 5))
        let upcoming = list.sections(now: at(2026, 10, 28, 12), calendar: calendar).upcoming
        #expect(upcoming.map(\.title) == ["Thu morning", "Snoozed to Thu", "Thu whenever", "Thu night", "Fri morning", "Fri night"])
    }

    @Test func undatedTasksSortByTimeFrameThenPriority() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        try list.add(ChecklistDraft(title: "Night", timeFrame: .night), now: created)
        try list.add(ChecklistDraft(title: "a whenever"), now: created)
        try list.add(ChecklistDraft(title: "b whenever", priority: .high), now: created)
        try list.add(ChecklistDraft(title: "Midday", timeFrame: .midday), now: created)
        try list.add(ChecklistDraft(title: "Morning", priority: .low, timeFrame: .morning), now: created)
        let noDate = list.sections(now: at(2026, 10, 28, 12), calendar: calendar).noDate
        #expect(noDate.map(\.title) == ["Morning", "Midday", "b whenever", "a whenever", "Night"])
    }

    @Test func completionsAreHiddenByDefault() throws {
        var list = Checklist()
        let task = try list.add(ChecklistDraft(title: "One"), now: at(2026, 10, 1))
        try list.complete(task.id, now: at(2026, 10, 28, 8), calendar: calendar)
        #expect(!list.settings.showCompleted)
        #expect(list.sections(now: at(2026, 10, 28, 12), calendar: calendar).done.isEmpty)
        #expect(list.sections(now: at(2026, 10, 28, 12), calendar: calendar).isEmpty)
        #expect(list.todaySections(now: at(2026, 10, 28, 12), calendar: calendar).done.isEmpty)
    }

    @Test func doneListsRecentCompletionsNewestFirstWhenShown() throws {
        var list = Checklist()
        list.settings.showCompleted = true
        for (index, title) in ["One", "Two", "Three"].enumerated() {
            let task = try list.add(ChecklistDraft(title: title), now: at(2026, 10, 1))
            try list.complete(task.id, now: at(2026, 10, 28, 8 + index), calendar: calendar)
        }
        let sections = list.sections(now: at(2026, 10, 28, 12), calendar: calendar, doneLimit: 2)
        #expect(sections.done.map(\.title) == ["Three", "Two"])
        #expect(!sections.isEmpty)
        #expect(Checklist().sections(now: at(2026, 10, 28), calendar: calendar).isEmpty)
    }

    @Test func searchMatchesTitlesAndNotesIgnoringCaseAndAccents() throws {
        var list = Checklist()
        try list.add(ChecklistDraft(title: "Café receipts"), now: at(2026, 10, 1))
        try list.add(ChecklistDraft(title: "Groceries", notes: "eggs, CAFE beans"), now: at(2026, 10, 1))
        try list.add(ChecklistDraft(title: "Gym"), now: at(2026, 10, 1))
        let found = list.sections(now: at(2026, 10, 28), calendar: calendar, matching: " cafe ")
        #expect(found.noDate.map(\.title) == ["Café receipts", "Groceries"])
        #expect(list.sections(now: at(2026, 10, 28), calendar: calendar, matching: "").openCount == 3)
    }

    @Test func todayKeepsTodaysTasksAndTodaysCompletionsWhenShown() throws {
        var list = Checklist()
        let created = at(2026, 10, 1)
        let now = at(2026, 10, 28, 12)
        try list.add(ChecklistDraft(title: "Carried over", due: due(2026, 10, 27, 9)), now: created)
        try list.add(ChecklistDraft(title: "Evening run", due: due(2026, 10, 28, 18)), now: created)
        try list.add(ChecklistDraft(title: "All day", due: due(2026, 10, 28)), now: created)
        try list.add(ChecklistDraft(title: "Tomorrow", due: due(2026, 10, 29, 9)), now: created)
        try list.add(ChecklistDraft(title: "Someday"), now: created)
        for (title, completedAt) in [("Yesterday", at(2026, 10, 27, 23, 59, 59)), ("Early", at(2026, 10, 28, 0, 0, 0)), ("Morning", at(2026, 10, 28, 9))] {
            let task = try list.add(ChecklistDraft(title: title), now: created)
            try list.complete(task.id, now: completedAt, calendar: calendar)
        }

        let hidden = list.todaySections(now: now, calendar: calendar)
        #expect(hidden.today.map(\.title) == ["Carried over", "All day", "Evening run"])
        #expect(hidden.upcoming.isEmpty)
        #expect(hidden.noDate.isEmpty)
        #expect(hidden.done.isEmpty)

        list.settings.showCompleted = true
        let today = list.todaySections(now: now, calendar: calendar)
        #expect(today.today == hidden.today)
        #expect(today.done.map(\.title) == ["Morning", "Early"])
        // The full list still has everything.
        let all = list.sections(now: now, calendar: calendar)
        #expect(all.upcoming.map(\.title) == ["Tomorrow"])
        #expect(all.noDate.map(\.title) == ["Someday"])
        #expect(all.done.count == 3)
    }

    @Test func todaysCompletionsEndAtMidnightInTheCalendarsZone() throws {
        var list = Checklist()
        list.settings.showCompleted = true
        let task = try list.add(ChecklistDraft(title: "Stretch"), now: at(2026, 10, 1))
        // 01:30 in New York on the 29th, 19:30 in Honolulu on the 28th.
        try list.complete(task.id, now: at(2026, 10, 29, 5, 30, in: Zones.utc), calendar: Zones.newYork)
        #expect(list.completions(on: day(2026, 10, 29), calendar: Zones.newYork).count == 1)
        #expect(list.completions(on: day(2026, 10, 28), calendar: Zones.newYork).isEmpty)
        #expect(list.completions(on: day(2026, 10, 28), calendar: Zones.honolulu).count == 1)
        #expect(list.todaySections(now: at(2026, 10, 29, 12, in: Zones.newYork), calendar: Zones.newYork).done.count == 1)
        #expect(list.todaySections(now: at(2026, 10, 28, 23, 59, 59, in: Zones.honolulu), calendar: Zones.honolulu).done.count == 1)
        #expect(list.todaySections(now: at(2026, 10, 29, 0, 0, 0, in: Zones.honolulu), calendar: Zones.honolulu).isEmpty)
    }

    @Test func glanceLine() throws {
        var list = Checklist()
        let now = at(2026, 10, 28, 12)
        #expect(list.glance(now: now, calendar: calendar) == "Nothing today")
        try list.add(ChecklistDraft(title: "Later", due: due(2026, 10, 30)), now: now)
        #expect(list.glance(now: now, calendar: calendar) == "Nothing today")
        let a = try list.add(ChecklistDraft(title: "A", due: due(2026, 10, 28, 9)), now: now)
        let b = try list.add(ChecklistDraft(title: "B", due: due(2026, 10, 27)), now: now)
        #expect(list.glance(now: now, calendar: calendar) == "2 left today")
        try list.complete(a.id, now: now, calendar: calendar)
        #expect(list.glance(now: now, calendar: calendar) == "1 left today")
        try list.complete(b.id, now: now, calendar: calendar)
        // Shown or not, today's completions count.
        #expect(list.glance(now: now, calendar: calendar) == "All done today")
        #expect(list.glance(now: at(2026, 10, 29, 9), calendar: calendar) == "Nothing today")
    }
}
