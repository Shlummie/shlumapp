import Foundation

/// A calendar date without a time, like .NET's `DateOnly`. Proleptic Gregorian calendar.
public struct DateOnly: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Creates a date. Out-of-range parts are a programming error; use `init?(iso:)` for untrusted text.
    public init(year: Int, month: Int, day: Int) {
        precondition(DateOnly.isValid(year: year, month: month, day: day), "Invalid date \(year)-\(month)-\(day).")
        self.year = year
        self.month = month
        self.day = day
    }

    /// The date `dayNumber` days after 0001-01-01 (the .NET `DayNumber`).
    public init(dayNumber: Int) {
        // Civil-from-days (Howard Hinnant), shifted from 1970-01-01 to 0001-01-01.
        let z = dayNumber - 719_162 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        year = yoe + era * 400 + (m <= 2 ? 1 : 0)
        month = m
        day = d
    }

    /// Days since 0001-01-01.
    public var dayNumber: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468 + 719_162
    }

    /// 0 = Sunday ... 6 = Saturday, like .NET `DayOfWeek`.
    public var dayOfWeek: Int { (dayNumber + 1) % 7 }

    public func addingDays(_ days: Int) -> DateOnly { DateOnly(dayNumber: dayNumber + days) }

    /// "yyyy-MM-dd".
    public var iso: String {
        pad(year, 4) + "-" + pad(month, 2) + "-" + pad(day, 2)
    }

    /// Parses exactly "yyyy-MM-dd".
    public init?(iso text: String) {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count == 10, scalars[4] == "-", scalars[7] == "-",
              let y = DateOnly.number(scalars[0..<4]),
              let m = DateOnly.number(scalars[5..<7]),
              let d = DateOnly.number(scalars[8..<10]),
              DateOnly.isValid(year: y, month: m, day: d)
        else {
            return nil
        }

        self.init(year: y, month: m, day: d)
    }

    /// The local calendar date of `date`.
    public static func local(_ date: Date, calendar: Calendar = .current) -> DateOnly {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return DateOnly(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public var description: String { iso }

    public static func < (lhs: DateOnly, rhs: DateOnly) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    static func isValid(year: Int, month: Int, day: Int) -> Bool {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1 else {
            return false
        }

        return day <= daysIn(year: year, month: month)
    }

    static func daysIn(year: Int, month: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    static func number(_ scalars: ArraySlice<Unicode.Scalar>) -> Int? {
        var value = 0
        for scalar in scalars {
            guard scalar.isASCII, ("0"..."9").contains(scalar) else {
                return nil
            }

            value = value * 10 + Int(scalar.value - 48)
        }

        return value
    }
}

extension DateOnly: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let date = DateOnly(iso: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected yyyy-MM-dd.")
        }

        self = date
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }
}

/// A time of day, like .NET's `TimeOnly`, to whole seconds.
public struct TimeOnly: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let hour: Int
    public let minute: Int
    public let second: Int

    public init(hour: Int, minute: Int, second: Int = 0) {
        precondition((0..<24).contains(hour) && (0..<60).contains(minute) && (0..<60).contains(second), "Invalid time.")
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    /// "HH:mm:ss", the .NET JSON form.
    public var text: String { pad(hour, 2) + ":" + pad(minute, 2) + ":" + pad(second, 2) }

    /// Reads "HH:mm", "HH:mm:ss", or "HH:mm:ss.fffffff" (the fraction is dropped).
    public init?(text: String) {
        let main = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard let head = main.first else {
            return nil
        }

        if main.count == 2, main[1].isEmpty || !main[1].unicodeScalars.allSatisfy({ $0.isASCII && ("0"..."9").contains($0) }) {
            return nil
        }

        let parts = head.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else {
            return nil
        }

        var values: [Int] = []
        for part in parts {
            guard part.count == 2, let value = DateOnly.number(ArraySlice(part.unicodeScalars)) else {
                return nil
            }

            values.append(value)
        }

        let second = values.count == 3 ? values[2] : 0
        guard values[0] < 24, values[1] < 60, second < 60 else {
            return nil
        }

        self.init(hour: values[0], minute: values[1], second: second)
    }

    public var description: String { text }

    public static func < (lhs: TimeOnly, rhs: TimeOnly) -> Bool {
        (lhs.hour, lhs.minute, lhs.second) < (rhs.hour, rhs.minute, rhs.second)
    }
}

extension TimeOnly: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let time = TimeOnly(text: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected HH:mm:ss.")
        }

        self = time
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

func pad(_ value: Int, _ width: Int) -> String {
    let text = String(value)
    return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
}
