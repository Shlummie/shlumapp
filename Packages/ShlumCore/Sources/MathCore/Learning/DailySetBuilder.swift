import Foundation

/// Builds one day's set: warm-ups, core, challenge, and review questions.
public enum DailySetBuilder {
    public static func counts(_ n: Int) -> (warmup: Int, core: Int, challenge: Int, review: Int) {
        let warmup = Int((0.15 * Double(n)).rounded(.toNearestOrAwayFromZero))
        let challenge = Int((0.15 * Double(n)).rounded(.toNearestOrAwayFromZero))
        let review = Int((0.20 * Double(n)).rounded(.toNearestOrAwayFromZero))
        return (warmup, n - warmup - challenge - review, challenge, review)
    }

    /// The slot of each position.
    public static func layout(_ n: Int) -> [SessionSlot] {
        let (warmup, _, challenge, review) = counts(n)
        var slots = [SessionSlot?](repeating: nil, count: n)
        for i in 0..<min(warmup, n) {
            slots[i] = .warmup
        }

        let m = n - warmup
        if challenge > 0 {
            for k in 1...challenge {
                place(&slots, warmup, m, k * m / (challenge + 1), .challenge)
            }
        }

        if review > 0 {
            for k in 1...review {
                place(&slots, warmup, m, Int(((Double(k) - 0.5) * Double(m) / Double(review)).rounded(.down)), .review)
            }
        }

        return slots.map { $0 ?? .core }
    }

    public static func build(
        progressionLevel: Int,
        n: Int,
        model: LearnerModel,
        missed: [MissedProblem],
        _ rng: RandomSource
    ) -> [(slot: SessionSlot, problem: Problem)] {
        let p = LevelCatalog.clamp(progressionLevel)
        let slots = layout(n)
        let reviewCount = counts(n).review
        var excluded = Set<String>()
        let weakFacts = model.weakFacts
        let weakestArea = model.weakestArea
        var seenMissed = Set<String>()
        var missedQueue = missed.map(\.problem).filter { seenMissed.insert($0.key).inserted }.prefix((reviewCount + 1) / 2)[...]

        var result: [(slot: SessionSlot, problem: Problem)] = []
        result.reserveCapacity(n)
        var last: Problem?
        var warmupIndex = 0
        var reviewAlternate = 0
        let recentKeys = model.recentKeys

        for slot in slots {
            let ctx = SelectionContext(
                random: rng, recentKeys: recentKeys, excludedKeys: excluded, lastProblem: last, weakFacts: weakFacts)

            let problem: Problem
            switch slot {
            case .warmup:
                let warmLevel = max(1, warmupIndex % 2 == 0 ? p - 2 : p - 1)
                warmupIndex += 1
                problem = level(warmLevel, ctx, rng)
            case .challenge:
                problem = p == LevelCatalog.levelCount
                    ? CandidateSelector.pickHardest({ MultiplicationGenerator.generate(p, rng) }, ctx)
                    : level(p + 1, ctx, rng)
            case .review:
                problem = nextMissed(&missedQueue, excluded)
                    ?? reviewFromSources(p, weakestArea, ctx, rng, &reviewAlternate)
            case .core, .endless:
                problem = level(p, ctx, rng)
            }

            excluded.insert(problem.key)
            result.append((slot, problem))
            last = problem
        }

        return result
    }

    private static func level(_ level: Int, _ ctx: SelectionContext, _ rng: RandomSource) -> Problem {
        CandidateSelector.pick({ MultiplicationGenerator.generate(level, rng) }, ctx)
    }

    private static func nextMissed(_ queue: inout ArraySlice<Problem>, _ excluded: Set<String>) -> Problem? {
        while let missed = queue.popFirst() {
            if excluded.contains(missed.key) {
                continue
            }

            if missed.kind == .multiply {
                var swapped = missed
                swapped.operands = [missed.operands[1], missed.operands[0]]
                return swapped
            }

            return missed
        }

        return nil
    }

