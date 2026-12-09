public enum MultiplicationGenerator {
    public static let maxTries = 20_000

    /// Operand ranges (inclusive) per stage: L range, then S range.
    public static func ranges(_ stage: Int) -> (lMin: Int, lMax: Int, sMin: Int, sMax: Int) {
        switch stage {
        case 1: return (10, 99, 2, 9)
        case 2: return (10, 99, 10, 99)
        case 3: return (100, 999, 10, 99)
        case 4: return (100, 999, 100, 999)
        default: preconditionFailure("Stages run from 1 to 4.")
        }
    }

    public static func generate(_ level: Int, _ rng: RandomSource) -> Problem {
        let definition = LevelCatalog.get(level)
        let (lMin, lMax, sMin, sMax) = ranges(definition.stage)

        for _ in 0..<maxTries {
            let a = rng.next(lMin, lMax + 1)
            let b = rng.next(sMin, sMax + 1)
            let (stage, stageLevel) = LevelClassifier.classify(a, b)
            if stage != definition.stage || stageLevel != definition.stageLevel {
                continue
            }

            let (first, second) = displayOrder(a, b, rng)
            return Problem.multiply(first, second, level: level)
        }

        preconditionFailure("Could not generate a problem for level \(level) in \(maxTries) tries.")
    }

    /// Longer operand first; equal digit counts are shown in random order.
    public static func displayOrder(_ a: Int, _ b: Int, _ rng: RandomSource) -> (first: Int, second: Int) {
        let (l, s) = FeatureExtractor.canonical(a, b)
        if Digits.count(l) != Digits.count(s) {
            return (l, s)
        }

        return rng.coin() ? (l, s) : (s, l)
    }
}

/// What the selector knows about the learner and the current set.
public struct SelectionContext {
    public var random: RandomSource

    /// Keys seen recently. Candidates with these keys are penalized.
    public var recentKeys: Set<String>

    /// Keys that must not be returned while an alternative exists.
    public var excludedKeys: Set<String>

    public var lastProblem: Problem?

    /// Weakness (0.85 − accuracy) of each weak fact pair.
    public var weakFacts: [FactPair: Double]

    public init(
        random: RandomSource,
        recentKeys: Set<String> = [],
        excludedKeys: Set<String> = [],
        lastProblem: Problem? = nil,
        weakFacts: [FactPair: Double] = [:]
    ) {
        self.random = random
        self.recentKeys = recentKeys
        self.excludedKeys = excludedKeys
        self.lastProblem = lastProblem
        self.weakFacts = weakFacts
    }
}

public enum CandidateSelector {
    public static let defaultK = 8
    public static let defaultWeakWeight = 2.0
    public static let targetedK = 16
    public static let targetedWeakWeight = 4.0
    public static let reviewK = 32
    public static let reviewWeakWeight = 6.0
    private static let maxRounds = 5

    public static func pick(
        _ generate: () -> Problem, _ ctx: SelectionContext, k: Int = defaultK, weakWeight: Double = defaultWeakWeight
    ) -> Problem {
        pickBy(generate, ctx, k) { utility($0, ctx, weakWeight) }
    }

    /// Picks the candidate with the highest feature score. Used for the top challenge.
    public static func pickHardest(_ generate: () -> Problem, _ ctx: SelectionContext, k: Int = defaultK) -> Problem {
        pickBy(generate, ctx, k) { FeatureExtractor.extract($0.operands[0], $0.operands[1]).score }
    }

    public static func weakness(_ candidate: Problem, _ weakFacts: [FactPair: Double]) -> Double {
        if weakFacts.isEmpty {
            return 0
        }

        var total = 0.0
        var seen = Set<FactPair>()
        for pair in FactPair.in(candidate) where seen.insert(pair).inserted {
            if let weakness = weakFacts[pair] {
                total += weakness
            }
        }

        return min(1, total)
    }

