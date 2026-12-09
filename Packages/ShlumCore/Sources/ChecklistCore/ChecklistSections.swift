import Foundation

/// Where an open task appears in the list. Nothing is ever overdue: an unfinished task stays
/// in Today.
public enum ChecklistGroup: String, CaseIterable, Sendable {
    case today
    case upcoming
    case noDate

    public var title: String {
        switch self {
        case .today: "Today"
        case .upcoming: "Upcoming"
        case .noDate: "No date"
        }
    }
}

/// The list as shown: open tasks in groups, each in a fixed order, plus recent completions.
public struct ChecklistSections: Hashable, Sendable {
    public var today: [ChecklistTask] = []
    public var upcoming: [ChecklistTask] = []
    public var noDate: [ChecklistTask] = []
    /// Completions to show, newest first. Empty unless `ChecklistSettings.showCompleted` is on.
    public var done: [ChecklistCompletion] = []

    public init() {}

    public func tasks(in group: ChecklistGroup) -> [ChecklistTask] {
        switch group {
        case .today: today
        case .upcoming: upcoming
        case .noDate: noDate
        }
    }

    public var openCount: Int {
        today.count + upcoming.count + noDate.count
    }

    public var isEmpty: Bool {
        openCount == 0 && done.isEmpty
    }
}

extension Checklist {
    /// The group `task` belongs to at `now`. A pending snooze places the task on its snooze day;
    /// otherwise a task due today or on an earlier day is in Today (a timed task stays there
    /// after its time, until it is done), and a task due on a later day is Upcoming.
    public static func group(of task: ChecklistTask, now: Date, calendar: Calendar) -> ChecklistGroup {
        let today = ChecklistDay(now, calendar: calendar)
        if let snoozedUntil = task.snoozedUntil, snoozedUntil > now {
            return ChecklistDay(snoozedUntil, calendar: calendar) == today ? .today : .upcoming
        }
        guard let due = task.due else { return .noDate }
        return due.day <= today ? .today : .upcoming
    }

    /// The instant a task sorts by: its pending snooze, its due time, or the start of its due day.
    public static func sortDate(of task: ChecklistTask, now: Date, calendar: Calendar) -> Date? {
        if let snoozedUntil = task.snoozedUntil, snoozedUntil > now {
            return snoozedUntil
        }
        return task.due?.date(in: calendar)
    }

    /// Groups open tasks and lists recent completions (only when `settings.showCompleted` is
    /// on). Today sorts by time frame, then by the sort date (snooze, due time or start of the
    /// due day); Upcoming by day first, then time frame and sort date; No date by time frame.
    /// Ties go to priority (high first), then title, then id, so the order is fully
    /// deterministic. `query` filters titles and notes, ignoring case and diacritics.
    public func sections(now: Date, calendar: Calendar, matching query: String = "", doneLimit: Int = 20) -> ChecklistSections {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var keyed: [(task: ChecklistTask, group: ChecklistGroup, rank: Int, day: ChecklistDay?, date: Date?)] = []
        for task in tasks where Self.matches(needle, title: task.title, notes: task.notes) {
            let group = Self.group(of: task, now: now, calendar: calendar)
            let date = Self.sortDate(of: task, now: now, calendar: calendar)
            // Only Upcoming spans several days, so only it sorts by day before the time frame.
            let day = group == .upcoming ? date.map { ChecklistDay($0, calendar: calendar) } : nil
            keyed.append((task, group, ChecklistGroup.allCases.firstIndex(of: group) ?? 0, day, date))
        }
        keyed.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if let l = lhs.day, let r = rhs.day, l != r { return l < r }
            if lhs.task.timeFrame != rhs.task.timeFrame { return lhs.task.timeFrame < rhs.task.timeFrame }
            switch (lhs.date, rhs.date) {
            case let (l?, r?) where l != r: return l < r
            case (.some, .none): return true
            case (.none, .some): return false
            default: break
            }
            if lhs.task.priority != rhs.task.priority { return lhs.task.priority > rhs.task.priority }
            let titleOrder = lhs.task.title.compare(rhs.task.title, options: [.caseInsensitive, .diacriticInsensitive])
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            if lhs.task.title != rhs.task.title { return lhs.task.title < rhs.task.title }
            return lhs.task.id.uuidString < rhs.task.id.uuidString
        }
        var result = ChecklistSections()
        for entry in keyed {
            switch entry.group {
            case .today: result.today.append(entry.task)
            case .upcoming: result.upcoming.append(entry.task)
            case .noDate: result.noDate.append(entry.task)
            }
        }
        if settings.showCompleted {
            result.done = Array(history.lazy.filter { Self.matches(needle, title: $0.title, notes: $0.previous.notes) }.prefix(max(0, doneLimit)))
        }
        return result
    }

    /// The Checklist home: today's open tasks (ordered as in `sections`) and, when
    /// `settings.showCompleted` is on, today's completions, newest first. Upcoming and undated
    /// tasks are left out.
    public func todaySections(now: Date, calendar: Calendar) -> ChecklistSections {
        var result = sections(now: now, calendar: calendar, doneLimit: 0)
        result.upcoming = []
        result.noDate = []
        if settings.showCompleted {
            result.done = completions(on: ChecklistDay(now, calendar: calendar), calendar: calendar)
        }
        return result
    }

    /// Completions made on `day` in `calendar`'s time zone, newest first, whether or not
    /// completed tasks are shown.
    public func completions(on day: ChecklistDay, calendar: Calendar) -> [ChecklistCompletion] {
        history.filter { ChecklistDay($0.completedAt, calendar: calendar) == day }
    }

    public func todayCount(now: Date, calendar: Calendar) -> Int {
        tasks.reduce(0) { $0 + (Self.group(of: $1, now: now, calendar: calendar) == .today ? 1 : 0) }
    }

    /// One line for the folder icon: "2 left today", "All done today" or "Nothing today".
    public func glance(now: Date, calendar: Calendar) -> String {
        let left = todayCount(now: now, calendar: calendar)
        if left > 0 { return "\(left) left today" }
        let today = ChecklistDay(now, calendar: calendar)
        if history.contains(where: { ChecklistDay($0.completedAt, calendar: calendar) == today }) {
            return "All done today"
        }
        return "Nothing today"
    }

    private static func matches(_ needle: String, title: String, notes: String) -> Bool {
        guard !needle.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return title.range(of: needle, options: options) != nil || notes.range(of: needle, options: options) != nil
    }
}
