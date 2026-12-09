import Testing
@testable import MathCore

@Suite struct FeatureExtractorTests {
    @Test func features47x36() {
        let f = FeatureExtractor.extract(47, 36)
        #expect(f.partialTerms == 4)
        #expect(f.carries == 0)
        #expect(f.factLoad == 5)
        #expect(f.hardFacts == 1)
        #expect(f.memoryLoad == 8)
        #expect(abs(f.score - 10.2) < 1e-6)
        #expect(f.terms == [1200, 210, 240, 42])
        #expect(f.rows == [1410, 282])
    }

    @Test func features78x7() {
        let f = FeatureExtractor.extract(78, 7)
        #expect(f.partialTerms == 2)
        #expect(f.carries == 1)
        #expect(f.factLoad == 4)
        #expect(f.hardFacts == 2)
        #expect(f.memoryLoad == 2)
        #expect(abs(f.score - 7.0) < 1e-6)
    }

    @Test func features49x36IsNearRound() {
        let f = FeatureExtractor.extract(49, 36)
        #expect(f.carries == 1)
        #expect(f.memoryLoad == 8)
        #expect(abs(f.score - 11.4) < 1e-6)
        #expect(ShortcutDetector.detect(49, 36).contains(.nearRound))
    }

    @Test func features768x879OrderIndependent() {
        for f in [FeatureExtractor.extract(768, 879), FeatureExtractor.extract(879, 768)] {
            #expect(f.partialTerms == 9)
            #expect(f.carries == 7)
            #expect(f.factLoad == 18)
            #expect(f.hardFacts == 9)
            #expect(f.memoryLoad == 30)
            #expect(abs(f.score - 37.5) < 1e-6)
        }
    }

    @Test func features600x47CountsZeros() {
        let f = FeatureExtractor.extract(600, 47)
        #expect(f.trailingZeros == 2)
        #expect(f.zeroDigits == 2)
        #expect(abs(f.score - 4.2) < 1e-6)
    }

    @Test func features407x36InteriorZero() {
        let f = FeatureExtractor.extract(407, 36)
        #expect(f.memoryLoad == 10)
        #expect(f.zeroDigits == 1)
        #expect(abs(f.score - 11.0) < 1e-6)
    }

    @Test(arguments: [(10, 99, 2, 9), (10, 99, 10, 99), (100, 999, 10, 99), (100, 999, 100, 999)])
    func termsAndRowsSumToTheProduct(lMin: Int, lMax: Int, sMin: Int, sMax: Int) {
        let rng = SeededRandomSource(seed: lMin * 31 + sMax)
        for _ in 0..<10_000 {
            let a = rng.next(lMin, lMax + 1)
            let b = rng.next(sMin, sMax + 1)
            let f = FeatureExtractor.extract(a, b)
            let answer = a * b
            #expect(Problem.multiply(a, b).answer == answer)
            #expect(f.terms.reduce(0, +) == answer)
            #expect(f.rows.reduce(0, +) == answer)
            #expect(Digits.count(answer) == f.answerDigits)
        }
    }

    @Test func formatterUsesThinSpacesAndGrouping() {
        #expect(ProblemFormatter.format(Problem.multiply(47, 36), culture: en) == "47\u{2009}\u{00D7}\u{2009}36")
        #expect(ProblemFormatter.format(
            Problem(kind: .add, operands: [1410, 282], level: nil, drill: .carryAddition, shortcuts: .none), culture: en)
            == "1,410\u{2009}+\u{2009}282")
        #expect(ProblemFormatter.format(
            Problem(kind: .chainSum, operands: [2800, 560, 42], level: nil, drill: .runningTotal, shortcuts: .none), culture: en)
            == "2,800\u{2009}+\u{2009}560\u{2009}+\u{2009}42")
        #expect(ProblemFormatter.format(
            Problem(kind: .sumOfProducts, operands: [38, 7, 46, 3], level: nil, drill: .workingMemory, shortcuts: .none), culture: en)
            == "38\u{2009}\u{00D7}\u{2009}7\u{2009}+\u{2009}46\u{2009}\u{00D7}\u{2009}3")
        #expect(ProblemFormatter.speak(Problem.multiply(47, 36), culture: en) == "47 times 36")
    }

    @Test func keysAreCanonicalAndEqualityUsesOperandContents() {
        #expect(Problem.multiply(47, 36).key == "M:36x47")
        #expect(Problem.multiply(36, 47).key == Problem.multiply(47, 36).key)
        #expect(Problem(kind: .sumOfProducts, operands: [38, 7, 46, 3], level: nil, drill: nil, shortcuts: .none).key == "S:38x7+46x3")
        #expect(Problem(kind: .chainSum, operands: [2800, 560, 42], level: nil, drill: nil, shortcuts: .none).key == "C:2800+560+42")
        #expect(Problem(kind: .add, operands: [282, 1410], level: nil, drill: nil, shortcuts: .none).key == "A:282+1410")
        #expect(Problem.multiply(47, 36, level: 9) == Problem.multiply(47, 36, level: 9))
        #expect(Problem.multiply(47, 36, level: 9) != Problem.multiply(36, 47, level: 9))
    }

    @Test(arguments: [
        (64, 11, ShortcutKind.eleven),
        (35, 35, .squareFive),
        (43, 47, .complement),
        (47, 53, .differenceOfSquares),
        (25, 48, .powerOfFive),
        (298, 347, .nearRound),
        (296, 304, .differenceOfSquares),
    ])
    func detectorFindsShortcuts(a: Int, b: Int, expected: ShortcutKind) {
        #expect(ShortcutDetector.detect(a, b).contains(expected))
    }

    @Test func factPairIndicesAreDense() {
        let all = FactPair.all()
        #expect(all.count == FactPair.count)
        #expect(all.map(\.index) == Array(0..<FactPair.count))
        #expect(FactPair.in(Problem.multiply(47, 36)) == [.of(6, 7), .of(3, 7), .of(4, 6), .of(3, 4)])
    }
}

