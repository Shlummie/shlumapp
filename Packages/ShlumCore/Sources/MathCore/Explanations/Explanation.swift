public enum TechniqueId: String, MathCoreEnum {
    case leftToRight
    case decomposition
    case runningTotals
    case roundingAndCorrection
    case differenceOfSquares
    case doublingAndHalving
    case mentalCarrying
    case workingMemory
}

public enum StepOp: String, MathCoreEnum {
    case add
    case subtract
    case multiply
}

/// The arithmetic a step claims: left op right = result.
public struct StepCheck: Hashable, Sendable, CustomStringConvertible {
    public var left: Int
    public var op: StepOp
    public var right: Int
    public var result: Int

    public init(left: Int, op: StepOp, right: Int, result: Int) {
        self.left = left
        self.op = op
        self.right = right
        self.result = result
    }

    public var holds: Bool {
        switch op {
        case .add: left + right == result
        case .subtract: left - right == result
        case .multiply: left * right == result
        }
    }

    public var description: String { "\(left) \(op.rawValue) \(right) = \(result)" }
}

public struct ExplanationStep: Hashable, Sendable {
    public var text: String
    public var indent: Int
    public var check: StepCheck?

    public init(text: String, indent: Int, check: StepCheck?) {
        self.text = text
        self.indent = indent
        self.check = check
    }
}

public struct Explanation: Hashable, Sendable {
    public var technique: TechniqueId
    public var title: String
    public var steps: [ExplanationStep]
}

/// Where "Practice this" goes. A nil drill means adaptive endless practice.
public struct PracticeTarget: Hashable, Sendable {
    public var drill: DrillKind?
    public var filter: ShortcutKind
}

public struct Technique: Hashable, Sendable {
    public var id: TechniqueId
    public var title: String
    public var summary: String
    public var whenToUse: String
    public var keyIdeas: [String]
    public var example: Problem
    public var practice: PracticeTarget
}

