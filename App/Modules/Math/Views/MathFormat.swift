import Foundation
import MathCore

/// Display formatting in the current locale, as the PC app's `Fmt`. Missing values show an em dash.
enum MathFormat {
    static let none = "—"

    static func percent(_ value: Double?) -> String {
        guard let value else { return none }
        return value.formatted(.percent.precision(.fractionLength(0)))
    }

    static func seconds(_ milliseconds: Double?) -> String {
        guard let milliseconds else { return none }
        return (milliseconds / 1_000).formatted(.number.precision(.fractionLength(1))) + " s"
    }

    static func seconds(_ milliseconds: Int?) -> String {
        seconds(milliseconds.map(Double.init))
    }

    static func n(_ value: Int) -> String {
        value.formatted(.number)
    }

    static func problem(_ problem: Problem, culture: NumberCulture) -> String {
        ProblemFormatter.format(problem, culture: culture)
    }

    static func spoken(_ problem: Problem, culture: NumberCulture) -> String {
        ProblemFormatter.speak(problem, culture: culture)
    }

    /// "↓ 8% faster", "↑ 5% slower", "No change", or an em dash. −0.08 is 8% faster.
    static func trend(_ change: Double?) -> String {
        guard let change else { return none }
        let size = percent(abs(change))
        if abs(change) < 0.005 { return "No change" }
        return change < 0 ? "↓ \(size) faster" : "↑ \(size) slower"
    }

    static func greeting(_ now: Date) -> String {
        switch Calendar.current.component(.hour, from: now) {
        case 5...11: "Good morning"
        case 12...17: "Good afternoon"
        default: "Good evening"
        }
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String {
        "\(self.n(n)) \(n == 1 ? one : many)"
    }

    static func days(_ n: Int) -> String {
        "\(n) \(n == 1 ? "day" : "days")"
    }

    static func longDate(_ date: DateOnly) -> String {
        date.mathDate.formatted(date: .complete, time: .omitted)
    }

    static func shortDate(_ date: DateOnly) -> String {
        date.mathDate.formatted(.dateTime.month(.abbreviated).day())
    }

    static func slotName(_ slot: SessionSlot) -> String {
        switch slot {
        case .warmup: "Warm-up"
        case .challenge: "Challenge"
        case .review: "Review"
        case .core: "Core"
        case .endless: "Endless"
        }
    }

    static func drillDescription(_ drill: DrillKind) -> String {
        switch drill {
        case .carryAddition: "Add partial products that carry, working from the left."
        case .workingMemory: "Hold one product while you work out the next one."
        case .runningTotal: "Add a chain of partial products into one total."
        case .shortcut: "Spot the pairs that a shortcut makes easy."
        case .factFluency: "Fast single-digit facts inside larger numbers."
        }
    }

    static func drillSymbol(_ drill: DrillKind) -> String {
        switch drill {
        case .carryAddition: "plus.forwardslash.minus"
        case .workingMemory: "brain"
        case .runningTotal: "sum"
        case .shortcut: "bolt"
        case .factFluency: "multiply"
        }
    }

    /// Drills in the order the PC app lists them.
    static let drills: [DrillKind] = [.carryAddition, .workingMemory, .runningTotal, .shortcut, .factFluency]

    /// Shortcut filters of the shortcut drill, with the PC app's names.
    static let shortcutFilters: [(name: String, filter: ShortcutKind)] = [
        ("All", .none),
        ("Rounding", .nearRound),
        ("Squares & pairs", [.differenceOfSquares, .complement, .squareFive]),
        ("Doubling & halving", .powerOfFive),
        ("Elevens", .eleven),
    ]
}

extension DateOnly {
    /// Local midnight of this date.
    var mathDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }
}