@Suite struct LevelClassifierTests {
    @Test(arguments: [
        (1, [181, 212, 103, 102, 122]),
        (2, [855, 998, 1152, 542, 548]),
        (3, [16200, 12282, 30214, 15400, 6904]),
        (4, [76995, 92003, 160556, 42113, 33783]),
    ])
    func exhaustivePoolSizesMatch(stage: Int, expected: [Int]) {
        #expect(Self.pool(stage).counts == expected)
    }

    @Test(arguments: [1, 2, 3, 4])
    func meanScoreRisesWithinEachStage(stage: Int) {
        let means = Self.pool(stage).means
        #expect(means[0] < means[2])
        #expect(means[2] < means[3])
        #expect(means[3] < means[4])
        #expect(means[1] < means[3])
    }

    @Test(arguments: [
        (40, 7, 1), (47, 2, 1), (43, 3, 2), (34, 5, 2), (27, 4, 3), (31, 8, 3), (47, 6, 4), (36, 7, 4),
        (67, 6, 5), (58, 7, 5), (96, 8, 5), (40, 73, 6), (64, 11, 6), (17, 48, 7), (47, 53, 7), (43, 47, 7),
        (25, 48, 7), (32, 43, 8), (23, 31, 8), (49, 36, 9), (47, 36, 9), (68, 79, 10), (76, 87, 10), (78, 46, 10),
        (347, 20, 11), (600, 47, 11), (352, 11, 11), (347, 15, 12), (198, 47, 12), (407, 36, 13), (234, 31, 13),
        (567, 48, 14), (456, 78, 14), (678, 79, 15), (869, 77, 15), (347, 200, 16), (340, 560, 16), (101, 476, 17),
        (198, 347, 17), (296, 304, 17), (407, 536, 18), (234, 312, 18), (678, 456, 19), (476, 358, 19), (768, 879, 20),
        (987, 678, 20),
    ])
    func classifiesExamples(a: Int, b: Int, level: Int) {
        #expect(LevelClassifier.level(a, b) == level)
        #expect(LevelClassifier.level(b, a) == level)
    }

    /// The C# test expects `Classify` to throw; in Swift that is a precondition, so this checks the guard it relies on.
    @Test(arguments: [(47, 1), (347, 6), (7, 8), (1000, 47)])
    func rejectsShapesOutsideTheStages(a: Int, b: Int) {
        #expect(LevelClassifier.stageOf(a, b) == nil)
    }

    @Test func catalogMatchesTheWindowsApp() {
        #expect(LevelCatalog.all.count == 20)
        #expect(LevelCatalog.all.map { $0.targetMedianMs / 1000 } == [4, 5, 6, 6, 7, 8, 12, 14, 16, 18, 14, 22, 26, 30, 35, 25, 40, 45, 55, 60])
        #expect(LevelCatalog.get(12).stage == 3)
        #expect(LevelCatalog.get(12).stageLevel == 2)
        #expect(LevelCatalog.get(12).stageName == "Expansion")
        #expect(LevelCatalog.number(stage: 4, stageLevel: 5) == 20)
        #expect(LevelCatalog.clamp(-3) == 1)
        #expect(LevelCatalog.clamp(99) == 20)
    }

    private static func pool(_ stage: Int) -> (counts: [Int], means: [Double]) {
        let (lMin, lMax, sMin, sMax) = MultiplicationGenerator.ranges(stage)
        var counts = [0, 0, 0, 0, 0]
        var sums = [0.0, 0.0, 0.0, 0.0, 0.0]
        for l in lMin...lMax {
            for s in sMin...sMax {
                if Digits.count(l) == Digits.count(s) && s > l {
                    continue
                }

                let (st, level) = LevelClassifier.classify(l, s)
                if st != stage {
                    Issue.record("\(l) × \(s) classified to stage \(st)")
                }

                counts[level - 1] += 1
                sums[level - 1] += FeatureExtractor.extract(l, s).score
            }
        }

        return (counts, zip(sums, counts).map { $0 / Double($1) })
    }
}
