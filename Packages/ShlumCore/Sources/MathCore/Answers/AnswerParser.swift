public enum AnswerParseError: String, MathCoreEnum {
    case none
    case empty
    case notANumber
    case decimal
    case negative
    case badGrouping
    case tooLong
}

public struct AnswerParseResult: Hashable, Sendable {
    public var isValid: Bool
    public var value: Int
    public var error: AnswerParseError

    public init(isValid: Bool, value: Int, error: AnswerParseError) {
        self.isValid = isValid
        self.value = value
        self.error = error
    }

    public static func ok(_ value: Int) -> AnswerParseResult { AnswerParseResult(isValid: true, value: value, error: .none) }

    public static func fail(_ error: AnswerParseError) -> AnswerParseResult { AnswerParseResult(isValid: false, value: 0, error: error) }
}

/// Parses a typed whole-number answer. Accepts digit grouping and a zero fraction.
public enum AnswerParser {
    public static let maxDigits = 12

    /// Group separators accepted in every culture, except the culture's decimal separator.
    private static let commonGroupSeparators: [Unicode.Scalar] = [",", ".", " ", "\u{00A0}", "\u{202F}", "\u{2009}", "'", "\u{2019}", "_"]

    private static let standardGroupSizes = [3]

    /// True for characters that can be part of an answer: digits, signs, and separators.
    public static func isInputChar(_ c: Character, culture: NumberCulture) -> Bool {
        c.unicodeScalars.allSatisfy { isInputScalar($0, culture: culture) }
    }

    public static func isInputScalar(_ c: Unicode.Scalar, culture: NumberCulture) -> Bool {
        c.properties.numericType == .decimal
            || c == "+" || c == "-" || c == "\u{2212}"
            || commonGroupSeparators.contains(c)
            || culture.groupSeparator.unicodeScalars.contains(c)
            || culture.decimalSeparator.unicodeScalars.contains(c)
    }

    public static func parse(_ text: String?, culture: NumberCulture) -> AnswerParseResult {
        let trimmed = trim(Array((text ?? "").unicodeScalars))
        if trimmed.isEmpty {
            return .fail(.empty)
        }

        var s = toAsciiDigits(trimmed)

        if s[0] == "+" {
            s.removeFirst()
        }

        if let first = s.first, first == "-" || first == "\u{2212}" {
            return .fail(.negative)
        }

        let dec = Array(culture.decimalSeparator.unicodeScalars)
        if !dec.isEmpty, let at = indexOf(dec, in: s) {
            let fraction = s[(at + dec.count)...]
            if fraction.contains(where: { $0 != "0" }) {
                return fraction.allSatisfy(isAsciiDigit) ? .fail(.decimal) : .fail(.notANumber)
            }

            s = Array(s[..<at])
        }

        if s.isEmpty {
            return .fail(.notANumber)
        }

        // Groups of three always work. The culture's own grouping (for example 9,98,001 in en-IN) works too.
        var separators: [Unicode.Scalar] = []
        for c in commonGroupSeparators + Array(culture.groupSeparator.unicodeScalars)
        where !dec.contains(c) && !separators.contains(c) {
            separators.append(c)
        }

        let groups = s.split(omittingEmptySubsequences: false, whereSeparator: { separators.contains($0) }).map(Array.init)
        for group in groups where group.contains(where: { !isAsciiDigit($0) }) {
            return .fail(.notANumber)
        }

        if groups.count > 1 && !isGrouped(groups, standardGroupSizes) && !isGrouped(groups, culture.groupSizes) {
            return .fail(.badGrouping)
        }

        let digits = Array(groups.joined()).drop(while: { $0 == "0" })
        if digits.count > maxDigits {
            return .fail(.tooLong)
        }

        var value = 0
        for digit in digits {
            value = value * 10 + Int(digit.value - 48)
        }

        return .ok(value)
    }

    /// True when the groups match `sizes` read from the right, as in .NET `NumberGroupSizes`:
    /// the last size repeats, and a size of 0 leaves the remaining leading digits ungrouped.
    private static func isGrouped(_ groups: [[Unicode.Scalar]], _ sizes: [Int]) -> Bool {
        if sizes.isEmpty {
            return false
        }

        for i in stride(from: groups.count - 1, through: 0, by: -1) {
            let size = sizes[min(groups.count - 1 - i, sizes.count - 1)]
            let length = groups[i].count
            if i == 0 {
                return length >= 1 && (size <= 0 || length <= size)
            }

            if size <= 0 || length != size {
                return false
            }
        }

        return true
    }

    private static func isAsciiDigit(_ c: Unicode.Scalar) -> Bool { c.isASCII && ("0"..."9").contains(c) }

    /// Trims leading and trailing white space, like .NET `string.Trim()`.
    private static func trim(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var start = 0
        var end = scalars.count
        while start < end, scalars[start].properties.isWhitespace {
            start += 1
        }

        while end > start, scalars[end - 1].properties.isWhitespace {
            end -= 1
        }

        return Array(scalars[start..<end])
    }

    private static func toAsciiDigits(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        scalars.map { c in
            guard !isAsciiDigit(c), c.properties.numericType == .decimal, let value = c.properties.numericValue,
                  let ascii = Unicode.Scalar(48 + UInt32(value))
            else {
                return c
            }

            return ascii
        }
    }

    private static func indexOf(_ needle: [Unicode.Scalar], in haystack: [Unicode.Scalar]) -> Int? {
        guard needle.count <= haystack.count else {
            return nil
        }

        for start in 0...(haystack.count - needle.count) where haystack[start..<(start + needle.count)].elementsEqual(needle) {
            return start
        }

        return nil
    }
}

public enum ErrorKind: String, MathCoreEnum {
    case placeValue
    case digitSwap
    case missedPartial
    case carry
    case singleColumn
    case other
}

public enum MistakeClassifier {
    public static func classify(_ problem: Problem, given: Int) -> ErrorKind {
        let answer = problem.answer
        let diff = abs(given - answer)

        if given == answer * 10 || given == answer * 100 || answer == given * 10 || answer == given * 100 {
            return .placeValue
        }

        if isAdjacentSwap(answer, given) {
            return .digitSwap
        }

        if problem.kind == .multiply {
            let f = FeatureExtractor.extract(problem.operands[0], problem.operands[1])
            // A difference as big as the whole answer (typing 0, or double the answer) is not one missed part.
            if diff != answer && (f.terms.contains(diff) || f.rows.contains(diff)) {
                return .missedPartial
            }
        }

        if diff >= 10 {
            let place = Digits.trailingZeros(diff)
            let head = diff / Digits.pow10(place)
            if place >= 1 && (head == 1 || head == 2) {
                return .carry
            }
        }

        if diff > 0 && Digits.nonzeroDigits(diff) == 1 {
            return .singleColumn
        }

        return .other
    }

    public static func label(_ kind: ErrorKind) -> String {
        switch kind {
        case .placeValue: "Place-value slip"
        case .digitSwap: "Swapped digits"
        case .missedPartial: "Missed a partial product"
        case .carry: "Carry slip"
        case .singleColumn: "One-column slip"
        case .other: "Other"
        }
    }

    private static func isAdjacentSwap(_ answer: Int, _ given: Int) -> Bool {
        let a = Array(String(answer))
        let g = Array(String(given))
        if a.count != g.count || a == g {
            return false
        }

        var first = -1
        for i in 0..<a.count {
            if a[i] == g[i] {
                continue
            }

            if first >= 0 {
                return i == first + 1 && a[first] == g[i] && a[i] == g[first] && a[(i + 1)...] == g[(i + 1)...]
            }

            first = i
        }

        return false
    }
}
