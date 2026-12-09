/// One question. Operands are in display order. Multiply: [a, b]. Add: [x, y]. ChainSum: addends.
/// SumOfProducts: [a, b, c, d] for a·b + c·d.
public struct Problem: Hashable, Sendable, CustomStringConvertible {
    public var kind: ProblemKind
    public var operands: [Int]
    public var level: Int?
    public var drill: DrillKind?
    public var shortcuts: ShortcutKind

    public init(kind: ProblemKind, operands: [Int], level: Int?, drill: DrillKind?, shortcuts: ShortcutKind) {
        self.kind = kind
        self.operands = operands
        self.level = level
        self.drill = drill
        self.shortcuts = shortcuts
    }

    public var answer: Int {
        switch kind {
        case .multiply: operands[0] * operands[1]
        case .add, .chainSum: operands.reduce(0, +)
        case .sumOfProducts: operands[0] * operands[1] + operands[2] * operands[3]
        }
    }

    /// Canonical key. Multiplication and addition keys ignore operand order.
    public var key: String {
        switch kind {
        case .multiply: "M:\(min(operands[0], operands[1]))x\(max(operands[0], operands[1]))"
        case .add: "A:\(min(operands[0], operands[1]))+\(max(operands[0], operands[1]))"
        case .chainSum: "C:" + operands.map(String.init).joined(separator: "+")
        case .sumOfProducts: "S:\(operands[0])x\(operands[1])+\(operands[2])x\(operands[3])"
        }
    }

    public static func multiply(_ a: Int, _ b: Int, level: Int? = nil, drill: DrillKind? = nil) -> Problem {
        Problem(kind: .multiply, operands: [a, b], level: level, drill: drill, shortcuts: ShortcutDetector.detect(a, b))
    }

    public var description: String {
        "Kind = \(kind.rawValue), Operands = [\(operands.map(String.init).joined(separator: ", "))], Level = \(level.map(String.init) ?? ""), Drill = \(drill?.rawValue ?? ""), Shortcuts = \(shortcuts)"
    }
}

/// Difficulty features of a multiplication, measured on the left-to-right partial-product method.
public struct ProblemFeatures: Hashable, Sendable {
    public let l: Int
    public let s: Int
    public let digitsL: Int
    public let digitsS: Int
    public let answerDigits: Int
    public let trailingZeros: Int
    public let zeroDigits: Int
    public let partialTerms: Int
    public let carries: Int
    public let memoryLoad: Int
    public let factLoad: Int
    public let hardFacts: Int
    public let score: Double
    public let terms: [Int]
    public let rows: [Int]
}

public enum FeatureExtractor {
    /// L has more digits; for equal digit counts L is the larger value.
    public static func canonical(_ a: Int, _ b: Int) -> (l: Int, s: Int) {
        let da = Digits.count(a)
        let db = Digits.count(b)
        if da != db {
            return da > db ? (a, b) : (b, a)
        }

        return a >= b ? (a, b) : (b, a)
    }

    public static func extract(_ a: Int, _ b: Int) -> ProblemFeatures {
        let (l, s) = canonical(a, b)
        let digitsL = Digits.count(l)
        let digitsS = Digits.count(s)

        var terms: [Int] = []
        terms.reserveCapacity(digitsL * digitsS)
        var rows: [Int] = []
        rows.reserveCapacity(digitsS)
        var factLoad = 0
        var hardFacts = 0

        for j in stride(from: digitsS - 1, through: 0, by: -1) {
            let sj = Digits.at(s, j)
            if sj == 0 {
                continue
            }

            rows.append(l * sj * Digits.pow10(j))
            for i in stride(from: digitsL - 1, through: 0, by: -1) {
                let li = Digits.at(l, i)
                if li == 0 {
                    continue
                }

                terms.append(li * sj * Digits.pow10(i + j))
                let weight = factWeight(li, sj)
                factLoad += weight
                if weight == 2 {
                    hardFacts += 1
                }
            }
        }

        var carries = 0
        var memory = 0
        var running = 0
        for (t, term) in terms.enumerated() {
            if t > 0 {
                memory += Digits.significant(running)
                carries += Digits.additionCarries(running, term)
            }

            running += term
        }

        let answer = l * s
        let answerDigits = Digits.count(answer)
        let trailingZeros = Digits.trailingZeros(l) + Digits.trailingZeros(s)
        let zeroDigits = Digits.zeroDigits(l) + Digits.zeroDigits(s)

        // Same evaluation order as the C# expression, so scores match to the last bit.
        var score = 1.0 * Double(terms.count)
        score += 1.2 * Double(carries)
        score += 0.6 * Double(factLoad)
        score += 0.25 * Double(memory)
        score += 0.3 * Double(answerDigits)
        score -= 0.8 * Double(trailingZeros)

        return ProblemFeatures(
            l: l, s: s, digitsL: digitsL, digitsS: digitsS, answerDigits: answerDigits, trailingZeros: trailingZeros,
            zeroDigits: zeroDigits, partialTerms: terms.count, carries: carries, memoryLoad: memory, factLoad: factLoad,
            hardFacts: hardFacts, score: score, terms: terms, rows: rows)
    }

