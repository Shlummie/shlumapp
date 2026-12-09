import ChecklistCore
import Foundation

/// Believable synthetic tasks for UI-test launches, laid out relative to `now` so every group
/// has something in it: a daily morning task whose time today has passed, a one-off carried over
/// from yesterday, midday and night items, a Mon/Wed/Fri repeat, upcoming and undated items, and
/// a few recent completions (at least one of them today). Time frames vary so Today shows the
/// Morning, Midday, Whenever, Night order.
enum ChecklistSampleData {
    static func make(now: Date, calendar: Calendar) -> Checklist {
        var list = Checklist()
        let today = ChecklistDay(now, calendar: calendar)
        let created = now.addingTimeInterval(-14 * 86_400)

        @discardableResult
        func add(_ draft: ChecklistDraft) -> ChecklistTask? {
            try? list.add(draft, now: created)
        }

        let minutesNow = ChecklistTime(now, calendar: calendar).minutesSinceMidnight
        let earlierMinutes = max(0, (minutesNow - 60) / 15 * 15)
        add(ChecklistDraft(
            title: "Take vitamins",
            notes: "With breakfast",
            due: ChecklistDue(day: today, time: ChecklistTime(hour: earlierMinutes / 60, minute: earlierMinutes % 60)),
            priority: .high,
            timeFrame: .morning,
            repeatRule: .daily
        ))
        add(ChecklistDraft(title: "Return library books", due: ChecklistDue(day: today.adding(days: -1))))

        let laterMinutes = ((minutesNow + 90) / 15 + 1) * 15
        let laterToday = laterMinutes < 24 * 60 ? ChecklistTime(hour: laterMinutes / 60, minute: laterMinutes % 60) : nil
        add(ChecklistDraft(
            title: "Call the pharmacy",
            notes: "Refill the inhaler prescription",
            due: ChecklistDue(day: today, time: laterToday),
            timeFrame: .midday
        ))
        add(ChecklistDraft(title: "Pick up dry cleaning", due: ChecklistDue(day: today)))
        add(ChecklistDraft(title: "Read before bed", due: ChecklistDue(day: today), timeFrame: .night, repeatRule: .daily))

        let gymTime = ChecklistTime(hour: 18, minute: 30)
        let gymDays: Set<ChecklistWeekday> = [.monday, .wednesday, .friday]
        let gymDay = (0..<7).lazy
            .map { today.adding(days: $0) }
            .first { gymDays.contains($0.weekday) && ChecklistDue(day: $0, time: gymTime).date(in: calendar) > now }
            ?? today.adding(days: 1)
        add(ChecklistDraft(
            title: "Gym: legs and core",
            due: ChecklistDue(day: gymDay, time: gymTime),
            timeFrame: .night,
            repeatRule: .weekly(gymDays)
        ))

        add(ChecklistDraft(title: "Pay rent", notes: "Transfer from checking", due: ChecklistDue(day: today.adding(days: 4)), priority: .high))
        add(ChecklistDraft(title: "Water the plants", due: ChecklistDue(day: today.adding(days: 2)), priority: .low, timeFrame: .morning, repeatRule: .everyDays(3)))
        add(ChecklistDraft(title: "Renew passport", notes: "Get photos taken first", priority: .low))

        let done: [(String, TimeInterval)] = [
            ("Stretch for 10 minutes", -50 * 60),
            ("Reply to Sam about Saturday", -3 * 3600),
            ("Empty the dishwasher", -20 * 3600),
        ]
        let startOfToday = today.start(in: calendar)
        for (index, (title, offset)) in done.enumerated() {
            if let task = add(ChecklistDraft(title: title)) {
                // The newest one stays on today even just after midnight, so Done today shows it.
                let completedAt = index == 0 ? max(now.addingTimeInterval(offset), startOfToday) : now.addingTimeInterval(offset)
                _ = try? list.complete(task.id, now: completedAt, calendar: calendar)
            }
        }
        return list
    }
}
