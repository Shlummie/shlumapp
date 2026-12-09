import Foundation

/// A calendar day (Gregorian year, month, day) with no time zone attached.
///
/// Due dates are stored as civil values ("October 28, 8:00") rather than absolute instants, so a
/// daily 8:00 task stays at 8:00 local time across daylight-saving changes and time zone moves.
/// Day arithmetic uses a proleptic Gregorian day count and never depends on a time zone.
/// Converting to and from `Date` takes the caller's calendar, which must be Gregorian.
public struct ChecklistDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Creates a day, normalizing out-of-range values (February 30 becomes March 2).
    public init(year: Int, month: Int, day: Int) {
        self.init(dayNumber: Self.dayNumber(year: year, month: month, day: day))
    }

    /// The day `date` falls on in `calendar`'s time zone.
    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Days since 1970-01-01.
    public init(dayNumber: Int) {
        let z = dayNumber + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let day = doy - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        self.year = yoe + era * 400 + (month <= 2 ? 1 : 0)
        self.month = month
        self.day = day
    }

    /// Days since 1970-01-01.
    public var dayNumber: Int {
        Self.dayNumber(year: year, month: month, day: day)
    }

    public var weekday: ChecklistWeekday {
        // 1970-01-01 was a Thursday (weekday 5 with Sunday = 1).
        let index = ((dayNumber % 7) + 7 + 4) % 7
        return ChecklistWeekday(rawValue: index + 1) ?? .sunday
    }

    public func adding(days: Int) -> ChecklistDay {
        ChecklistDay(dayNumber: dayNumber + days)
    }

    public func days(until other: ChecklistDay) -> Int {
        other.dayNumber - dayNumber
    }

    /// The first instant of this day in `calendar`'s time zone.
    public func start(in calendar: Calendar) -> Date {
        let midnight = calendar.date(from: DateComponents(year: year, month: month, day: day))
            ?? Date(timeIntervalSince1970: TimeInterval(dayNumber) * 86_400)
        return calendar.startOfDay(for: midnight)
    }

    /// This day at `time` in `calendar`'s time zone. A time skipped by a daylight-saving jump
    /// resolves to the first real instant after the gap.
    public func date(at time: ChecklistTime, in calendar: Calendar) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        if let date = calendar.date(from: parts), ChecklistDay(date, calendar: calendar) == self {
            return date
        }
        let start = start(in: calendar)
        return calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: start, matchingPolicy: .nextTime)
            ?? start.addingTimeInterval(TimeInterval(time.hour * 3600 + time.minute * 60))
    }

    /// `yyyy-MM-dd`.
    public var description: String {
        "\(Self.pad(year, 4))-\(Self.pad(month, 2))-\(Self.pad(day, 2))"
    }

    /// Parses `yyyy-MM-dd`, rejecting impossible dates.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        let parsed = ChecklistDay(year: year, month: month, day: day)
        guard parsed.year == year, parsed.month == month, parsed.day == day else { return nil }
        self = parsed
    }

    public static func < (lhs: ChecklistDay, rhs: ChecklistDay) -> Bool {
        lhs.dayNumber < rhs.dayNumber
    }

    private static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        // Normalize the month first so values like month 13 roll into the next year.
        let monthIndex = month - 1
        let y0 = year + (monthIndex >= 0 ? monthIndex / 12 : (monthIndex - 11) / 12)
        let m0 = ((monthIndex % 12) + 12) % 12 + 1
        let y = m0 <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m0 + 9) % 12
        let doy = (153 * mp + 2) / 5
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        // `day` is added last so out-of-range days roll over naturally.
        return era * 146_097 + doe - 719_468 + day - 1
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let digits = String(abs(value))
        let padded = String(repeating: "0", count: max(0, width - digits.count)) + digits
        return value < 0 ? "-" + padded : padded
    }
}

extension ChecklistDay: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = ChecklistDay(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid day \"\(text)\"")
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// A wall-clock time of day, minute precision.
public struct ChecklistTime: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let hour: Int
    public let minute: Int

    /// Clamps to 00:00...23:59.
    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    /// The time of day of `date` in `calendar`'s time zone.
    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    public var minutesSinceMidnight: Int { hour * 60 + minute }

    /// `HH:mm`.
    public var description: String {
        (hour < 10 ? "0" : "") + "\(hour):" + (minute < 10 ? "0" : "") + "\(minute)"
    }

    public init?(_ text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        self.init(hour: hour, minute: minute)
    }

    public static func < (lhs: ChecklistTime, rhs: ChecklistTime) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }
}

extension ChecklistTime: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let time = ChecklistTime(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid time \"\(text)\"")
        }
        self = time
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// When a task is due: a day, and optionally a time on that day. Date-only tasks are due all day.
public struct ChecklistDue: Hashable, Sendable, Codable, CustomStringConvertible {
    public var day: ChecklistDay
    public var time: ChecklistTime?

    public init(day: ChecklistDay, time: ChecklistTime? = nil) {
        self.day = day
        self.time = time
    }

    /// The due instant: the set time, or the start of the day for date-only tasks.
    public func date(in calendar: Calendar) -> Date {
        if let time {
            return day.date(at: time, in: calendar)
        }
        return day.start(in: calendar)
    }

    /// The instant a reminder for this due fires: the set time, or `defaultTime` on the due day.
    public func reminderDate(defaultTime: ChecklistTime, in calendar: Calendar) -> Date {
        day.date(at: time ?? defaultTime, in: calendar)
    }

    /// `yyyy-MM-dd` or `yyyy-MM-ddTHH:mm`. Stable; used to tie notifications to one occurrence.
    public var description: String {
        guard let time else { return day.description }
        return "\(day)T\(time)"
    }
}

/// Weekdays numbered like `Calendar` (Sunday = 1 ... Saturday = 7).
public enum ChecklistWeekday: Int, CaseIterable, Codable, Comparable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// All weekdays starting from `firstWeekday` (a `Calendar.firstWeekday` value).
    public static func ordered(startingAt firstWeekday: Int) -> [ChecklistWeekday] {
        let start = min(max(firstWeekday, 1), 7) - 1
        return (0..<7).compactMap { ChecklistWeekday(rawValue: (start + $0) % 7 + 1) }
    }

    public static func < (lhs: ChecklistWeekday, rhs: ChecklistWeekday) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
