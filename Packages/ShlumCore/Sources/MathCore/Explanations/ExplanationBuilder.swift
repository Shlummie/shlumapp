/// Builds step-by-step worked solutions. Every arithmetic step carries a check.
public enum ExplanationBuilder {
    public static func build(_ problem: Problem, culture: NumberCulture) -> Explanation {
        let writer = Writer(culture: culture)
        let ops = problem.operands
        let technique: TechniqueId
        switch problem.kind {
        case .multiply: technique = writer.multiply(ops[0], ops[1], 0)
        case .add: technique = writer.addByPlaces(ops[0], ops[1])
        case .chainSum: technique = writer.chain(ops)
        case .sumOfProducts: technique = writer.sumOfProducts(ops[0], ops[1], ops[2], ops[3])
        }

        return Explanation(technique: technique, title: TechniqueCatalog.titleOf(technique), steps: writer.steps)
    }

    private final class Writer {
        let culture: NumberCulture
        var steps: [ExplanationStep] = []

        init(culture: NumberCulture) {
            self.culture = culture
        }

        func multiply(_ a: Int, _ b: Int, _ indent: Int) -> TechniqueId {
            let answer = a * b

            if a <= 9 && b <= 9 || a == 1 || b == 1 {
                op(a, .multiply, b, indent)
                return .leftToRight
            }

            let tzA = Digits.trailingZeros(a)
            let tzB = Digits.trailingZeros(b)
            if tzA + tzB > 0 {
                let strippedA = a / Digits.pow10(tzA)
                let strippedB = b / Digits.pow10(tzB)
                let zeros = tzA + tzB
                text("Set aside \(zerosText(zeros)): \(n(a)) × \(n(b)) becomes \(n(strippedA)) × \(n(strippedB))", indent)
                _ = multiply(strippedA, strippedB, indent + 1)
                op(strippedA * strippedB, .multiply, Digits.pow10(zeros), indent, "Put back \(zerosText(zeros)): ")
                return .decomposition
            }

            let flags = ShortcutDetector.detect(a, b)

            if flags.contains(.eleven) {
                let eleven = a == 11 || a == 101 ? a : b
                let other = eleven == a ? b : a
                if eleven == 11 && Digits.count(other) == 2 {
                    let x = other / 10
                    let y = other % 10
                    let sum = x + y
                    text("Split \(n(other)) into \(x) and \(y)", indent)
                    op(x, .add, y, indent)
                    let line = sum < 10
                        ? "Put \(sum) between \(x) and \(y): \(n(answer))"
                        : "Put \(sum) between \(x) and \(y), carrying the 1 into the \(x): \(n(answer))"
                    steps.append(ExplanationStep(
                        text: line, indent: indent, check: StepCheck(left: x * 100 + y, op: .add, right: sum * 10, result: answer)))
                } else {
                    let shift = eleven == 11 ? 10 : 100
                    op(other, .multiply, shift, indent, "\(n(other)) × \(n(eleven)) is \(n(other)) × \(n(shift)) plus \(n(other)): ")
                    op(other * shift, .add, other, indent)
                }

                return .decomposition
            }

            let (l, s) = FeatureExtractor.canonical(a, b)

            if flags.contains(.squareFive) {
                let tens = l / 10
                text("\(n(l)) ends in 5, so take \(n(tens)) × \(n(tens + 1)) and write 25 after it", indent)
                let q = tens * (tens + 1)
                product(tens, tens + 1, indent)
                op(q * 100, .add, 25, indent, "Write 25 after it: ")
                return .differenceOfSquares
            }

            if flags.contains(.complement) {
                let p = l / 10
                let u = l % 10
                let v = s % 10
                text("Same start \(n(p)), and the last digits \(u) and \(v) add to 10", indent)
                let q = p * (p + 1)
                product(p, p + 1, indent)
                op(u, .multiply, v, indent)
                op(q * 100, .add, u * v, indent, "Write \(pad(u * v, 2)) after \(n(q)): ")
                return .differenceOfSquares
            }

            if flags.contains(.differenceOfSquares) {
                let m = (l + s) / 2
                let d = (l - s) / 2
                text("\(n(a)) × \(n(b)) = \(around(a, m, d)) × \(around(b, m, d)) = \(n(m))² − \(d)²", indent)
                product(m, m, indent)
                product(d, d, indent)
                op(m * m, .subtract, d * d, indent)
                return .differenceOfSquares
            }

            if let partner = ShortcutDetector.powerOfFivePartner(a, b) {
                var f = partner.five
                var o = partner.other
                while f != 10 && f != 100 && f != 1000 {
                    op(f, .multiply, 2, indent, "Double: ")
                    steps.append(ExplanationStep(
                        text: "Halve: \(n(o)) ÷ 2 = \(n(o / 2))", indent: indent,
                        check: StepCheck(left: o / 2, op: .multiply, right: 2, result: o)))
                    f *= 2
                    o /= 2
                }

                op(f, .multiply, o, indent)
                return .doublingAndHalving
            }

            if flags.contains(.nearRound) {
                // Round the operand whose correction product is smaller.
                let planA = nearRoundPlan(a, b)
                let planB = nearRoundPlan(b, a)
                let plan = planB.correction < planA.correction ? planB : planA
                text(plan.k > 0 ? "\(n(plan.n)) is \(n(plan.rounded)) − \(plan.k)" : "\(n(plan.n)) is \(n(plan.rounded)) + \(-plan.k)", indent)
                product(plan.rounded, plan.other, indent, "Round to \(n(plan.rounded)): ")
                product(abs(plan.k), plan.other, indent, "Correction: ")
                op(plan.rounded * plan.other, plan.k > 0 ? .subtract : .add, plan.correction, indent)
                return .roundingAndCorrection
            }

            return decompose(a, b, indent)
        }

