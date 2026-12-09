import Foundation

/// Text that could not have been written by the app: a bad enum name, date, time, id, number, or problem.
public struct DbFormatError: Error, Hashable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// Text formats of the Windows app's database and export file: dates yyyy-MM-dd, UTC times ISO-8601 "O"
/// with 7 fractional digits and +00:00, enums lowerCamel, ids lowercase "D" GUIDs.
public enum DbText {
    public static func enumText<E: RawRepresentable>(_ value: E) -> String where E.RawValue == String { value.rawValue }

    /// Reads an enum name case-insensitively, or a number naming a case, like C# `Enum.TryParse(ignoreCase: true)` + `IsDefined`.
    public static func parseEnum<E: MathCoreEnum>(_ text: String, as type: E.Type) throws -> E {
        guard let value = E.parseLenient(text) else {
            throw DbFormatError("'\(text)' is not a valid \(E.self).")
        }

        return value
    }

    public static func date(_ date: DateOnly) -> String { date.iso }

    public static func parseDate(_ text: String) throws -> DateOnly {
        guard let date = DateOnly(iso: text) else {
            throw DbFormatError("'\(text)' is not a yyyy-MM-dd date.")
        }

        return date
    }

    private static let referenceDayNumber = DateOnly(year: 2001, month: 1, day: 1).dayNumber

    /// "2026-03-02T09:00:00.0000000+00:00" (.NET round-trip format of a UTC DateTimeOffset).
    /// For dates from 2001 on, `parseUTC(utc(d)) == d` holds bit for bit: of the ticks nearest `d`,
    /// the text uses one that reads back as exactly `d`.
    public static func utc(_ time: Date) -> String {
        let t = time.timeIntervalSinceReferenceDate
        let whole = t.rounded(.down)
        let baseSeconds = Int(whole)
        let nearest = Int(((t - whole) * 10_000_000).rounded())
        var seconds = baseSeconds
        var ticks = nearest
        for candidate in [nearest, nearest - 1, nearest + 1, nearest - 2, nearest + 2] {
            let s = baseSeconds + Int((Double(candidate) / 10_000_000).rounded(.down))
            let k = ((candidate % 10_000_000) + 10_000_000) % 10_000_000
            if fromParts(seconds: s, ticks: k) == t {
                seconds = s
                ticks = k
                break
            }
        }

        if ticks >= 10_000_000 {
            seconds += 1
            ticks -= 10_000_000
        }

        let days = Int((Double(seconds) / 86_400).rounded(.down))
        let secondOfDay = seconds - days * 86_400
        let date = DateOnly(dayNumber: referenceDayNumber + days)
        return date.iso + "T" + pad(secondOfDay / 3_600, 2) + ":" + pad(secondOfDay / 60 % 60, 2) + ":" + pad(secondOfDay % 60, 2)
            + "." + pad(ticks, 7) + "+00:00"
    }

    /// Seconds since the 2001 reference date plus 100 ns ticks, the one formula both `utc` and `parseUTC` use.
    static func fromParts(seconds: Int, ticks: Int) -> Double {
        Double(seconds) + Double(ticks) / 10_000_000
    }

    /// Reads an ISO-8601 time like "2026-03-02T09:00:00.0000000+00:00", "…Z", "…+02:00", or without an offset (taken as UTC).
    public static func parseUTC(_ text: String) throws -> Date {
        guard let date = parseISO(Array(text.trimmingCharacters(in: .whitespaces).unicodeScalars)) else {
            throw DbFormatError("'\(text)' is not a UTC time.")
        }

        return date
    }

    /// Lowercase "D" form, like C# `Guid.ToString("D")`.
    public static func id(_ id: UUID) -> String { id.uuidString.lowercased() }

    /// Reads a GUID in the D, N, B, or P forms that C# `Guid.TryParse` accepts.
    public static func parseId(_ text: String) -> UUID? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if (s.hasPrefix("{") && s.hasSuffix("}")) || (s.hasPrefix("(") && s.hasSuffix(")")) {
            s = String(s.dropFirst().dropLast())
        }

        if s.count == 32, s.allSatisfy(\.isHexDigit) {
            let c = Array(s)
            s = String(c[0..<8]) + "-" + String(c[8..<12]) + "-" + String(c[12..<16]) + "-" + String(c[16..<20]) + "-" + String(c[20..<32])
        }

