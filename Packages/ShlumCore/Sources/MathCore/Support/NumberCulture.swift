import Foundation

/// The number-format facts the engine needs from a culture (.NET `CultureInfo.NumberFormat`).
public struct NumberCulture: Hashable, Sendable {
    public var decimalSeparator: String
    public var groupSeparator: String
    /// Group sizes read from the right; the last size repeats and 0 leaves the rest ungrouped (.NET `NumberGroupSizes`).
    public var groupSizes: [Int]

    public init(decimalSeparator: String, groupSeparator: String, groupSizes: [Int]) {
        self.decimalSeparator = decimalSeparator
        self.groupSeparator = groupSeparator
        self.groupSizes = groupSizes
    }

    /// Reads the separators and grouping of `locale` from Foundation's number formatter.
    public init(locale: Locale) {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 0
        let decimal = formatter.decimalSeparator ?? "."
        let group = formatter.groupingSeparator ?? ","
        var sizes = [3]
        if !group.isEmpty, let sample = formatter.string(from: NSNumber(value: 1_234_567_890 as Int64)) {
            let lengths = sample.components(separatedBy: group).map(\.count)
            if lengths.count > 1 {
                // Sizes from the right, without the leading partial group, then trailing repeats collapsed.
                var fromRight = Array(lengths.dropFirst().reversed())
                while fromRight.count > 1, fromRight[fromRight.count - 1] == fromRight[fromRight.count - 2] {
                    fromRight.removeLast()
                }

                sizes = fromRight
            }
        }

        self.init(decimalSeparator: decimal, groupSeparator: group, groupSizes: sizes)
    }

    public static var current: NumberCulture { NumberCulture(locale: .current) }

    public static let invariant = NumberCulture(decimalSeparator: ".", groupSeparator: ",", groupSizes: [3])
    public static let enUS = NumberCulture(decimalSeparator: ".", groupSeparator: ",", groupSizes: [3])
    public static let deDE = NumberCulture(decimalSeparator: ",", groupSeparator: ".", groupSizes: [3])
    public static let enIN = NumberCulture(decimalSeparator: ".", groupSeparator: ",", groupSizes: [3, 2])
    public static let frFR = NumberCulture(decimalSeparator: ",", groupSeparator: "\u{202F}", groupSizes: [3])
    public static let arSA = NumberCulture(decimalSeparator: "\u{066B}", groupSeparator: "\u{066C}", groupSizes: [3])

    /// The .NET "N0" format: grouped whole number with ASCII digits.
    public func n0(_ value: Int) -> String {
        let digits = Array(String(value.magnitude))
        var groups: [String] = []
        var end = digits.count
        var index = 0
        while end > 0 {
            let size = groupSizes.isEmpty ? 0 : groupSizes[min(index, groupSizes.count - 1)]
            if size <= 0 || groupSeparator.isEmpty {
                groups.append(String(digits[0..<end]))
                break
            }

            let start = max(0, end - size)
            groups.append(String(digits[start..<end]))
            end = start
            index += 1
        }

        let body = groups.reversed().joined(separator: groupSeparator)
        return value < 0 ? "-" + body : body
    }
}