public enum TechniqueCatalog {
    public static let all: [Technique] = [
        Technique(
            id: .leftToRight,
            title: titleOf(.leftToRight),
            summary: "Multiply the largest place first, so the answer forms in the order you say it.",
            whenToUse: "Use it when one factor is a single digit. It is the base for every larger method.",
            keyIdeas: [
                "Split the bigger number by place value: 47 is 40 + 7.",
                "Multiply the tens part first. Then you already know roughly how big the answer is.",
                "Add each smaller part as you go, so you hold only one number.",
            ],
            example: Problem.multiply(47, 6),
            practice: PracticeTarget(drill: .factFluency, filter: .none)),
        Technique(
            id: .decomposition,
            title: titleOf(.decomposition),
            summary: "Split one factor by place value, multiply each part, then combine.",
            whenToUse: "Use it for two-digit by two-digit problems that have no shortcut. Split the factor with fewer nonzero digits.",
            keyIdeas: [
                "47 × 36 is 47 × 30 plus 47 × 6.",
                "Each part is a one-digit problem with zeros added.",
                "Finish each part before you start the next one.",
            ],
            example: Problem.multiply(47, 36),
            practice: PracticeTarget(drill: nil, filter: .none)),
        Technique(
            id: .runningTotals,
            title: titleOf(.runningTotals),
            summary: "Add each partial product into one running total instead of holding them all.",
            whenToUse: "Use it when a problem has three or more partial products, such as three-digit by three-digit.",
            keyIdeas: [
                "Keep one number in your head: the total so far.",
                "Add the next partial product as soon as you have it.",
                "Say the running total quietly. Speech helps you hold it.",
            ],
            example: Problem.multiply(347, 256),
            practice: PracticeTarget(drill: .runningTotal, filter: .none)),
        Technique(
            id: .roundingAndCorrection,
            title: titleOf(.roundingAndCorrection),
            summary: "Round to a friendly number, multiply, then correct for the difference.",
            whenToUse: "Use it when a factor is just below or above a round number, such as 49, 98, or 301.",
            keyIdeas: [
                "49 × 36 is 50 × 36 minus 1 × 36.",
                "Round the factor that makes the correction smallest.",
                "Subtract when you rounded up. Add when you rounded down.",
            ],
            example: Problem.multiply(49, 36),
            practice: PracticeTarget(drill: .shortcut, filter: .nearRound)),
        Technique(
            id: .differenceOfSquares,
            title: titleOf(.differenceOfSquares),
            summary: "Pairs that sit evenly around a round number: (m+d)(m−d) = m² − d². This includes same-tens complements and squares ending in 5.",
            whenToUse: "Use it when the two factors are the same distance from a round number, or share their tens and their last digits add to 10.",
            keyIdeas: [
                "47 × 53: both are 3 away from 50, so the answer is 2,500 − 9.",
                "43 × 47: same tens, and 3 + 7 = 10. Take 4 × 5 = 20, then write 3 × 7 = 21 after it.",
                "35 × 35: take 3 × 4 = 12, then write 25 after it.",
            ],
            example: Problem.multiply(47, 53),
            practice: PracticeTarget(drill: .shortcut, filter: [.differenceOfSquares, .complement, .squareFive])),
        Technique(
            id: .doublingAndHalving,
            title: titleOf(.doublingAndHalving),
            summary: "Halve one factor and double the other until the problem becomes round.",
            whenToUse: "Use it when one factor is 5, 25, 50, or 125 and the other halves cleanly: even for 5 and 50, a multiple of 4 for 25, a multiple of 8 for 125.",
            keyIdeas: [
                "The product does not change when you double one factor and halve the other.",
                "25 × 48 becomes 50 × 24, then 100 × 12.",
                "Stop when one factor is 10, 100, or 1,000.",
            ],
            example: Problem.multiply(25, 48),
            practice: PracticeTarget(drill: .shortcut, filter: .powerOfFive)),
        Technique(
            id: .mentalCarrying,
            title: titleOf(.mentalCarrying),
            summary: "Add from the left and look one column ahead so carries never surprise you.",
            whenToUse: "Use it every time you combine partial products. Most wrong answers come from a missed carry.",
            keyIdeas: [
                "Add the larger places first: 1,410 + 200, then + 80, then + 2.",
                "Before you say a digit, check whether the next column carries into it.",
                "Practice with numbers that carry two or more times.",
            ],
            example: Problem(kind: .add, operands: [1410, 282], level: nil, drill: .carryAddition, shortcuts: .none),
            practice: PracticeTarget(drill: .carryAddition, filter: .none)),
        Technique(
            id: .workingMemory,
            title: titleOf(.workingMemory),
            summary: "Hold less: say the running total, chunk digits, and finish the hardest part first.",
            whenToUse: "Use it when you lose a number partway through a long problem.",
            keyIdeas: [
                "Finish one product completely before you start the next.",
                "Chunk a long number into parts you can say: 1,692 is \"sixteen ninety-two\".",
                "Do the hardest part first, while your memory is clear.",
            ],
            example: Problem(kind: .sumOfProducts, operands: [38, 7, 46, 3], level: nil, drill: .workingMemory, shortcuts: .none),
            practice: PracticeTarget(drill: .workingMemory, filter: .none)),
    ]

    public static func get(_ id: TechniqueId) -> Technique { all.first { $0.id == id }! }

    public static func titleOf(_ id: TechniqueId) -> String {
        switch id {
        case .leftToRight: "Left-to-right multiplication"
        case .decomposition: "Decomposition"
        case .runningTotals: "Running totals"
        case .roundingAndCorrection: "Rounding and correction"
        case .differenceOfSquares: "Difference of squares"
        case .doublingAndHalving: "Doubling and halving"
        case .mentalCarrying: "Mental carrying"
        case .workingMemory: "Working-memory strategies"
        }
    }
}