    private static func utility(_ candidate: Problem, _ ctx: SelectionContext, _ weakWeight: Double) -> Double {
        var utility = weakWeight * weakness(candidate, ctx.weakFacts)
        if ctx.recentKeys.contains(candidate.key) {
            utility -= 3
        }

        if let last = ctx.lastProblem, candidate.operands.contains(where: last.operands.contains) {
            utility -= 1
        }

        return utility + ctx.random.nextDouble() * 0.1
    }

    private static func pickBy(
        _ generate: () -> Problem, _ ctx: SelectionContext, _ k: Int, _ score: (Problem) -> Double
    ) -> Problem {
        var bestAllowed: Problem?
        var bestAllowedScore = -Double.infinity
        var bestAny: Problem?
        var bestAnyScore = -Double.infinity

        for _ in 0..<maxRounds {
            for _ in 0..<k {
                let candidate = generate()
                let value = score(candidate)
                if value > bestAnyScore {
                    bestAny = candidate
                    bestAnyScore = value
                }

                if !ctx.excludedKeys.contains(candidate.key) && value > bestAllowedScore {
                    bestAllowed = candidate
                    bestAllowedScore = value
                }
            }

            if let bestAllowed {
                return bestAllowed
            }
        }

        return bestAny!
    }
}

/// Builds focused drill problems. Drill problems have no level.
public enum DrillGenerator {
    private static let carryTries = 200

    public static func generate(
        _ drill: DrillKind, stage: Int, level: Int, shortcutFilter: ShortcutKind, _ rng: RandomSource
    ) -> Problem {
        precondition((1...LevelCatalog.stageCount).contains(stage), "Stages run from 1 to 4.")
        var level = level
        if LevelCatalog.stageOf(LevelCatalog.clamp(level)) != stage {
            level = LevelCatalog.number(stage: stage, stageLevel: 3)
        }

        switch drill {
        case .carryAddition:
            return carryAddition(stage, level, rng)
        case .runningTotal:
            return runningTotal(stage, level, rng)
        case .workingMemory:
            return workingMemory(stage, rng)
        case .shortcut:
            let filter = shortcutFilter.intersection(ShortcutKinds.all).isEmpty ? ShortcutKinds.all : shortcutFilter
            return ShortcutGenerator.generate(stage, allowed: filter, rng)
        case .factFluency:
            return factFluency(stage, rng)
        }
    }

    private static func carryAddition(_ stage: Int, _ level: Int, _ rng: RandomSource) -> Problem {
        let required = stage == 1 ? 1 : 2
        for _ in 0..<carryTries {
            let source = MultiplicationGenerator.generate(level, rng)
            let f = FeatureExtractor.extract(source.operands[0], source.operands[1])
            let parts = Digits.nonzeroDigits(f.s) >= 2 ? f.rows : f.terms
            let first = parts[0]
            let rest = parts.dropFirst().reduce(0, +)
            if rest > 0 && Digits.additionCarries(first, rest) >= required {
                return add(first, rest)
            }
        }

        let (bigDigits, smallDigits): (Int, Int)
        switch stage {
        case 1: (bigDigits, smallDigits) = (3, 2)
        case 2: (bigDigits, smallDigits) = (4, 3)
        default: (bigDigits, smallDigits) = (5, 4)
        }

        while true {
            let x = rng.next(Digits.pow10(bigDigits - 1), Digits.pow10(bigDigits))
            let y = rng.next(Digits.pow10(smallDigits - 1), Digits.pow10(smallDigits))
            if Digits.additionCarries(x, y) >= 2 {
                return add(x, y)
            }
        }
    }

    private static func add(_ x: Int, _ y: Int) -> Problem {
        Problem(kind: .add, operands: [max(x, y), min(x, y)], level: nil, drill: .carryAddition, shortcuts: .none)
    }

