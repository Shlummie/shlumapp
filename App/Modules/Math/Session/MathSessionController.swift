import Foundation
import MathCore
import Observation
import SwiftUI

/// Measures the time spent on one question. It does not run while any pause reason is active.
struct MathResponseTimer {
    struct Reasons: OptionSet {
        let rawValue: Int
        static let overlay = Reasons(rawValue: 1)
        static let inactive = Reasons(rawValue: 2)
    }

    private var accumulated: TimeInterval = 0
    private var runningSince: TimeInterval?
    private var running = false
    private var reasons: Reasons = []

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var elapsedMs: Int {
        let live = runningSince.map { Self.now - $0 } ?? 0
        return Int(((accumulated + live) * 1_000).rounded())
    }

    /// Starts measuring a new question from zero.
    mutating func restart() {
        accumulated = 0
        running = true
        runningSince = reasons.isEmpty ? Self.now : nil
    }

    /// Stops measuring; used when the answer is submitted.
    mutating func stop() {
        freeze()
        running = false
    }

    mutating func pause(_ reason: Reasons) {
        reasons.insert(reason)
        freeze()
    }

    mutating func resume(_ reason: Reasons) {
        reasons.remove(reason)
        if reasons.isEmpty, running, runningSince == nil {
            runningSince = Self.now
        }
    }

    private mutating func freeze() {
        if let since = runningSince {
            accumulated += Self.now - since
            runningSince = nil
        }
    }
}

/// State of one focus-mode session, as the PC app's SessionViewModel. MathCore's `PracticeSession` is not
/// observable, so this controller copies what the screen shows after every service call.
@MainActor
@Observable
final class MathSessionController {
    enum Tone {
        case none
        case correct
        case wrong
        case invalid
    }

    enum Segment: Hashable {
        case correct
        case wrong
        case current
        case upcoming
    }

    /// Enter only moves on once feedback has been visible this long.
    static let advanceGuard: TimeInterval = 0.3
    /// How long a correct answer that went in by itself stays on screen.
    static let autoAdvanceDelay: Duration = .milliseconds(400)
    static let levelUpVisibleFor: Duration = .seconds(4)
    static let maxAnswerLength = 16

    var isEndless = false
    var modeLabel = "Daily practice"
    var problemText = ""
    var problemSpoken = ""
    var slotLabel = ""
    private(set) var answer = ""
    var isFeedback = false
    var tone: Tone = .none
    var givenText = ""
    var feedbackText = ""
    var expectedText = ""
    var explanation: Explanation?
    var isExplanationVisible = false
    var canShowSteps = false
    var segments: [Segment] = []
    var progressText = ""
    var endlessStatsText = ""
    var isPaused = false
    var levelUpText: String?
    var showNumberPad: Bool
    var showResponseTime: Bool
    var endlessConfig: EndlessConfig = .adaptiveAt(1)
    /// Counts invalid answers, so the answer field can shake on each one.
    var invalidCount = 0
    /// Counts questions shown, for the transition between them.
    var questionNumber = 0
    /// Set when the session is over; the flow then shows its results.
    var finishedSessionID: UUID?
    var failure: String?

    @ObservationIgnored let model: MathModel
    @ObservationIgnored private(set) var session: PracticeSession?
    @ObservationIgnored private var timer = MathResponseTimer()
    @ObservationIgnored private var autoSubmit: Bool
    @ObservationIgnored private var feedbackShownAt: TimeInterval = 0
    @ObservationIgnored private var shownVersion = 0
    @ObservationIgnored private var levelUpVersion = 0
    @ObservationIgnored private var left = false

    init(model: MathModel) {
        self.model = model
        let settings = model.settings
        showNumberPad = settings.showNumberPad
        showResponseTime = settings.showResponseTime
        autoSubmit = settings.autoSubmitCorrect
    }

    var enterTitle: String { isFeedback ? "Next" : "Check" }
    var enterLabel: String { isFeedback ? "Next question" : "Check answer" }
    var pauseLeaveTitle: String { isEndless ? "End session" : "Save and leave" }
    var pauseCaption: String {
        isEndless
            ? "The timer is stopped. Ending the session shows your results."
            : "The timer is stopped. Your answers are saved."
    }

    var canAdvance: Bool {
        guard let session, session.phase == .feedback else { return false }
        return ProcessInfo.processInfo.systemUptime - feedbackShownAt >= Self.advanceGuard
    }

    // MARK: Start

