import Foundation

/// Everything the Checklist tool stores: open tasks, completion history and settings.
///
/// All operations take `now` and a Gregorian `calendar` (whose time zone decides what "today"
/// means), so behavior is deterministic and testable. It is a checklist for each day: nothing is
/// ever overdue. Completing a one-off task removes it from `tasks` and keeps a full snapshot in
/// `history`; an unfinished one-off carries over into Today. Completing a repeating task moves it
/// to its next occurrence, and `rollForward` starts each day fresh by moving repeating tasks left
/// on an earlier day to today's occurrence.
public struct Checklist: Hashable, Sendable {
    public static let schemaVersion = 1
    public static let historyLimit = 1000

    public private(set) var tasks: [ChecklistTask]
    /// Newest first, at most `historyLimit` records.
    public private(set) var history: [ChecklistCompletion]
    public var settings: ChecklistSettings

    public init(tasks: [ChecklistTask] = [], history: [ChecklistCompletion] = [], settings: ChecklistSettings = ChecklistSettings()) {
        self.tasks = tasks
        self.history = []
        self.settings = settings
        for record in history {
            insertHistory(record)
        }
    }

    public func task(_ id: UUID) -> ChecklistTask? {
        tasks.first { $0.id == id }
    }

    // MARK: Editing

    @discardableResult
    public mutating func add(_ draft: ChecklistDraft, id: UUID = UUID(), now: Date) throws -> ChecklistTask {
        let clean = try Self.validated(draft)
        let task = ChecklistTask(
            id: id,
            title: clean.title,
            notes: clean.notes,
            due: clean.due,
            priority: clean.priority,
            timeFrame: clean.timeFrame,
            repeatRule: clean.repeatRule,
            remindersEnabled: clean.remindersEnabled,
            createdAt: now
        )
        tasks.append(task)
        return task
    }

    /// Replaces the editable fields. Changing the due or the repeat clears a pending snooze.
    @discardableResult
    public mutating func update(_ id: UUID, with draft: ChecklistDraft, now: Date) throws -> ChecklistTask {
        let index = try indexOfTask(id)
        let clean = try Self.validated(draft)
        var task = tasks[index]
        if task.due != clean.due || task.repeatRule != clean.repeatRule {
            task.snoozedUntil = nil
        }
        task.title = clean.title
        task.notes = clean.notes
        task.due = clean.due
        task.priority = clean.priority
        task.timeFrame = clean.timeFrame
        task.repeatRule = clean.repeatRule
        task.remindersEnabled = clean.remindersEnabled
        task.updatedAt = now
        tasks[index] = task
        return task
    }

    /// Removes the task. Its completion history stays.
    @discardableResult
    public mutating func delete(_ id: UUID) throws -> ChecklistTask {
        tasks.remove(at: try indexOfTask(id))
    }

    // MARK: Completing

    /// Logs the current occurrence in history. A repeating task moves to its next occurrence that
    /// has not already passed at `now`; a one-off task leaves the open list.
    @discardableResult
    public mutating func complete(_ id: UUID, now: Date, calendar: Calendar) throws -> ChecklistCompletion {
        let index = try indexOfTask(id)
        let previous = tasks[index]
        let record = ChecklistCompletion(completedAt: now, previous: previous)
        if previous.repeatRule.isRepeating, let due = previous.due,
           let next = Self.nextOccurrence(after: due, rule: previous.repeatRule, now: now, calendar: calendar) {
            tasks[index].due = next
            tasks[index].snoozedUntil = nil
            tasks[index].updatedAt = now
        } else {
            tasks.remove(at: index)
        }
        insertHistory(record)
        return record
    }

    /// Undoes one completion: puts the task back exactly as it was before (its due and snooze),
    /// and removes that history record. Only the task with the record's id is touched.
    @discardableResult
    public mutating func uncomplete(_ completionID: UUID, now: Date) throws -> ChecklistTask {
        guard let recordIndex = history.firstIndex(where: { $0.id == completionID }) else {
            throw ChecklistError.completionNotFound
        }
        let record = history.remove(at: recordIndex)
        if let index = tasks.firstIndex(where: { $0.id == record.taskID }) {
            tasks[index].due = record.previous.due
            tasks[index].snoozedUntil = record.previous.snoozedUntil
            tasks[index].updatedAt = now
            return tasks[index]
        }
        var restored = record.previous
        restored.updatedAt = now
        tasks.append(restored)
        return restored
    }

    /// Moves a repeating task past its current occurrence without logging a completion.
    @discardableResult
    public mutating func skip(_ id: UUID, now: Date, calendar: Calendar) throws -> ChecklistTask {
        let index = try indexOfTask(id)
        let task = tasks[index]
        guard task.repeatRule.isRepeating, let due = task.due,
              let next = Self.nextOccurrence(after: due, rule: task.repeatRule, now: now, calendar: calendar)
        else { throw ChecklistError.notRepeating }
        tasks[index].due = next
        tasks[index].snoozedUntil = nil
        tasks[index].updatedAt = now
        return tasks[index]
    }

    // MARK: Snoozing

    @discardableResult
    public mutating func snooze(_ id: UUID, until date: Date, now: Date) throws -> ChecklistTask {
        let index = try indexOfTask(id)
        guard date > now else { throw ChecklistError.snoozeInPast }
        tasks[index].snoozedUntil = date
        tasks[index].updatedAt = now
        return tasks[index]
    }

