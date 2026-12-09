import Foundation

public enum ChecklistPriority: String, CaseIterable, Codable, Comparable, Sendable {
    case low
    case normal
    case high

    private var rank: Int {
        switch self {
        case .low: 0
        case .normal: 1
        case .high: 2
        }
    }

    public static func < (lhs: ChecklistPriority, rhs: ChecklistPriority) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// How a task comes back after it is completed or skipped.
public enum ChecklistRepeat: Hashable, Sendable {
    case never
    case daily
    /// On each chosen weekday. Must not be empty.
    case weekly(Set<ChecklistWeekday>)
    /// Every N days from the current due day. N is at least 1.
    case everyDays(Int)

    public var isRepeating: Bool {
        self != .never
    }

    /// The first day after `day` this rule lands on. nil for `.never` or an invalid rule.
    public func nextDay(after day: ChecklistDay) -> ChecklistDay? {
        switch self {
        case .never:
            return nil
        case .daily:
            return day.adding(days: 1)
        case .everyDays(let interval):
            return interval >= 1 ? day.adding(days: interval) : nil
        case .weekly(let weekdays):
            guard !weekdays.isEmpty else { return nil }
            for offset in 1...7 {
                let candidate = day.adding(days: offset)
                if weekdays.contains(candidate.weekday) { return candidate }
            }
            return nil
        }
    }

    /// Days after which the rule's pattern repeats exactly; nil when it does not repeat.
    var cycleLength: Int? {
        switch self {
        case .daily: 1
        case .everyDays(let interval): interval >= 1 ? interval : nil
        case .weekly(let weekdays): weekdays.isEmpty ? nil : 7
        case .never: nil
        }
    }
}

extension ChecklistRepeat: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, weekdays, interval
    }

    private enum Kind: String, Codable {
        case never, daily, weekly, everyDays
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .never:
            self = .never
        case .daily:
            self = .daily
        case .weekly:
            self = .weekly(Set(try container.decode([ChecklistWeekday].self, forKey: .weekdays)))
        case .everyDays:
            self = .everyDays(try container.decode(Int.self, forKey: .interval))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .never:
            try container.encode(Kind.never, forKey: .kind)
        case .daily:
            try container.encode(Kind.daily, forKey: .kind)
        case .weekly(let weekdays):
            try container.encode(Kind.weekly, forKey: .kind)
            try container.encode(weekdays.sorted(), forKey: .weekdays)
        case .everyDays(let interval):
            try container.encode(Kind.everyDays, forKey: .kind)
            try container.encode(interval, forKey: .interval)
        }
    }
}

/// A vague part of the day. Tasks sort in this order: morning, midday, whenever, night.
public enum ChecklistTimeFrame: String, Codable, CaseIterable, Comparable, Sendable {
    case morning
    case midday
    case whenever
    case night

    public var title: String {
        switch self {
        case .morning: "Morning"
        case .midday: "Midday"
        case .whenever: "Whenever"
        case .night: "Night"
        }
    }

    /// The frame a due time suggests: no time is whenever, before 11:00 morning, before 17:00
    /// midday, later night. Used once for tasks saved before frames existed.
    public static func suggested(for due: ChecklistDue?) -> ChecklistTimeFrame {
        guard let time = due?.time else { return .whenever }
        switch time.hour {
        case ..<11: return .morning
        case ..<17: return .midday
        default: return .night
        }
    }

    private var rank: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    public static func < (lhs: ChecklistTimeFrame, rhs: ChecklistTimeFrame) -> Bool {
        lhs.rank < rhs.rank
    }
}

public struct ChecklistTask: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var notes: String
    /// The current occurrence. Required for repeating tasks.
    public var due: ChecklistDue?
    public var priority: ChecklistPriority
    /// The part of the day the task belongs to; sorts before its exact time.
    public var timeFrame: ChecklistTimeFrame
    public var repeatRule: ChecklistRepeat
    /// While in the future, the task reminds at this instant instead of its due.
    public var snoozedUntil: Date?
    /// When false, the task never sends a notification (due, snooze or follow-up).
    public var remindersEnabled: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        due: ChecklistDue? = nil,
        priority: ChecklistPriority = .normal,
        timeFrame: ChecklistTimeFrame = .whenever,
        repeatRule: ChecklistRepeat = .never,
        snoozedUntil: Date? = nil,
        remindersEnabled: Bool = true,
        createdAt: Date,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.due = due
        self.priority = priority
        self.timeFrame = timeFrame
        self.repeatRule = repeatRule
        self.snoozedUntil = snoozedUntil
        self.remindersEnabled = remindersEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, notes, due, priority, timeFrame, repeatRule, snoozedUntil, remindersEnabled, createdAt, updatedAt
    }

    /// Keys added after the first release take defaults: a missing `remindersEnabled` means
    /// reminders are on, and a missing `timeFrame` is suggested from the due time.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        notes = try container.decode(String.self, forKey: .notes)
        let due = try container.decodeIfPresent(ChecklistDue.self, forKey: .due)
        self.due = due
        priority = try container.decode(ChecklistPriority.self, forKey: .priority)
        timeFrame = try container.decodeIfPresent(ChecklistTimeFrame.self, forKey: .timeFrame) ?? .suggested(for: due)
        repeatRule = try container.decode(ChecklistRepeat.self, forKey: .repeatRule)
        snoozedUntil = try container.decodeIfPresent(Date.self, forKey: .snoozedUntil)
        remindersEnabled = try container.decodeIfPresent(Bool.self, forKey: .remindersEnabled) ?? true
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    /// Identifies the current occurrence, so a reminder for an occurrence that has since been
    /// completed, skipped or moved is never applied to the next one.
    public var occurrenceKey: String {
        due?.description ?? "none"
    }

    /// True while a snooze is pending at `now`.
    public func isSnoozed(at now: Date) -> Bool {
        guard let snoozedUntil else { return false }
        return snoozedUntil > now
    }
}