    /// Starts or resumes the session. A daily set that is already done goes straight to its results.
    func start(_ kind: MathLaunchKind) {
        do {
            let session: PracticeSession
            switch kind {
            case .daily:
                session = try model.training.startOrResumeDaily()
            case .endless(let config):
                session = try model.training.startEndless(config)
            case .results(let id):
                finishedSessionID = id
                return
            }
            self.session = session
            isEndless = session.mode == .endless
            if session.phase == .completed {
                left = true
                finishedSessionID = session.id
                return
            }
            if isEndless {
                endlessConfig = session.config
                let config = session.config
                model.updateSettings { $0.lastEndlessConfig = config }
            }
            showCurrent()
        } catch {
            failure = "The session could not start: \(error.localizedDescription)"
        }
    }

    // MARK: Answering

    /// Accepts only characters the answer parser accepts, then submits a correct answer by itself when that's on.
    func setAnswer(_ text: String) {
        guard !isFeedback, !isPaused else { return }
        let filtered = String(text.filter { AnswerParser.isInputChar($0, culture: model.culture) }.prefix(Self.maxAnswerLength))
        answer = filtered
        if tone == .invalid {
            tone = .none
            feedbackText = ""
        }
        if autoSubmit, let session, session.isCorrectAnswer(answer, culture: model.culture) {
            submit()
        }
    }

    func typeDigit(_ digit: String) {
        setAnswer(answer + digit)
    }

    func deleteLast() {
        guard !answer.isEmpty else { return }
        setAnswer(String(answer.dropLast()))
    }

    /// Enter from the pad, the Check button, or a hardware keyboard: resume, move on, or check.
    func enter() {
        if isPaused {
            setPaused(false)
        } else if isFeedback {
            advance()
        } else {
            submit()
        }
    }

    func submit() {
        guard let session, !isFeedback, !isPaused else { return }
        let outcome: SubmitOutcome
        do {
            outcome = try model.training.submit(session, raw: answer, responseMs: timer.elapsedMs, culture: model.culture)
        } catch {
            model.report(error)
            return
        }
        switch outcome {
        case .ignored:
            return
        case .invalid(let error):
            guard error != .empty else { return }
            tone = .invalid
            switch error {
            case .decimal: feedbackText = "That has a decimal part — enter a whole number"
            case .badGrouping: feedbackText = "Check the digit grouping"
            default: feedbackText = "Enter a whole number"
            }
            invalidCount += 1
            announce(feedbackText)
        case .recorded(let result):
            timer.stop()
            showFeedback(result)
        }
    }

    /// Moves on from feedback once the guard has passed; finishes when the session is done.
    func advance() {
        guard canAdvance, let session else { return }
        do {
            try model.training.advance(session)
        } catch {
            model.report(error)
            return
        }
        if session.phase == .completed {
            left = true
            finishedSessionID = session.id
            return
        }
        showCurrent()
    }

    func showSolution() {
        guard let session, session.phase == .feedback, let item = session.current else { return }
        if explanation == nil {
            explanation = ExplanationBuilder.build(item.problem, culture: model.culture)
        }
        isExplanationVisible = true
        canShowSteps = false
    }

    func setShowResponseTime(_ show: Bool) {
        showResponseTime = show
        model.updateSettings { $0.showResponseTime = show }
        if isFeedback, let result = session?.lastResult, result.isCorrect {
            feedbackText = correctText(result)
        }
    }

