import Testing
@testable import MathCore

@Suite struct GeneratorTests {
    @Test(arguments: 1...20)
    func generatedProblemsClassifyToTheirLevel(level: Int) {
        let rng = SeededRandomSource(seed: level)
        let stage = LevelCatalog.stageOf(level)
        let (lMin, lMax, sMin, sMax) = MultiplicationGenerator.ranges(stage)
        for _ in 0..<300 {
            let problem = MultiplicationGenerator.generate(level, rng)
            #expect(problem.kind == .multiply)
            #expect(problem.level == level)
            #expect(problem.drill == nil)
            #expect(LevelClassifier.level(problem.operands[0], problem.operands[1]) == level)
            #expect(ShortcutDetector.detect(problem.operands[0], problem.operands[1]) == problem.shortcuts)

            let (l, s) = FeatureExtractor.canonical(problem.operands[0], problem.operands[1])
            #expect((lMin...lMax).contains(l))
            #expect((sMin...sMax).contains(s))
            if Digits.count(problem.operands[0]) != Digits.count(problem.operands[1]) {
                #expect(problem.operands[0] > problem.operands[1], "The longer operand is shown first.")
            }
        }
    }

    @Test func selectorNeverReturnsAnExcludedKeyWhileAlternativesExist() {
        let rng = SeededRandomSource(seed: 7)
        var excluded = Set<String>()
        for _ in 0..<150 {
            let ctx = SelectionContext(random: rng, excludedKeys: excluded)
            let problem = CandidateSelector.pick({ MultiplicationGenerator.generate(1, rng) }, ctx)
            #expect(!excluded.contains(problem.key))
            excluded.insert(problem.key)
        }
    }

    @Test func selectorFallsBackWhenEveryCandidateIsExcluded() {
        let rng = SeededRandomSource(seed: 3)
        let only = Problem.multiply(40, 7, level: 1)
        let ctx = SelectionContext(random: rng, excludedKeys: [only.key])
        #expect(CandidateSelector.pick({ only }, ctx) == only)
    }

    @Test func selectorPrefersWeakFacts() {
        let rng = SeededRandomSource(seed: 11)
        let weak: [FactPair: Double] = [.of(7, 8): 0.4]
        var hits = 0
        for _ in 0..<200 {
            let ctx = SelectionContext(random: rng, weakFacts: weak)
            let problem = CandidateSelector.pick(
                { MultiplicationGenerator.generate(9, rng) }, ctx, k: CandidateSelector.targetedK, weakWeight: CandidateSelector.targetedWeakWeight)
            if FactPair.in(problem).contains(.of(7, 8)) {
                hits += 1
            }
        }

        #expect(hits > 150, "Weak pair appeared in \(hits) of 200 picks.")
    }

    @Test func seededSourceIsDeterministicAndInRange() {
        let a = SeededRandomSource(seed: 42)
        let b = SeededRandomSource(seed: 42)
        for _ in 0..<1_000 {
            let x = a.next(3, 10)
            #expect(x == b.next(3, 10))
            #expect((3..<10).contains(x))
            let d = a.nextDouble()
            #expect(d == b.nextDouble())
            #expect(d >= 0 && d < 1)
        }

        #expect(a.next(5, 5) == 5)
    }
}

@Suite struct DrillGeneratorTests {
    @Test(arguments: [(1, 3), (2, 9), (3, 14), (4, 19)])
    func carryAdditionHasEnoughCarries(stage: Int, level: Int) {
        let rng = SeededRandomSource(seed: stage)
        for _ in 0..<300 {
            let p = DrillGenerator.generate(.carryAddition, stage: stage, level: level, shortcutFilter: .none, rng)
            #expect(p.kind == .add)
            #expect(p.drill == .carryAddition)
            #expect(p.level == nil)
            #expect(p.operands[0] >= p.operands[1], "Larger addend first.")
            #expect(Digits.additionCarries(p.operands[0], p.operands[1]) >= (stage == 1 ? 1 : 2))
        }
    }

    @Test(arguments: [(1, 4), (2, 6), (2, 10), (3, 13), (3, 15), (4, 18), (4, 20)])
    func runningTotalAddendsComeFromOneProduct(stage: Int, level: Int) {
        let rng = SeededRandomSource(seed: level)
        for _ in 0..<100 {
            let p = DrillGenerator.generate(.runningTotal, stage: stage, level: level, shortcutFilter: .none, rng)
            #expect(p.kind == .chainSum)
            #expect(p.operands.count >= 2)
            #expect(Self.matchesAProduct(p, stage, level), "\(p.operands) does not come from a level-\(level) product")
        }
    }

