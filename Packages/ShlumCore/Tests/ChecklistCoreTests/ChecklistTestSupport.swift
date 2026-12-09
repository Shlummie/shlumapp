import Foundation
@testable import ChecklistCore

enum Zones {
    static let honolulu = gregorian("Pacific/Honolulu")
    static let newYork = gregorian("America/New_York")
    static let utc = gregorian("UTC")

    static func gregorian(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}

/// An instant given as wall-clock components in `calendar`'s time zone.
func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0, in calendar: Calendar = Zones.honolulu) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
}

func day(_ year: Int, _ month: Int, _ day: Int) -> ChecklistDay {
    ChecklistDay(year: year, month: month, day: day)
}

func due(_ year: Int, _ month: Int, _ dayOfMonth: Int, _ hour: Int? = nil, _ minute: Int = 0) -> ChecklistDue {
    ChecklistDue(day: day(year, month, dayOfMonth), time: hour.map { ChecklistTime(hour: $0, minute: minute) })
}

/// Formatted times may use a narrow no-break space before AM/PM depending on the ICU version.
func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

let enUS = Locale(identifier: "en_US_POSIX")

/// A checklist holding one task built from `draft`, plus that task's id.
func checklist(with draft: ChecklistDraft, createdAt: Date = at(2026, 10, 1)) throws -> (Checklist, UUID) {
    var list = Checklist()
    let task = try list.add(draft, now: createdAt)
    return (list, task.id)
}
