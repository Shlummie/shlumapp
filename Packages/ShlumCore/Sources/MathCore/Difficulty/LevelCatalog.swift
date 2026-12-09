public struct LevelDefinition: Hashable, Sendable {
    public let number: Int
    public let stage: Int
    public let stageLevel: Int
    public let stageName: String
    public let name: String
    public let description: String
    public let targetMedianMs: Int
}

public enum LevelCatalog {
    public static let levelCount = 20
    public static let stageCount = 4
    public static let levelsPerStage = 5

    public static let stageNames = ["Foundations", "Fluency", "Expansion", "Mastery"]

    public static let stageShapes = [
        "2-digit × 1-digit",
        "2-digit × 2-digit",
        "3-digit × 2-digit",
        "3-digit × 3-digit",
    ]

    public static let all: [LevelDefinition] = [
        l(1, "Anchors", "Round tens, doubles, and facts with small digits.", 4),
        l(2, "Small multipliers", "×3 to ×5 with no mental carry.", 5),
        l(3, "First carries", "×3 to ×5 with a carry, or ×6 to ×9 with easy facts.", 6),
        l(4, "Large multipliers", "×6 to ×9 with one hard fact.", 6),
        l(5, "Hard facts", "×6 to ×9 with hard facts and carries.", 7),
        l(6, "Round numbers", "A factor ends in zero, or ×11.", 8),
        l(7, "Patterns", "Teens and shortcut-friendly pairs.", 12),
        l(8, "Core", "Friendly facts, at most one carry.", 14),
        l(9, "Heavy facts", "Larger facts and more carrying.", 16),
        l(10, "Peak", "Hard facts on both sides with carries.", 18),
        l(11, "Round numbers", "A factor ends in zero, or ×11.", 14),
        l(12, "Patterns", "Teens, near-hundreds, and shortcut pairs.", 22),
        l(13, "Core", "Interior zeros or moderate facts.", 26),
        l(14, "Heavy facts", "Dense digits and several carries.", 30),
        l(15, "Peak", "Three or more hard facts and multiple carries.", 35),
        l(16, "Round numbers", "A factor ends in zero.", 25),
        l(17, "Patterns", "Multipliers in the 100s, near-hundreds, and shortcut pairs.", 40),
        l(18, "Core", "Interior zeros or moderate facts.", 45),
        l(19, "Heavy facts", "Dense digits and many carries.", 55),
        l(20, "Peak", "Four or more hard facts and three or more carries.", 60),
    ]

    /// The definition of a level 1...20. Other values are a programming error.
    public static func get(_ level: Int) -> LevelDefinition {
        precondition((1...levelCount).contains(level), "Levels run from 1 to 20.")
        return all[level - 1]
    }

    public static func stageOf(_ level: Int) -> Int { get(level).stage }

    public static func number(stage: Int, stageLevel: Int) -> Int { (stage - 1) * levelsPerStage + stageLevel }

    public static func clamp(_ level: Int) -> Int { min(max(level, 1), levelCount) }

    private static func l(_ number: Int, _ name: String, _ description: String, _ targetSeconds: Int) -> LevelDefinition {
        let stage = (number - 1) / levelsPerStage + 1
        let stageLevel = (number - 1) % levelsPerStage + 1
        return LevelDefinition(
            number: number, stage: stage, stageLevel: stageLevel, stageName: stageNames[stage - 1], name: name,
            description: description, targetMedianMs: targetSeconds * 1000)
    }
}

public enum LevelClassifier {
    /// Stage from the operand shape, or nil for shapes outside the four stages.
    public static func stageOf(_ a: Int, _ b: Int) -> Int? {
        let (l, s) = FeatureExtractor.canonical(a, b)
        switch (Digits.count(l), Digits.count(s)) {
        case (2, 1) where s >= 2: return 1
        case (2, 2): return 2
        case (3, 2): return 3
        case (3, 3): return 4
        default: return nil
        }
    }

    /// Stage and level within the stage. Shapes outside the four stages (`stageOf` is nil) are a programming error.
    public static func classify(_ a: Int, _ b: Int) -> (stage: Int, stageLevel: Int) {
        guard let stage = stageOf(a, b) else {
            preconditionFailure("\(a) × \(b) is outside the four stages.")
        }

        let f = FeatureExtractor.extract(a, b)
        let flags = ShortcutDetector.detect(a, b)
        let strong = !flags.intersection(ShortcutKinds.strong).isEmpty
        let near = flags.contains(.nearRound)
        let l = f.l
        let s = f.s

        let stageLevel: Int
        switch stage {
        case 1:
            stageLevel = l % 10 == 0 || s == 2 || f.factLoad == 0 ? 1
                : s <= 5 && f.carries == 0 ? 2
                : s <= 5 || f.hardFacts == 0 ? 3
                : f.hardFacts == 2 || f.carries == 1 ? 5
                : 4
        case 2:
            stageLevel = f.trailingZeros >= 1 || s == 11 ? 1
                : s <= 19 || strong || (near && f.factLoad <= 4) ? 2
                : f.factLoad <= 4 && f.carries <= 1 ? 3
                : f.hardFacts >= 2 && f.carries >= 1 ? 5
                : 4
        case 3:
            stageLevel = f.trailingZeros >= 1 || s == 11 ? 1
                : s <= 19 || strong || (near && f.factLoad <= 6) ? 2
                : f.zeroDigits >= 1 || f.factLoad <= 5 ? 3
                : f.hardFacts >= 3 && f.carries >= 2 ? 5
                : 4
        default:
            stageLevel = f.trailingZeros >= 1 ? 1
                : s <= 199 || strong || near ? 2
                : f.zeroDigits >= 1 || f.factLoad <= 8 ? 3
                : f.hardFacts >= 4 && f.carries >= 3 ? 5
                : 4
        }

        return (stage, stageLevel)
    }

    public static func level(_ a: Int, _ b: Int) -> Int {
        let (stage, stageLevel) = classify(a, b)
        return LevelCatalog.number(stage: stage, stageLevel: stageLevel)
    }
}