/// The editable fields of a task, as entered in the editor or the quick-add field.
public struct ChecklistDraft: Hashable, Sendable {
    public var title: String
    public var notes: String
    public var due: ChecklistDue?
    public var priority: ChecklistPriority
    public var timeFrame: ChecklistTimeFrame
    public var repeatRule: ChecklistRepeat
    public var remindersEnabled: Bool

    public init(
        title: String,
        notes: String = "",
        due: ChecklistDue? = nil,
        priority: ChecklistPriority = .normal,
        timeFrame: ChecklistTimeFrame = .whenever,
        repeatRule: ChecklistRepeat = .never,
        remindersEnabled: Bool = true
    ) {
        self.title = title
        self.notes = notes
        self.due = due
        self.priority = priority
        self.timeFrame = timeFrame
        self.repeatRule = repeatRule
        self.remindersEnabled = remindersEnabled
    }

    public init(_ task: ChecklistTask) {
        self.init(
            title: task.title,
            notes: task.notes,
            due: task.due,
            priority: task.priority,
            timeFrame: task.timeFrame,
            repeatRule: task.repeatRule,
            remindersEnabled: task.remindersEnabled
        )
    }
}

/// One completed occurrence. History is kept; nothing is wiped at midnight.
public struct ChecklistCompletion: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let taskID: UUID
    public let title: String
    /// The occurrence that was completed.
    public let scheduledDue: ChecklistDue?
    public let completedAt: Date
    /// The task exactly as it was before completing, so uncompleting restores it.
    public let previous: ChecklistTask

    public init(id: UUID = UUID(), completedAt: Date, previous: ChecklistTask) {
        self.id = id
        self.taskID = previous.id
        self.title = previous.title
        self.scheduledDue = previous.due
        self.completedAt = completedAt
        self.previous = previous
    }
}

public struct ChecklistSettings: Codable, Hashable, Sendable {
    /// When date-only tasks remind, and the time "Tomorrow" snoozes to.
    public var reminderTime: ChecklistTime
    /// Master switch: when false, Checklist schedules no notifications at all.
    public var remindersEnabled: Bool
    /// Show completions: today's on the home, recent ones under All tasks.
    public var showCompleted: Bool

    public init(
        reminderTime: ChecklistTime = ChecklistTime(hour: 9, minute: 0),
        remindersEnabled: Bool = true,
        showCompleted: Bool = false
    ) {
        self.reminderTime = reminderTime
        self.remindersEnabled = remindersEnabled
        self.showCompleted = showCompleted
    }

    private enum CodingKeys: String, CodingKey {
        case reminderTime, remindersEnabled, showCompleted
    }

    /// Missing keys take their defaults so older files keep loading. Keys no longer used
    /// (`badgeEnabled`, `followUpsEnabled`) are ignored and dropped on the next save.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ChecklistSettings()
        reminderTime = try container.decodeIfPresent(ChecklistTime.self, forKey: .reminderTime) ?? defaults.reminderTime
        remindersEnabled = try container.decodeIfPresent(Bool.self, forKey: .remindersEnabled) ?? defaults.remindersEnabled
        showCompleted = try container.decodeIfPresent(Bool.self, forKey: .showCompleted) ?? defaults.showCompleted
    }
}

public enum ChecklistError: Error, Equatable, Sendable, LocalizedError {
    case emptyTitle
    case repeatNeedsDate
    case noWeekdays
    case invalidInterval
    case taskNotFound
    case completionNotFound
    case notRepeating
    case snoozeInPast

    public var errorDescription: String? {
        switch self {
        case .emptyTitle: "Give the task a title."
        case .repeatNeedsDate: "A repeating task needs a date."
        case .noWeekdays: "Choose at least one day for a weekly repeat."
        case .invalidInterval: "Repeat every 1 day or more."
        case .taskNotFound: "That task no longer exists."
        case .completionNotFound: "That completed item is no longer in the history."
        case .notRepeating: "Only repeating tasks can skip an occurrence."
        case .snoozeInPast: "Choose a snooze time in the future."
        }
    }
}
