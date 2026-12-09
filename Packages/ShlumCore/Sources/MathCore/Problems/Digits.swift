/// Small integer helpers for decimal digits.
public enum Digits {
    private static let powersOfTen: [Int] = (0...18).map { exponent in
        var value = 1
        for _ in 0..<exponent {
            value *= 10
        }

        return value
    }

    public static func pow10(_ exponent: Int) -> Int { powersOfTen[exponent] }

    public static func count(_ value: Int) -> Int {
        var value = value.magnitude
        var count = 1
        while value >= 10 {
            value /= 10
            count += 1
        }

        return count
    }

    public static func trailingZeros(_ value: Int) -> Int {
        var value = value.magnitude
        if value == 0 {
            return 0
        }

        var count = 0
        while value % 10 == 0 {
            value /= 10
            count += 1
        }

        return count
    }

    /// Digit count after trailing zeros are removed.
    public static func significant(_ value: Int) -> Int { value == 0 ? 0 : count(value) - trailingZeros(value) }

    public static func zeroDigits(_ value: Int) -> Int {
        var value = value.magnitude
        var count = 0
        repeat {
            if value % 10 == 0 {
                count += 1
            }

            value /= 10
        } while value > 0

        return count
    }

    public static func nonzeroDigits(_ value: Int) -> Int { count(value) - zeroDigits(value) }

    public static func hasZeroDigit(_ value: Int) -> Bool { zeroDigits(value) > 0 }

    /// Digit at place `place` (0 = units).
    public static func at(_ value: Int, _ place: Int) -> Int { Int(value.magnitude / UInt(pow10(place)) % 10) }

    /// Column carry-outs when two non-negative numbers are added with schoolbook addition.
    public static func additionCarries(_ x: Int, _ y: Int) -> Int {
        var x = x
        var y = y
        var carries = 0
        var carry = 0
        while x > 0 || y > 0 {
            let sum = x % 10 + y % 10 + carry
            carry = sum >= 10 ? 1 : 0
            carries += carry
            x /= 10
            y /= 10
        }

        return carries
    }

    /// The nonzero place parts of a number from the top place down, for example 347 → 300, 40, 7.
    public static func placeParts(_ value: Int) -> [Int] {
        var parts: [Int] = []
        parts.reserveCapacity(count(value))
        for place in stride(from: count(value) - 1, through: 0, by: -1) {
            let digit = at(value, place)
            if digit != 0 {
                parts.append(digit * pow10(place))
            }
        }

        return parts
    }
}

/// A single-digit multiplication fact x × y with 2 ≤ x ≤ y ≤ 9. There are 36 of them.
public struct FactPair: Hashable, Sendable, CustomStringConvertible {
    public static let count = 36

    public let low: Int
    public let high: Int

    public init(low: Int, high: Int) {
        self.low = low
        self.high = high
    }

    public static func of(_ x: Int, _ y: Int) -> FactPair { x <= y ? FactPair(low: x, high: y) : FactPair(low: y, high: x) }

    public static func qualifies(_ x: Int, _ y: Int) -> Bool { (2...9).contains(x) && (2...9).contains(y) }

    /// Dense index 0..35.
    public var index: Int {
        // Rows low = 2..9 hold 8, 7, ..., 1 entries.
        var offset = 0
        var row = 2
        while row < low {
            offset += 10 - row
            row += 1
        }

        return offset + (high - low)
    }

    public static func all() -> [FactPair] {
        var pairs: [FactPair] = []
        for low in 2...9 {
            for high in low...9 {
                pairs.append(FactPair(low: low, high: high))
            }
        }

        return pairs
    }

    /// Every qualifying digit-pair occurrence of a × b, with repeats.
    public static func collectFromProduct(_ a: Int, _ b: Int, into pairs: inout [FactPair]) {
        let da = Digits.count(a)
        let db = Digits.count(b)
        for i in 0..<da {
            let x = Digits.at(a, i)
            for j in 0..<db {
                let y = Digits.at(b, j)
                if qualifies(x, y) {
                    pairs.append(of(x, y))
                }
            }
        }
    }

    /// Qualifying digit-pair occurrences of a problem. Only products contribute.
    public static func `in`(_ problem: Problem) -> [FactPair] {
        var pairs: [FactPair] = []
        switch problem.kind {
        case .multiply:
            collectFromProduct(problem.operands[0], problem.operands[1], into: &pairs)
        case .sumOfProducts:
            collectFromProduct(problem.operands[0], problem.operands[1], into: &pairs)
            collectFromProduct(problem.operands[2], problem.operands[3], into: &pairs)
        case .add, .chainSum:
            break
        }

        return pairs
    }

    public var description: String { "\(low) × \(high)" }
}