        func addByPlaces(_ x: Int, _ y: Int) -> TechniqueId {
            let big = max(x, y)
            let small = min(x, y)
            text("Start from \(n(big)) and add \(n(small)) one place at a time", 0)
            var total = big
            for part in Digits.placeParts(small) {
                op(total, .add, part, 0)
                total += part
            }

            return .mentalCarrying
        }

        func chain(_ addends: [Int]) -> TechniqueId {
            text("Start with \(n(addends[0]))", 0)
            var total = addends[0]
            for addend in addends.dropFirst() {
                op(total, .add, addend, 0)
                total += addend
            }

            return .runningTotals
        }

        func sumOfProducts(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> TechniqueId {
            let first = a * b
            let second = c * d
            op(a, .multiply, b, 0, "Hold ")
            _ = multiply(a, b, 1)
            op(c, .multiply, d, 0, "Then ")
            _ = multiply(c, d, 1)
            op(first, .add, second, 0)
            return .workingMemory
        }

        private func decompose(_ a: Int, _ b: Int, _ indent: Int) -> TechniqueId {
            // The splitter has fewer nonzero digits; on a tie it is the smaller value.
            let nzA = Digits.nonzeroDigits(a)
            let nzB = Digits.nonzeroDigits(b)
            let aSplits = nzA != nzB ? nzA < nzB : a <= b
            let (splitter, other) = aSplits ? (a, b) : (b, a)

            let splitterParts = Digits.placeParts(splitter)
            if splitterParts.count == 1 {
                text("Split \(n(other)) into \(Digits.placeParts(other).map(n).joined(separator: " + "))", indent)
                multiplyParts(other, splitter, indent)
                return .leftToRight
            }

            text("Split \(n(splitter)) into \(splitterParts.map(n).joined(separator: " + ")) and multiply \(n(other)) by each part", indent)
            var total = 0
            for (i, part) in splitterParts.enumerated() {
                let row = other * part
                op(other, .multiply, part, indent)
                multiplyParts(other, part, indent + 1)
                if i == 0 {
                    total = row
                    continue
                }

                op(total, .add, row, indent, i == 1 ? "Add the rows: " : "Running total: ")
                total += row
            }

            return splitterParts.count >= 3 ? .runningTotals : .decomposition
        }

        /// Splits `value` by place value, multiplies each part, and adds left to right.
        private func multiplyParts(_ value: Int, _ by: Int, _ indent: Int) {
            var total = 0
            for (i, part) in Digits.placeParts(value).enumerated() {
                let product = part * by
                op(part, .multiply, by, indent)
                if i > 0 {
                    op(total, .add, product, indent)
                }

                total += product
            }
        }

        private struct NearRoundPlan {
            var n: Int
            var other: Int
            var rounded: Int
            var k: Int
            var correction: Int
        }

        private func nearRoundPlan(_ n: Int, _ other: Int) -> NearRoundPlan {
            if !ShortcutDetector.isNearRound(n) {
                return NearRoundPlan(n: n, other: other, rounded: n, k: 0, correction: Int.max)
            }

            let rounded: Int
            if Digits.count(n) == 2 {
                rounded = n + 1
            } else {
                let rest = n % 100
                rounded = rest >= 50 ? n - rest + 100 : n - rest
            }

            let k = rounded - n
            return NearRoundPlan(n: n, other: other, rounded: rounded, k: k, correction: abs(k) * other)
        }

        private func op(_ left: Int, _ op: StepOp, _ right: Int, _ indent: Int, _ prefix: String = "") {
            let result: Int
            let symbol: String
            switch op {
            case .add:
                result = left + right
                symbol = "+"
            case .subtract:
                result = left - right
                symbol = "−"
            case .multiply:
                result = left * right
                symbol = "×"
            }

            steps.append(ExplanationStep(
                text: "\(prefix)\(n(left)) \(symbol) \(n(right)) = \(n(result))", indent: indent,
                check: StepCheck(left: left, op: op, right: right, result: result)))
        }

        /// A multiplication step. A product that is hard to see at once gets its own indented steps.
        private func product(_ x: Int, _ y: Int, _ indent: Int, _ prefix: String = "") {
            op(x, .multiply, y, indent, prefix)
            if Digits.nonzeroDigits(x) + Digits.nonzeroDigits(y) >= 4 {
                _ = multiply(x, y, indent + 1)
            }
        }

        /// "(50 + 3)" or "(50 − 3)": `x` as its distance `d` from `m`.
        private func around(_ x: Int, _ m: Int, _ d: Int) -> String { x > m ? "(\(n(m)) + \(d))" : "(\(n(m)) − \(d))" }

        private func text(_ text: String, _ indent: Int) {
            steps.append(ExplanationStep(text: text, indent: indent, check: nil))
        }

        private func n(_ value: Int) -> String { culture.n0(value) }

        private func zerosText(_ count: Int) -> String { count == 1 ? "the zero" : "\(count) zeros" }
    }
}