    /// After missed problems, review alternates between weak fact pairs and the weakest skill area's drill,
    /// using whichever exist. Without either, review uses level P − 1.
    private static func reviewFromSources(
        _ p: Int, _ weakestArea: SkillArea?, _ ctx: SelectionContext, _ rng: RandomSource, _ alternate: inout Int
    ) -> Problem {
        var sources: [() -> Problem] = []
        if !ctx.weakFacts.isEmpty {
            sources.append {
                CandidateSelector.pick(
                    { MultiplicationGenerator.generate(p, rng) }, ctx,
                    k: CandidateSelector.reviewK, weakWeight: CandidateSelector.reviewWeakWeight)
            }
        }

        if let area = weakestArea {
            let drill = SkillAreas.drillFor(area)
            sources.append {
                CandidateSelector.pick(
                    { DrillGenerator.generate(drill, stage: LevelCatalog.stageOf(p), level: p, shortcutFilter: .none, rng) }, ctx)
            }
        }

        if sources.isEmpty {
            return level(max(1, p - 1), ctx, rng)
        }

        let source = sources[alternate % sources.count]
        alternate += 1
        return source()
    }

    private static func place(_ slots: inout [SessionSlot?], _ warmup: Int, _ m: Int, _ offset: Int, _ slot: SessionSlot) {
        for i in 0..<max(0, m) {
            let index = warmup + (offset + i) % m
            if slots[index] == nil {
                slots[index] = slot
                return
            }
        }
    }
}

/// Chooses the next endless problem.
public enum EndlessPolicy {
    public static let excludeLast = 20

    public static func next(
        config: EndlessConfig,
        adaptive: AdaptiveDifficulty?,
        model: LearnerModel,
        history: [Problem],
        _ rng: RandomSource
    ) -> Problem {
        let w = LevelCatalog.clamp(adaptive?.workingLevel ?? config.startLevel)
        let stage = LevelCatalog.stageOf(w)
        let ctx = SelectionContext(
            random: rng,
            recentKeys: model.recentKeys,
            excludedKeys: Set(history.takeLast(excludeLast).map(\.key)),
            lastProblem: history.last,
            weakFacts: model.weakFacts)

        if let drill = config.drill {
            return CandidateSelector.pick(
                { DrillGenerator.generate(drill, stage: stage, level: w, shortcutFilter: config.shortcutFilter, rng) }, ctx)
        }

        if !config.adaptive {
            return CandidateSelector.pick({ MultiplicationGenerator.generate(w, rng) }, ctx)
        }

        let r = rng.nextDouble()
        if r < 0.70 {
            return CandidateSelector.pick({ MultiplicationGenerator.generate(w, rng) }, ctx)
        }

        if r < 0.85 {
            let easier = max(1, w - 1)
            return CandidateSelector.pick({ MultiplicationGenerator.generate(easier, rng) }, ctx)
        }

        return targeted(w, model, ctx, rng)
    }

    /// Weak facts at level W; else the weakest skill area's drill; else level W.
    static func targeted(_ level: Int, _ model: LearnerModel, _ ctx: SelectionContext, _ rng: RandomSource) -> Problem {
        if !ctx.weakFacts.isEmpty {
            return CandidateSelector.pick(
                { MultiplicationGenerator.generate(level, rng) }, ctx,
                k: CandidateSelector.targetedK, weakWeight: CandidateSelector.targetedWeakWeight)
        }

        if let area = model.weakestArea {
            let drill = SkillAreas.drillFor(area)
            return CandidateSelector.pick(
                { DrillGenerator.generate(drill, stage: LevelCatalog.stageOf(level), level: level, shortcutFilter: .none, rng) }, ctx)
        }

        return CandidateSelector.pick({ MultiplicationGenerator.generate(level, rng) }, ctx)
    }
}