    /// 0 if the smaller digit is at most 2, 1 for 3–5, 2 for 6 and above.
    public static func factWeight(_ x: Int, _ y: Int) -> Int {
        let m = min(x, y)
        return m <= 2 ? 0 : m <= 5 ? 1 : 2
    }
}

public enum ProblemFormatter {
    public static let thinSpace: Character = "\u{2009}"
    public static let times: Character = "\u{00D7}"

    private static let timesOp = "\u{2009}\u{00D7}\u{2009}"
    private static let plusOp = "\u{2009}+\u{2009}"

    public static func format(_ problem: Problem, culture: NumberCulture) -> String {
        let ops = problem.operands
        switch problem.kind {
        case .multiply:
            return n(ops[0], culture: culture) + timesOp + n(ops[1], culture: culture)
        case .add, .chainSum:
            return ops.map { n($0, culture: culture) }.joined(separator: plusOp)
        case .sumOfProducts:
            return n(ops[0], culture: culture) + timesOp + n(ops[1], culture: culture) + plusOp
                + n(ops[2], culture: culture) + timesOp + n(ops[3], culture: culture)
        }
    }

    /// Spoken form for screen readers, for example "47 times 36".
    public static func speak(_ problem: Problem, culture: NumberCulture) -> String {
        let ops = problem.operands
        switch problem.kind {
        case .multiply:
            return "\(n(ops[0], culture: culture)) times \(n(ops[1], culture: culture))"
        case .add, .chainSum:
            return ops.map { n($0, culture: culture) }.joined(separator: " plus ")
        case .sumOfProducts:
            return "\(n(ops[0], culture: culture)) times \(n(ops[1], culture: culture)) plus \(n(ops[2], culture: culture)) times \(n(ops[3], culture: culture))"
        }
    }

    public static func n(_ value: Int, culture: NumberCulture) -> String { culture.n0(value) }
}

public enum ShortcutDetector {
    /// Power-of-five factors and the divisor the other factor needs.
    static let powerOfFiveDivisors: [Int: Int] = [5: 2, 25: 4, 50: 2, 125: 8, 250: 4, 500: 2]

    public static func detect(_ a: Int, _ b: Int) -> ShortcutKind {
        let (l, s) = FeatureExtractor.canonical(a, b)
        let digitsL = Digits.count(l)
        let digitsS = Digits.count(s)
        var flags = ShortcutKind.none

        if isEleven(l) || isEleven(s) {
            flags.insert(.eleven)
        }

        if l == s && l % 10 == 5 && l >= 15 {
            flags.insert(.squareFive)
        }

        if digitsL == digitsS && digitsL >= 2 && l != s && l / 10 == s / 10 && l % 10 + s % 10 == 10 {
            flags.insert(.complement)
        }

        if isDifferenceOfSquares(l, s, digitsL, digitsS) {
            flags.insert(.differenceOfSquares)
        }

        if powerOfFivePartner(l, s) != nil {
            flags.insert(.powerOfFive)
        }

        if isNearRound(l) || isNearRound(s) {
            flags.insert(.nearRound)
        }

        return flags
    }

    public static func isNearRound(_ n: Int) -> Bool {
        switch Digits.count(n) {
        case 2: n % 10 == 9
        case 3: [1, 2, 98, 99].contains(n % 100)
        default: false
        }
    }

    /// Returns (five, other) if one factor is a power-of-five factor and the other is divisible enough.
    public static func powerOfFivePartner(_ a: Int, _ b: Int) -> (five: Int, other: Int)? {
        if let da = powerOfFiveDivisors[a], b % da == 0 {
            return (a, b)
        }

        if let db = powerOfFiveDivisors[b], a % db == 0 {
            return (b, a)
        }

        return nil
    }

    private static func isEleven(_ n: Int) -> Bool { n == 11 || n == 101 }

    private static func isDifferenceOfSquares(_ l: Int, _ s: Int, _ digitsL: Int, _ digitsS: Int) -> Bool {
        if digitsL != digitsS || l == s || (l + s) % 2 != 0 {
            return false
        }

        let m = (l + s) / 2
        let d = (l - s) / 2
        switch digitsL {
        case 2: return m % 10 == 0 && d <= 9
        case 3: return m % 50 == 0 && d <= 15
        default: return false
        }
    }
}