        return UUID(uuidString: s)
    }

    public static func operands(_ operands: [Int]) -> String { operands.map(String.init).joined(separator: ",") }

    /// Comma-separated non-negative 32-bit integers with digits only.
    public static func parseOperands(_ text: String) throws -> [Int] {
        try text.split(separator: ",", omittingEmptySubsequences: false).map { part in
            guard !part.isEmpty, part.unicodeScalars.allSatisfy({ $0.isASCII && ("0"..."9").contains($0) }),
                  let value = Int(part), value <= Int(Int32.max)
            else {
                throw DbFormatError("'\(text)' is not a list of operands.")
            }

            return value
        }
    }

    /// `{"kind":"multiply","operands":[47,36],"level":9,"drill":null,"shortcuts":0}`
    public static func problemJSON(_ problem: Problem) -> String {
        JSONWriter.compact(.object([
            ("kind", .string(problem.kind.rawValue)),
            ("operands", .array(problem.operands.map(JSONValue.int))),
            ("level", .optional(problem.level)),
            ("drill", .optional(problem.drill?.rawValue)),
            ("shortcuts", .int(problem.shortcuts.rawValue)),
        ]))
    }

    public static func parseProblemJSON(_ json: String) throws -> Problem {
        do {
            let value = try JSONParser.parse(json)
            if value.isNull {
                throw DbFormatError("Empty problem.")
            }

            guard let kind = try value.string("kind") else {
                throw DbFormatError("Problem without kind.")
            }

            guard let items = try value.array("operands") else {
                throw DbFormatError("Problem without operands.")
            }

            let operands = try items.map { item -> Int in
                guard case .number = item, let number = item.integerValue(range: int32Range) else {
                    throw DbFormatError("Bad operand.")
                }

                return number
            }

            return try toProblem(
                kind: kind,
                operands: operands,
                level: value.optionalInteger("level", range: int32Range),
                drill: value.string("drill"),
                shortcuts: value.integer("shortcuts", range: int32Range))
        } catch let error as JSONError {
            throw DbFormatError(error.description)
        }
    }

    /// Builds a problem from stored parts and checks it is one the app could have written.
    public static func toProblem(kind: String, operands: [Int], level: Int?, drill: String?, shortcuts: Int) throws -> Problem {
        let problemKind = try parseEnum(kind, as: ProblemKind.self)
        let expectedCount: Int
        switch problemKind {
        case .multiply, .add: expectedCount = 2
        case .sumOfProducts: expectedCount = 4
        case .chainSum: expectedCount = -1
        }

        if operands.isEmpty || (expectedCount > 0 && operands.count != expectedCount) || operands.contains(where: { $0 < 0 }) {
            throw DbFormatError("Bad operands for \(kind).")
        }

        if let level, !(1...20).contains(level) {
            throw DbFormatError("Bad level \(level).")
        }

        return Problem(
            kind: problemKind,
            operands: operands,
            level: level,
            drill: try drill.map { try parseEnum($0, as: DrillKind.self) },
            shortcuts: ShortcutKind(rawValue: shortcuts))
    }

    private static func parseISO(_ s: [Unicode.Scalar]) -> Date? {
        var i = 0
        func digits(_ count: Int) -> Int? {
            guard i + count <= s.count, let value = DateOnly.number(s[i..<(i + count)]) else {
                return nil
            }

            i += count
            return value
        }

        func take(_ scalar: Unicode.Scalar) -> Bool {
            guard i < s.count, s[i] == scalar else {
                return false
            }

            i += 1
            return true
        }

        guard let year = digits(4), take("-"), let month = digits(2), take("-"), let day = digits(2),
              DateOnly.isValid(year: year, month: month, day: day)
        else {
            return nil
        }

        var hour = 0
        var minute = 0
        var second = 0
        var ticks = 0
        if i < s.count, s[i] == "T" || s[i] == "t" || s[i] == " " {
            i += 1
            guard let h = digits(2), take(":"), let m = digits(2), h < 24, m < 60 else {
                return nil
            }

            hour = h
            minute = m
            if take(":") {
                guard let sec = digits(2), sec < 60 else {
                    return nil
                }

                second = sec
                if take(".") {
                    var fraction: [Int] = []
                    while i < s.count, s[i].isASCII, ("0"..."9").contains(s[i]) {
                        fraction.append(Int(s[i].value - 48))
                        i += 1
                    }

                    guard !fraction.isEmpty else {
                        return nil
                    }

                    for k in 0..<7 {
                        ticks = ticks * 10 + (k < fraction.count ? fraction[k] : 0)
                    }

                    if fraction.count > 7, fraction[7] >= 5 {
                        ticks += 1
                    }
                }
            }
        }

        var offsetSeconds = 0
        if i < s.count {
            if take("Z") || take("z") {
                // UTC
            } else if s[i] == "+" || s[i] == "-" {
                let sign = s[i] == "-" ? -1 : 1
                i += 1
                guard let oh = digits(2), oh <= 14 else {
                    return nil
                }

                var om = 0
                if take(":") {
                    guard let m = digits(2), m < 60 else {
                        return nil
                    }

                    om = m
                } else if i < s.count {
                    guard let m = digits(2), m < 60 else {
                        return nil
                    }

                    om = m
                }

                offsetSeconds = sign * (oh * 3_600 + om * 60)
            } else {
                return nil
            }
        }

        guard i == s.count else {
            return nil
        }

        let dayNumber = DateOnly(year: year, month: month, day: day).dayNumber
        let seconds = (dayNumber - referenceDayNumber) * 86_400 + hour * 3_600 + minute * 60 + second - offsetSeconds
        return Date(timeIntervalSinceReferenceDate: fromParts(seconds: seconds, ticks: ticks))
    }
}