    private static func runningTotal(_ stage: Int, _ level: Int, _ rng: RandomSource) -> Problem {
        if stage == 1 {
            let l = rng.noZeroDigits(3)
            let s = rng.next(3, 10)
            return chain([Digits.at(l, 2) * 100 * s, Digits.at(l, 1) * 10 * s, Digits.at(l, 0) * s])
        }

        while true {
            let source = MultiplicationGenerator.generate(level, rng)
            let f = FeatureExtractor.extract(source.operands[0], source.operands[1])
            let addends: [Int]
            if f.rows.count >= 3 {
                addends = f.rows
            } else if f.terms.count <= 4 {
                addends = f.terms
            } else {
                addends = Array(f.terms.prefix(Digits.nonzeroDigits(f.l))) + [f.rows[1]]
            }

            if addends.count >= 2 {
                return chain(addends)
            }
        }
    }

    private static func chain(_ addends: [Int]) -> Problem {
        Problem(kind: .chainSum, operands: addends, level: nil, drill: .runningTotal, shortcuts: .none)
    }

    private static func workingMemory(_ stage: Int, _ rng: RandomSource) -> Problem {
        let (a, b) = holdableProduct(stage >= 3 ? 3 : 2, rng)
        let (c, d) = holdableProduct(2, rng)
        return Problem(kind: .sumOfProducts, operands: [a, b, c, d], level: nil, drill: .workingMemory, shortcuts: .none)
    }

    private static func holdableProduct(_ digits: Int, _ rng: RandomSource) -> (Int, Int) {
        while true {
            let a = rng.noZeroDigits(digits)
            let b = rng.next(3, 10)
            if FeatureExtractor.extract(a, b).factLoad >= 2 {
                return (a, b)
            }
        }
    }

    private static func factFluency(_ stage: Int, _ rng: RandomSource) -> Problem {
        while true {
            let a: Int
            let b: Int
            let accepted: Bool
            if stage <= 2 {
                a = rng.noZeroDigits(2)
                b = rng.next(6, 10)
                accepted = FeatureExtractor.extract(a, b).hardFacts >= 1
            } else {
                a = rng.noZeroDigits(3)
                b = rng.next(3, 10)
                accepted = FeatureExtractor.extract(a, b).factLoad >= 3
            }

            if accepted {
                return Problem.multiply(a, b, level: nil, drill: .factFluency)
            }
        }
    }
}

/// Builds multiplications that a named shortcut makes easy.
public enum ShortcutGenerator {
    public static func availableIn(_ stage: Int) -> ShortcutKind {
        switch stage {
        case 1: return [.nearRound, .powerOfFive]
        case 3: return [.eleven, .powerOfFive, .nearRound]
        case 2, 4: return ShortcutKinds.all
        default: preconditionFailure("Stages run from 1 to 4.")
        }
    }

    /// The lowest stage whose shape supports `kind`.
    public static func lowestStageFor(_ kind: ShortcutKind) -> Int {
        kind == .powerOfFive || kind == .nearRound ? 1 : 2
    }

    public static func generate(_ stage: Int, allowed: ShortcutKind, _ rng: RandomSource) -> Problem {
        var allowed = allowed
        if allowed.intersection(ShortcutKinds.all).isEmpty {
            allowed = ShortcutKinds.all
        }

        let inStage = allowed.intersection(availableIn(stage))
        let kind: ShortcutKind
        let shape: Int
        if !inStage.isEmpty {
            kind = pickFlag(inStage, rng)
            shape = stage
        } else {
            kind = pickFlag(allowed, rng)
            shape = lowestStageFor(kind)
        }

        let (a, b) = build(kind, shape, rng)
        let (first, second) = MultiplicationGenerator.displayOrder(a, b, rng)
        return Problem(kind: .multiply, operands: [first, second], level: nil, drill: .shortcut, shortcuts: ShortcutDetector.detect(a, b))
    }

    private static func pickFlag(_ set: ShortcutKind, _ rng: RandomSource) -> ShortcutKind {
        rng.pick(ShortcutKinds.singles.filter { set.contains($0) })
    }

