import Foundation

/// Identifiers shared by the reminder plan and the app's notification code.
public enum ChecklistReminderIDs {
    /// Every Checklist notification request identifier starts with this.
    public static let requestPrefix = "checklist."
    public static let category = "checklist.reminder"
    /// `userInfo` key holding the task's UUID string.
    public static let taskKey = "checklist.task"
    /// `userInfo` key holding the occurrence key (`ChecklistDue.description`) the reminder is for.
    public static let occurrenceKey = "checklist.occurrence"
}

/// The buttons on a Checklist reminder.
public enum ChecklistReminderAction: String, CaseIterable, Sendable {
    case done = "checklist.done"
    case snooze10 = "checklist.snooze10"
    case snooze60 = "checklist.snooze60"

    public var title: String {
        switch self {
        case .done: "Done"
        case .snooze10: "Snooze 10 min"
        case .snooze60: "Snooze 1 hour"
        }
    }
}

/// One local notification to schedule.
public struct ChecklistReminder: Hashable, Sendable {
    public enum Kind: String, Sendable {
        /// At an occurrence's due time (or the default reminder time for date-only tasks).
        case due
        /// At the end of a snooze.
        case snoozed
    }

    public let id: String
    public let taskID: UUID
    /// The occurrence this reminder is for: today's, or a later one of a repeating task.
    public let occurrenceKey: String
    public let kind: Kind
    public let fireDate: Date
    public let title: String
    public let body: String
}

extension Checklist {
    /// iOS keeps at most 64 pending requests per app; leave room for the other tools.
    public static let reminderLimit = 60
    /// Days the plan covers, starting today, so a repeating task keeps reminding even when the
    /// app is not opened. The plan is rebuilt every time the app becomes active.
    public static let reminderDays = 3

    /// The notifications to have pending at `now`, soonest first, at most `limit`.
    ///
    /// Each open task with a due reminds at its due time (date-only: `settings.reminderTime`).
    /// A repeating task also reminds for its following occurrences that fall before
    /// `reminderDays` days from today. A pending snooze reminds at its end. Only fire times after
    /// `now` are planned.
    ///
    /// Empty when `settings.remindersEnabled` is off; tasks with `remindersEnabled` off are skipped.
    public func reminderPlan(
        now: Date,
        calendar: Calendar,
        locale: Locale = .current,
        limit: Int = Checklist.reminderLimit
    ) -> [ChecklistReminder] {
        guard settings.remindersEnabled else { return [] }
        let text = ReminderText(calendar: calendar, locale: locale)
        let today = ChecklistDay(now, calendar: calendar)
        let end = today.adding(days: Self.reminderDays)
        var drafts: [(task: ChecklistTask, occurrence: ChecklistDue?, kind: ChecklistReminder.Kind, fire: Date, index: Int)] = []

        for task in tasks where task.remindersEnabled {
            let snooze = task.snoozedUntil.flatMap { $0 > now ? $0 : nil }
            if let snooze {
                drafts.append((task, task.due, .snoozed, snooze, 0))
            }
            guard let due = task.due else { continue }
            // A repeating task left on an earlier day reminds for the occurrences it rolls to.
            var day = due.day
            if task.repeatRule.isRepeating, day < today {
                guard let rolled = Self.firstDay(onOrAfter: today, after: day, rule: task.repeatRule) else { continue }
                day = rolled
            }
            // The current occurrence always reminds, however far ahead; following occurrences
            // of a repeating task only within the window.
            var index = 0
            while index == 0 || day < end {
                let occurrence = ChecklistDue(day: day, time: due.time)
                let fire = occurrence.reminderDate(defaultTime: settings.reminderTime, in: calendar)
                // The current occurrence's own reminder is dropped when a later snooze replaces it.
                if fire > now, index > 0 || snooze.map({ fire > $0 }) ?? true {
                    drafts.append((task, occurrence, .due, fire, index))
                }
                guard task.repeatRule.isRepeating, let next = task.repeatRule.nextDay(after: day) else { break }
                day = next
                index += 1
            }
        }

        drafts.sort { lhs, rhs in
            if lhs.fire != rhs.fire { return lhs.fire < rhs.fire }
            if lhs.task.priority != rhs.task.priority { return lhs.task.priority > rhs.task.priority }
            return Self.requestID(lhs.task.id, lhs.kind, lhs.index) < Self.requestID(rhs.task.id, rhs.kind, rhs.index)
        }

        return drafts.prefix(max(0, limit)).map { draft in
            ChecklistReminder(
                id: Self.requestID(draft.task.id, draft.kind, draft.index),
                taskID: draft.task.id,
                occurrenceKey: draft.occurrence?.description ?? draft.task.occurrenceKey,
                kind: draft.kind,
                fireDate: draft.fire,
                title: draft.task.title,
                body: text.body(for: draft.task, occurrence: draft.occurrence, kind: draft.kind, fire: draft.fire)
            )
        }
    }

