import ChecklistCore
import Foundation

/// Short display strings for rows and the editor.
enum ChecklistFormat {
    /// "Today", "Tomorrow", "Yesterday", a weekday within the coming week, or a date.
    static func dayText(_ day: ChecklistDay, now: Date, calendar: Calendar) -> String {
        let today = ChecklistDay(now, calendar: calendar)
        let offset = today.days(until: day)
        let date = day.date(at: ChecklistTime(hour: 12, minute: 0), in: calendar)
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default:
            if day.year == today.year {
                return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            }
            return date.formatted(.dateTime.month(.abbreviated).day().year())
        }
    }

    static func timeText(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// When a task is due, or until when it is snoozed.
    static func whenText(for task: ChecklistTask, now: Date, calendar: Calendar) -> String? {
        if let snoozedUntil = task.snoozedUntil, snoozedUntil > now {
            let day = ChecklistDay(snoozedUntil, calendar: calendar)
            let dayPart = day == ChecklistDay(now, calendar: calendar) ? "" : "\(dayText(day, now: now, calendar: calendar)), "
            return "Snoozed until \(dayPart)\(timeText(snoozedUntil))"
        }
        guard let due = task.due else { return nil }
        let dayPart = dayText(due.day, now: now, calendar: calendar)
        guard due.time != nil else { return dayPart }
        return "\(dayPart), \(timeText(due.date(in: calendar)))"
    }

    static func repeatText(_ rule: ChecklistRepeat, calendar: Calendar) -> String? {
        switch rule {
        case .never:
            return nil
        case .daily:
            return "Daily"
        case .everyDays(let interval):
            return interval == 1 ? "Daily" : "Every \(interval) days"
        case .weekly(let weekdays):
            let workweek: Set<ChecklistWeekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
            if weekdays.count == 7 { return "Every day" }
            if weekdays == workweek { return "Weekdays" }
            if weekdays == [.saturday, .sunday] { return "Weekends" }
            let symbols = calendar.shortWeekdaySymbols
            return ChecklistWeekday.ordered(startingAt: calendar.firstWeekday)
                .filter(weekdays.contains)
                .map { symbols[$0.rawValue - 1] }
                .formatted(.list(type: .and, width: .narrow))
        }
    }

    /// The line under a task's title: its time frame (unless whenever), when, and how it repeats.
    static func detailText(for task: ChecklistTask, now: Date, calendar: Calendar) -> String? {
        let frame = task.timeFrame == .whenever ? nil : task.timeFrame.title
        let parts = [frame, whenText(for: task, now: now, calendar: calendar), repeatText(task.repeatRule, calendar: calendar)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Done 3:12 PM" today, otherwise with the day.
    static func completedText(_ date: Date, now: Date, calendar: Calendar) -> String {
        let day = ChecklistDay(date, calendar: calendar)
        if day == ChecklistDay(now, calendar: calendar) {
            return "Done \(timeText(date))"
        }
        return "Done \(dayText(day, now: now, calendar: calendar)), \(timeText(date))"
    }

    static func priorityTitle(_ priority: ChecklistPriority) -> String {
        switch priority {
        case .low: "Low"
        case .normal: "Normal"
        case .high: "High"
        }
    }
}