    private static func build(_ kind: ShortcutKind, _ shape: Int, _ rng: RandomSource) -> (Int, Int) {
        switch (shape, kind) {
        case (1, .nearRound): return (10 * rng.next(1, 9) + 9, rng.next(3, 10))
        case (1, .powerOfFive): return (evenTwoDigitNotRound(rng), 5)

        case (2, .eleven): return (11, notRound(rng, 12, 99))
        case (2, .squareFive): return square(10 * rng.next(1, 10) + 5)
        case (2, .complement): return complement(rng.next(1, 10), rng)
        case (2, .differenceOfSquares): return twoDigitDifferenceOfSquares(rng)
        case (2, .powerOfFive): return powerOfFive([25, 50], 10, 99, rng)
        case (2, .nearRound): return (10 * rng.next(1, 10) + 9, notRound(rng, 12, 99))

        case (3, .eleven): return rng.coin() ? (rng.noZeroDigits(3), 11) : (101, notRound(rng, 11, 99))
        case (3, .powerOfFive):
            switch rng.next(0, 3) {
            case 0: return powerOfFive([25], 100, 999, rng)
            case 1: return powerOfFive([50], 100, 999, rng)
            default: return powerOfFive([125], 10, 99, rng)
            }
        case (3, .nearRound): return (nearHundred(rng), notRound(rng, 12, 99))

        case (4, .eleven): return (101, notRound(rng, 100, 999))
        case (4, .squareFive): return square(10 * rng.next(10, 100) + 5)
        case (4, .complement): return complement(rng.next(10, 100), rng)
        case (4, .differenceOfSquares): return threeDigitDifferenceOfSquares(rng)
        case (4, .powerOfFive): return powerOfFive([125, 250, 500], 100, 999, rng)
        case (4, .nearRound): return (nearHundred(rng), rng.noZeroDigits(3))

        default: preconditionFailure("\(kind) is not available for stage shape \(shape).")
        }
    }

    private static func square(_ n: Int) -> (Int, Int) { (n, n) }

    private static func complement(_ prefix: Int, _ rng: RandomSource) -> (Int, Int) {
        var u: Int
        repeat {
            u = rng.next(1, 10)
        } while u == 5

        return (10 * prefix + u, 10 * prefix + 10 - u)
    }

    private static func twoDigitDifferenceOfSquares(_ rng: RandomSource) -> (Int, Int) {
        while true {
            let m = 10 * rng.next(2, 10)
            let d = rng.next(1, 10)
            if m - d >= 11 && m + d <= 99 {
                return (m + d, m - d)
            }
        }
    }

    private static func threeDigitDifferenceOfSquares(_ rng: RandomSource) -> (Int, Int) {
        let m = 50 * rng.next(3, 20)
        let d = rng.next(1, 16)
        return (m + d, m - d)
    }

    /// A 5-type factor and a partner that halves cleanly. The partner never ends in 0, so the shortcut stays the method.
    private static func powerOfFive(_ fives: [Int], _ min: Int, _ max: Int, _ rng: RandomSource) -> (Int, Int) {
        let five = rng.pick(fives)
        let divisor = ShortcutDetector.powerOfFiveDivisors[five]!
        let first = (min + divisor - 1) / divisor
        let last = max / divisor
        while true {
            let other = divisor * rng.next(first, last + 1)
            if other % 10 != 0 {
                return (five, other)
            }
        }
    }

    /// A number from `min` to `max` that does not end in 0.
    private static func notRound(_ rng: RandomSource, _ min: Int, _ max: Int) -> Int {
        while true {
            let n = rng.next(min, max + 1)
            if n % 10 != 0 {
                return n
            }
        }
    }

    private static func evenTwoDigitNotRound(_ rng: RandomSource) -> Int {
        while true {
            let n = 2 * rng.next(6, 50)
            if n % 10 != 0 {
                return n
            }
        }
    }

    /// A 3-digit number that ends in 01, 02, 98, or 99.
    private static func nearHundred(_ rng: RandomSource) -> Int {
        100 * rng.next(1, 10) + rng.pick([1, 2, 98, 99])
    }
}