    // MARK: Pause and leave

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            timer.pause(.overlay)
        } else {
            timer.resume(.overlay)
        }
    }

    /// The app went to the background or came back.
    func setActive(_ active: Bool) {
        if active {
            timer.resume(.inactive)
        } else {
            timer.pause(.inactive)
            saveActiveTime()
        }
    }

    /// The difficulty sheet stops the clock while it is open.
    func setPickerOpen(_ open: Bool) {
        if open {
            timer.pause(.overlay)
        } else if !isPaused {
            timer.resume(.overlay)
        }
    }

    /// Saves the active time; ends an endless session. Safe to call more than once.
    func leave() {
        guard !left, let session else { return }
        left = true
        if session.phase == .awaitingAnswer {
            session.addActiveTime(timer.elapsedMs)
        }
        timer.stop()
        do {
            if session.mode == .endless {
                try model.training.endSession(session)
            } else {
                try model.training.saveActiveTime(session)
            }
        } catch {
            model.report(error)
        }
    }

    /// The pause screen's leave button: a daily set goes home (its answers are saved); endless shows results.
    func leaveFromPause() {
        guard let session else {
            model.closeLaunch()
            return
        }
        leave()
        if session.mode == .endless {
            finishedSessionID = session.id
        } else {
            model.closeLaunch()
        }
    }

    // MARK: Endless difficulty

    /// The config the difficulty sheet starts from: in adaptive mode the level the learner is on now.
    func pickerStartConfig() -> EndlessConfig {
        guard let session, session.mode == .endless else { return endlessConfig }
        var config = session.config
        if config.adaptive {
            config.startLevel = session.workingLevel
        }
        return config
    }

    func updateEndlessConfig(_ config: EndlessConfig) {
        guard let session, session.mode == .endless, config != session.config else { return }
        do {
            try model.training.updateEndlessConfig(session, config: config)
        } catch {
            model.report(error)
            return
        }
        endlessConfig = session.config
        model.updateSettings { $0.lastEndlessConfig = config }
        updateHeader()
    }

    // MARK: Screen state

    private func saveActiveTime() {
        guard !left, let session, session.mode == .daily else { return }
        do {
            try model.training.saveActiveTime(session)
        } catch {
            model.report(error)
        }
    }

    private func showCurrent() {
        guard let session, let item = session.current else { return }
        answer = ""
        isFeedback = false
        tone = .none
        givenText = ""
        feedbackText = ""
        expectedText = ""
        explanation = nil
        isExplanationVisible = false
        canShowSteps = false
        shownVersion += 1
        questionNumber += 1
        problemText = MathFormat.problem(item.problem, culture: model.culture)
        problemSpoken = MathFormat.spoken(item.problem, culture: model.culture)
        switch item.slot {
        case .warmup: slotLabel = "Warm-up"
        case .challenge: slotLabel = "Challenge"
        case .review: slotLabel = "Review"
        default: slotLabel = item.problem.drill.map(SkillAreas.drillLabel) ?? ""
        }
        updateHeader()
        timer.restart()
    }

    private func showFeedback(_ result: AttemptResult) {
        feedbackShownAt = ProcessInfo.processInfo.systemUptime
        shownVersion += 1
        let version = shownVersion
        isFeedback = true
        givenText = MathFormat.n(result.given)
        if result.isCorrect {
            tone = .correct
            feedbackText = correctText(result)
            expectedText = ""
            announce(feedbackText)
        } else {
            tone = .wrong
            feedbackText = ""
            expectedText = "Answer \(MathFormat.n(result.expected))"
            announce("Not quite. \(expectedText)")
            if model.settings.autoShowSolution {
                showSolution()
            } else {
                canShowSteps = true
            }
        }

        MathSound.play(
            result.isCorrect ? .correct : .incorrect,
            thenComplete: result.sessionCompleted,
            enabled: model.settings.soundEnabled
        )
        if result.sessionCompleted {
            Task { await model.rescheduleReminder() }
        }

        updateHeader()

        if result.isCorrect, autoSubmit {
            Task { [weak self] in
                try? await Task.sleep(for: Self.autoAdvanceDelay)
                guard let self, version == self.shownVersion, !self.left, self.isFeedback, !self.isPaused,
                      !self.isExplanationVisible else { return }
                self.advance()
            }
        }

        if let levelUp = result.levelUp {
            showLevelUp("Level \(levelUp.newLevel) unlocked")
        }
    }

    private func showLevelUp(_ text: String) {
        levelUpVersion += 1
        let version = levelUpVersion
        levelUpText = text
        announce(text)
        Task { [weak self] in
            try? await Task.sleep(for: Self.levelUpVisibleFor)
            guard let self, version == self.levelUpVersion else { return }
            self.levelUpText = nil
        }
    }

    private func correctText(_ result: AttemptResult) -> String {
        guard isEndless, showResponseTime else { return "Correct" }
        return "Correct · \(MathFormat.seconds(result.responseMs))"
    }

    private func updateHeader() {
        guard let session else { return }
        if session.mode == .daily {
            modeLabel = "Daily practice"
            segments = (0..<session.total).map { index in
                switch session.results[index] {
                case true?: .correct
                case false?: .wrong
                case nil: index == session.currentIndex ? .current : .upcoming
                }
            }
            progressText = "\(min(session.currentIndex + 1, session.total)) of \(session.total)"
            return
        }

        let config = session.config
        if let drill = config.drill {
            modeLabel = "Endless · \(SkillAreas.drillLabel(drill))"
        } else if config.adaptive {
            modeLabel = "Endless · Adaptive · L\(session.workingLevel)"
        } else {
            modeLabel = "Endless · Level \(config.startLevel)"
        }
        let accuracy = session.solved == 0 ? MathFormat.none : MathFormat.percent(Double(session.correct) / Double(session.solved))
        endlessStatsText = "\(MathFormat.n(session.solved)) solved · \(accuracy) · streak \(session.currentStreak)"
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