    @discardableResult
    public mutating func snooze(_ id: UUID, for option: ChecklistSnooze, now: Date, calendar: Calendar) throws -> ChecklistTask {
        try snooze(id, until: option.date(from: now, calendar: calendar, reminderTime: settings.reminderTime), now: now)
    }

    @discardableResult
    public mutating func clearSnooze(_ id: UUID, now: Date) throws -> ChecklistTask {
        let index = try indexOfTask(id)
        tasks[index].snoozedUntil = nil
        tasks[index].updatedAt = now
        return tasks[index]
    }

    // MARK: Days

    /// Starts the day fresh: every repeating task whose due day is before today moves, without
    /// a completion record, to its first occurrence on or after today (same time of day). A snooze
    /// that has already ended is cleared; a pending one stays. One-off tasks are untouched.
    /// Returns true when something changed.
    @discardableResult
    public mutating func rollForward(now: Date, calendar: Calendar) -> Bool {
        let today = ChecklistDay(now, calendar: calendar)
        var changed = false
        for index in tasks.indices {
            let task = tasks[index]
            guard task.repeatRule.isRepeating, let due = task.due, due.day < today,
                  let day = Self.firstDay(onOrAfter: today, after: due.day, rule: task.repeatRule)
            else { continue }
            tasks[index].due = ChecklistDue(day: day, time: due.time)
            if let snoozedUntil = task.snoozedUntil, snoozedUntil <= now {
                tasks[index].snoozedUntil = nil
            }
            tasks[index].updatedAt = now
            changed = true
        }
        return changed
    }

    // MARK: Rules

    /// The first occurrence after `due` under `rule` that has not passed at `now`: on or after
    /// today, and for a timed occurrence today, after `now`. nil when the rule does not repeat.
    public static func nextOccurrence(after due: ChecklistDue, rule: ChecklistRepeat, now: Date, calendar: Calendar) -> ChecklistDue? {
        guard var day = firstDay(onOrAfter: ChecklistDay(now, calendar: calendar), after: due.day, rule: rule) else { return nil }
        if let time = due.time, day.date(at: time, in: calendar) <= now {
            guard let next = rule.nextDay(after: day) else { return nil }
            day = next
        }
        return ChecklistDue(day: day, time: due.time)
    }

    /// The first day after `day` that `rule` lands on and that is not before `today`.
    static func firstDay(onOrAfter today: ChecklistDay, after day: ChecklistDay, rule: ChecklistRepeat) -> ChecklistDay? {
        guard var candidate = rule.nextDay(after: day) else { return nil }
        // Jump whole cycles toward today so long-unopened tasks stay cheap. `candidate` is an
        // occurrence, and every rule repeats exactly after its cycle length.
        if let cycle = rule.cycleLength, candidate < today {
            candidate = candidate.adding(days: candidate.days(until: today) / cycle * cycle)
        }
        var guardCount = 0
        while candidate < today {
            guard let next = rule.nextDay(after: candidate), guardCount < 10_000 else { return nil }
            candidate = next
            guardCount += 1
        }
        return candidate
    }

    static func validated(_ draft: ChecklistDraft) throws -> ChecklistDraft {
        var clean = draft
        clean.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.title.isEmpty else { throw ChecklistError.emptyTitle }
        switch clean.repeatRule {
        case .never, .daily:
            break
        case .weekly(let weekdays):
            guard !weekdays.isEmpty else { throw ChecklistError.noWeekdays }
        case .everyDays(let interval):
            guard interval >= 1 else { throw ChecklistError.invalidInterval }
        }
        if clean.repeatRule.isRepeating, clean.due == nil {
            throw ChecklistError.repeatNeedsDate
        }
        return clean
    }

    private func indexOfTask(_ id: UUID) throws -> Int {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            throw ChecklistError.taskNotFound
        }
        return index
    }

    /// Keeps history newest first and trims the oldest records past the limit.
    private mutating func insertHistory(_ record: ChecklistCompletion) {
        let index = history.firstIndex { $0.completedAt < record.completedAt } ?? history.endIndex
        history.insert(record, at: index)
        if history.count > Self.historyLimit {
            history.removeLast(history.count - Self.historyLimit)
        }
    }
}

/// Snooze choices offered by the list, the notification and the custom picker.
public enum ChecklistSnooze: Hashable, Sendable {
    case tenMinutes
    case oneHour
    /// Tomorrow at the default reminder time.
    case tomorrow
    case until(Date)

    public func date(from now: Date, calendar: Calendar, reminderTime: ChecklistTime) -> Date {
        switch self {
        case .tenMinutes:
            now.addingTimeInterval(10 * 60)
        case .oneHour:
            now.addingTimeInterval(60 * 60)
        case .tomorrow:
            ChecklistDay(now, calendar: calendar).adding(days: 1).date(at: reminderTime, in: calendar)
        case .until(let date):
            date
        }
    }
}

extension Checklist: Codable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, tasks, history, settings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .schemaVersion)
        guard version <= Self.schemaVersion else {
            throw ChecklistStoreError.newerVersion(found: version, supported: Self.schemaVersion)
        }
        self.init(
            tasks: try container.decode([ChecklistTask].self, forKey: .tasks),
            history: try container.decodeIfPresent([ChecklistCompletion].self, forKey: .history) ?? [],
            settings: try container.decodeIfPresent(ChecklistSettings.self, forKey: .settings) ?? ChecklistSettings()
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.schemaVersion, forKey: .schemaVersion)
        try container.encode(tasks, forKey: .tasks)
        try container.encode(history, forKey: .history)
        try container.encode(settings, forKey: .settings)
    }
}
