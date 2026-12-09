import Testing
@testable import MathCore

@Suite struct ExplanationBuilderTests {
    @Test func eachTechniqueExampleUsesItsTechnique() {
        #expect(TechniqueCatalog.all.count == 8)
        for technique in TechniqueCatalog.all {
            let explanation = ExplanationBuilder.build(technique.example, culture: en)
            #expect(explanation.technique == technique.id)
            #expect(explanation.title == technique.title)
            Self.assertValid(technique.example, explanation)
        }
    }

    @Test(arguments: [1, 2, 3, 4])
    func randomProblemsExplainCorrectly(stage: Int) {
        let rng = SeededRandomSource(seed: 100 + stage)
        for i in 0..<2_000 {
            let level = (stage - 1) * 5 + 1 + i % 5
            let problem = MultiplicationGenerator.generate(level, rng)
            Self.assertValid(problem, ExplanationBuilder.build(problem, culture: en))
        }

        for drill in DrillKind.allCases {
            for _ in 0..<200 {
                let problem = DrillGenerator.generate(drill, stage: stage, level: (stage - 1) * 5 + 3, shortcutFilter: .none, rng)
                Self.assertValid(problem, ExplanationBuilder.build(problem, culture: en))
            }
        }
    }

    @Test func shortcutRoutesPickTheirTechnique() {
        #expect(ExplanationBuilder.build(.multiply(64, 11), culture: en).technique == .decomposition)
        #expect(ExplanationBuilder.build(.multiply(35, 35), culture: en).technique == .differenceOfSquares)
        #expect(ExplanationBuilder.build(.multiply(43, 47), culture: en).technique == .differenceOfSquares)
        #expect(ExplanationBuilder.build(.multiply(301, 47), culture: en).technique == .roundingAndCorrection)
        #expect(ExplanationBuilder.build(.multiply(600, 47), culture: en).technique == .decomposition)
    }

    @Test func stepTextMatchesTheWindowsApp() {
        let steps = ExplanationBuilder.build(.multiply(43, 47), culture: en).steps.map(\.text)
        #expect(steps == [
            "Same start 4, and the last digits 7 and 3 add to 10",
            "4 × 5 = 20",
            "7 × 3 = 21",
            "Write 21 after 20: 2,000 + 21 = 2,021",
        ])
        let eleven = ExplanationBuilder.build(.multiply(64, 11), culture: en).steps.map(\.text)
        #expect(eleven == ["Split 64 into 6 and 4", "6 + 4 = 10", "Put 10 between 6 and 4, carrying the 1 into the 6: 704"])
    }

    private static func assertValid(_ problem: Problem, _ explanation: Explanation) {
        let checks = explanation.steps.compactMap(\.check)
        #expect(!checks.isEmpty)
        for check in checks {
            #expect(check.holds, "\(problem.key): \(check) does not hold")
        }

        #expect(checks.last?.result == problem.answer)
        #expect(explanation.steps.allSatisfy { (0...4).contains($0.indent) })
    }
}