    @Test(arguments: [1, 2, 3, 4])
    func sumOfProductsAnswerAndShape(stage: Int) {
        let rng = SeededRandomSource(seed: 40 + stage)
        for _ in 0..<300 {
            let p = DrillGenerator.generate(.workingMemory, stage: stage, level: LevelCatalog.number(stage: stage, stageLevel: 3), shortcutFilter: .none, rng)
            let o = p.operands
            #expect(p.kind == .sumOfProducts)
            #expect(p.answer == o[0] * o[1] + o[2] * o[3])
            #expect((3...9).contains(o[1]))
            #expect((3...9).contains(o[3]))
            #expect(Digits.count(o[0]) == (stage >= 3 ? 3 : 2))
            #expect(Digits.count(o[2]) == 2)
            #expect(!(Digits.hasZeroDigit(o[0]) || Digits.hasZeroDigit(o[2])))
            #expect(FeatureExtractor.extract(o[0], o[1]).factLoad >= 2)
            #expect(FeatureExtractor.extract(o[2], o[3]).factLoad >= 2)
        }
    }

    @Test(arguments: [1, 3])
    func factFluencyMeetsItsFactLoad(stage: Int) {
        let rng = SeededRandomSource(seed: 60 + stage)
        for _ in 0..<300 {
            let p = DrillGenerator.generate(.factFluency, stage: stage, level: LevelCatalog.number(stage: stage, stageLevel: 3), shortcutFilter: .none, rng)
            let f = FeatureExtractor.extract(p.operands[0], p.operands[1])
            #expect(p.kind == .multiply)
            #expect(p.level == nil)
            #expect(((stage <= 2 ? 6 : 3)...9).contains(f.s))
            #expect(stage <= 2 ? f.hardFacts >= 1 : f.factLoad >= 3)
        }
    }

    @Test func shortcutDrillUsesTheFilter() {
        let rng = SeededRandomSource(seed: 9)
        for _ in 0..<100 {
            let p = DrillGenerator.generate(.shortcut, stage: 3, level: 13, shortcutFilter: .nearRound, rng)
            #expect(p.shortcuts.contains(.nearRound))
        }
    }

    private static func matchesAProduct(_ chain: Problem, _ stage: Int, _ level: Int) -> Bool {
        let total = chain.answer
        let (lMin, lMax, sMin, sMax) = stage == 1 ? (100, 999, 3, 9) : MultiplicationGenerator.ranges(stage)
        for s in sMin...sMax {
            if total % s != 0 {
                continue
            }

            let l = total / s
            if l < lMin || l > lMax {
                continue
            }

            let f = FeatureExtractor.extract(l, s)
            if stage == 1 {
                if !Digits.hasZeroDigit(l) && chain.operands == f.terms {
                    return true
                }

                continue
            }

            if LevelClassifier.level(l, s) != level {
                continue
            }

            let firstRowThenSecond = Array(f.terms.prefix(Digits.nonzeroDigits(f.l))) + Array(f.rows.dropFirst().prefix(1))
            if chain.operands == f.rows || chain.operands == f.terms || chain.operands == firstRowThenSecond {
                return true
            }
        }

        return false
    }
}

@Suite struct ShortcutGeneratorTests {
    static let kindsByStage: [(ShortcutKind, Int)] = ShortcutKinds.singles.flatMap { kind in (1...4).map { (kind, $0) } }

    @Test(arguments: kindsByStage)
    func generatedProblemCarriesTheRequestedShortcut(kind: ShortcutKind, stage: Int) {
        let rng = SeededRandomSource(seed: kind.rawValue * 10 + stage)
        let expectedShape = ShortcutGenerator.availableIn(stage).contains(kind) ? stage : ShortcutGenerator.lowestStageFor(kind)
        let (lMin, lMax, sMin, sMax) = MultiplicationGenerator.ranges(expectedShape)
        for _ in 0..<300 {
            let p = ShortcutGenerator.generate(stage, allowed: kind, rng)
            let (a, b) = (p.operands[0], p.operands[1])
            #expect(p.kind == .multiply)
            #expect(p.drill == .shortcut)
            #expect(p.level == nil)
            #expect(p.shortcuts.contains(kind), "\(a) × \(b) lacks \(kind)")
            #expect(ShortcutDetector.detect(a, b) == p.shortcuts)
            #expect(p.answer == a * b)

            let (l, s) = FeatureExtractor.canonical(a, b)
            #expect((lMin...lMax).contains(l))
            #expect((sMin...sMax).contains(s))
        }
    }

    @Test func noneFilterPicksFromEveryAvailableKind() {
        let rng = SeededRandomSource(seed: 5)
        var seen = ShortcutKind.none
        for _ in 0..<500 {
            seen.formUnion(ShortcutGenerator.generate(2, allowed: .none, rng).shortcuts)
        }

        #expect(seen.intersection(ShortcutKinds.all) == ShortcutKinds.all)
    }
}