    /// Applies a notification button. First rolls repeating tasks forward to today (that part
    /// always applies), then acts only when the reminder's occurrence is the task's current one.
    /// Returns false, applying no action, when the task is gone or the occurrence is not current
    /// (a stale notification must never complete or snooze another occurrence).
    @discardableResult
    public mutating func apply(
        _ action: ChecklistReminderAction,
        taskID: UUID,
        occurrenceKey: String?,
        now: Date,
        calendar: Calendar
    ) throws -> Bool {
        rollForward(now: now, calendar: calendar)
        guard let task = task(taskID) else { return false }
        if let occurrenceKey, occurrenceKey != task.occurrenceKey { return false }
        switch action {
        case .done:
            try complete(taskID, now: now, calendar: calendar)
        case .snooze10:
            try snooze(taskID, for: .tenMinutes, now: now, calendar: calendar)
        case .snooze60:
            try snooze(taskID, for: .oneHour, now: now, calendar: calendar)
        }
        return true
    }

    /// True when a delivered notification for `taskID` and `occurrenceKey` still describes an
    /// open occurrence. Delivered notifications that are no longer current can be removed.
    public func isCurrentOccurrence(taskID: UUID, occurrenceKey: String) -> Bool {
        task(taskID)?.occurrenceKey == occurrenceKey
    }

    static func requestID(_ taskID: UUID, _ kind: ChecklistReminder.Kind, _ index: Int) -> String {
        switch kind {
        case .due: "\(ChecklistReminderIDs.requestPrefix)\(taskID.uuidString).due.\(index)"
        case .snoozed: "\(ChecklistReminderIDs.requestPrefix)\(taskID.uuidString).snoozed"
        }
    }
}

private struct ReminderText {
    let calendar: Calendar
    private let time: DateFormatter
    private let day: DateFormatter

    init(calendar: Calendar, locale: Locale) {
        self.calendar = calendar
        time = DateFormatter()
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.locale = locale
        time.dateStyle = .none
        time.timeStyle = .short
        day = DateFormatter()
        day.calendar = calendar
        day.timeZone = calendar.timeZone
        day.locale = locale
        day.setLocalizedDateFormatFromTemplate("EEEMMMd")
    }

    func body(for task: ChecklistTask, occurrence: ChecklistDue?, kind: ChecklistReminder.Kind, fire: Date) -> String {
        var line: String
        switch kind {
        case .due:
            if let occurrence, occurrence.time != nil {
                line = "Due at \(time.string(from: occurrence.date(in: calendar)))"
            } else {
                line = "Due today"
            }
        case .snoozed:
            line = "Snoozed reminder"
            if let occurrence, ChecklistDay(fire, calendar: calendar) != occurrence.day || occurrence.time != nil {
                line += ", due \(describe(occurrence, relativeTo: fire))"
            }
        }
        let note = task.notes.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return note.isEmpty ? line : "\(line)\n\(note)"
    }

    private func describe(_ due: ChecklistDue, relativeTo fire: Date) -> String {
        let fireDay = ChecklistDay(fire, calendar: calendar)
        let dayText: String
        switch fireDay.days(until: due.day) {
        case 0: dayText = "today"
        case -1: dayText = "yesterday"
        case 1: dayText = "tomorrow"
        default: dayText = day.string(from: due.day.date(at: ChecklistTime(hour: 12, minute: 0), in: calendar))
        }
        guard due.time != nil else { return dayText }
        return "\(dayText) at \(time.string(from: due.date(in: calendar)))"
    }
}
