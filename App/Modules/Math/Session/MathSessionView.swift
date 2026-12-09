import MathCore
import SwiftUI

/// Focus mode: the session, then its results, in one full-screen cover over the tabs.
struct MathFlowView: View {
    let model: MathModel
    let launch: MathLaunch

    @State private var controller: MathSessionController?
    @State private var resultsID: UUID?

    var body: some View {
        Group {
            if let resultsID {
                MathResultsView(model: model, sessionID: resultsID) { config in
                    startEndless(config)
                }
            } else if let controller {
                MathSessionView(controller: controller)
                    .onChange(of: controller.finishedSessionID) { _, id in
                        if let id {
                            model.progressChanged()
                            resultsID = id
                        }
                    }
            } else {
                BlendLoadingView()
            }
        }
        .blendScreen()
        .onAppear {
            guard controller == nil, resultsID == nil else { return }
            begin(launch.kind)
        }
    }

    private func begin(_ kind: MathLaunchKind) {
        let controller = MathSessionController(model: model)
        controller.start(kind)
        if let id = controller.finishedSessionID {
            resultsID = id
        }
        self.controller = controller
    }

    private func startEndless(_ config: EndlessConfig) {
        resultsID = nil
        begin(.endless(config))
    }
}

/// One question at a time: the problem, the answer, feedback with the worked steps, and the number pad.
struct MathSessionView: View {
    @Bindable var controller: MathSessionController

    @Environment(\.moduleAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var answerFocused: Bool
    @State private var showingDifficulty = false

    var body: some View {
        NavigationStack {
            Group {
                if let failure = controller.failure {
                    BlendEmptyState(symbol: "exclamationmark.triangle", title: "Session unavailable", message: failure) {
                        Button("Back") { controller.model.closeLaunch() }
                            .buttonStyle(.blendQuiet)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    content
                }
            }
            .blendScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbarBackground(Blend.ground, for: .navigationBar)
        }
        .overlay {
            if controller.isPaused {
                pauseOverlay
            }
        }
        .overlay(alignment: .top) {
            if let text = controller.levelUpText {
                levelUpPill(text)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.levelUpText)
        .sheet(isPresented: $showingDifficulty, onDismiss: { controller.setPickerOpen(false) }) {
            MathSessionDifficultySheet(controller: controller)
        }
        .onChange(of: scenePhase) { _, phase in
            controller.setActive(phase == .active)
        }
        .onChange(of: controller.questionNumber) { _, _ in
            if !controller.showNumberPad { answerFocused = true }
        }
        .onDisappear { controller.leave() }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                controller.setPaused(true)
            } label: {
                Image(systemName: "pause.fill")
                    .minimumControlSize()
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Pause")
            .accessibilityIdentifier("math.session.pause")
        }
        ToolbarItem(placement: .principal) {
            if controller.isEndless {
                Button {
                    controller.setPickerOpen(true)
                    showingDifficulty = true
                } label: {
                    HStack(spacing: 6) {
                        Text(controller.modeLabel)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .minimumControlSize()
                }
                .accessibilityLabel("\(controller.modeLabel). Change difficulty")
            } else {
                Text(controller.modeLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Blend.text)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if !controller.isEndless {
                Text(controller.progressText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Blend.muted)
                    .accessibilityLabel("Question \(controller.progressText)")
            }
        }
    }

    // MARK: Content

    private var content: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Blend.pad)
                .padding(.top, 4)
            ScrollView {
                VStack(spacing: 16) {
                    problem
                    answerArea
                    feedback
                }
                .padding(Blend.pad)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.never)
            if controller.showNumberPad {
                MathNumberPad(
                    enterTitle: controller.enterTitle,
                    enterLabel: controller.enterLabel,
                    digitsEnabled: !controller.isFeedback,
                    onDigit: controller.typeDigit,
                    onDelete: controller.deleteLast,
                    onEnter: controller.enter
                )
                .padding(.horizontal, Blend.pad)
                .padding(.bottom, 8)
                .frame(maxWidth: 480)
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if controller.isEndless {
            HStack {
                Text(controller.endlessStatsText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Blend.muted)
                Spacer()
                Toggle(isOn: Binding(
                    get: { controller.showResponseTime },
                    set: { controller.setShowResponseTime($0) }
                )) {
                    Image(systemName: "stopwatch")
                        .accessibilityLabel("Show response time")
                }
                .toggleStyle(.button)
                .minimumControlSize()
            }
        } else {
            HStack(spacing: controller.segments.count > 20 ? 1 : 3) {
                ForEach(Array(controller.segments.enumerated()), id: \.offset) { _, segment in
                    Capsule()
                        .fill(color(for: segment))
                        .frame(height: 6)
                }
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Question \(controller.progressText)")
        }
    }

    private func color(for segment: MathSessionController.Segment) -> Color {
        switch segment {
        case .correct: Blend.gain
        case .wrong: Blend.loss
        case .current: accent
        case .upcoming: Blend.raised
        }
    }

    private var problem: some View {
        VStack(spacing: 10) {
            if !controller.slotLabel.isEmpty {
                Text(controller.slotLabel)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(accent)
            }
            Text(controller.problemText)
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(Blend.text)
                .accessibilityLabel(controller.problemSpoken)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("math.session.problem")
                .id(controller.questionNumber)
                .transition(reduceMotion ? .identity : .asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .opacity
                ))
        }
        .padding(.top, 24)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controller.questionNumber)
    }

    @ViewBuilder
    private var answerArea: some View {
        if controller.isFeedback {
            HStack(spacing: 10) {
                Image(systemName: controller.tone == .correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(controller.tone == .correct ? Blend.gain : Blend.loss)
                    .font(.title2)
                    .accessibilityHidden(true)
                Text(controller.givenText)
                    .font(.title.weight(.semibold).monospacedDigit())
                    .strikethrough(controller.tone == .wrong, color: Blend.loss)
                    .foregroundStyle(controller.tone == .wrong ? Blend.muted : Blend.text)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You answered \(controller.givenText)")
        } else if controller.showNumberPad {
            Text(controller.answer.isEmpty ? "Answer" : controller.answer)
                .font(.title.weight(.semibold).monospacedDigit())
                .foregroundStyle(controller.answer.isEmpty ? Blend.faint : Blend.text)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Blend.raised, in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous))
                .overlay(answerBorder)
                .modifier(MathShake(animatableData: reduceMotion ? 0 : CGFloat(controller.invalidCount)))
                .animation(reduceMotion ? nil : .linear(duration: 0.26), value: controller.invalidCount)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(controller.problemSpoken), answer")
                .accessibilityValue(controller.answer.isEmpty ? "Empty" : controller.answer)
                .accessibilityIdentifier("math.session.answer")
        } else {
            VStack(spacing: 12) {
                TextField("Answer", text: Binding(
                    get: { controller.answer },
                    set: { controller.setAnswer($0) }
                ))
                .keyboardType(.numberPad)
                .font(.title.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.center)
                .focused($answerFocused)
                .onSubmit { controller.enter() }
                .blendField()
                .overlay(answerBorder)
                .modifier(MathShake(animatableData: reduceMotion ? 0 : CGFloat(controller.invalidCount)))
                .animation(reduceMotion ? nil : .linear(duration: 0.26), value: controller.invalidCount)
                .accessibilityLabel("\(controller.problemSpoken), answer")
                .accessibilityIdentifier("math.session.answer")
                .onAppear { answerFocused = true }
                Button(controller.enterTitle) { controller.enter() }
                    .buttonStyle(.blendPrimary)
                    .accessibilityLabel(controller.enterLabel)
            }
        }
    }

    private var answerBorder: some View {
        RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous)
            .strokeBorder(controller.tone == .invalid ? Blend.warning : accent.opacity(0.6), lineWidth: 1.5)
    }

    @ViewBuilder
    private var feedback: some View {
        VStack(spacing: 10) {
            if controller.tone == .invalid || controller.tone == .correct {
                Text(controller.feedbackText)
                    .font(.headline)
                    .foregroundStyle(controller.tone == .invalid ? Blend.warning : Blend.gain)
                    .multilineTextAlignment(.center)
            }
            if controller.tone == .wrong {
                Text(controller.expectedText)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Blend.text)
            }
            if controller.canShowSteps {
                Button("Show steps") { controller.showSolution() }
                    .buttonStyle(.blendQuiet)
            }
            if controller.isExplanationVisible, let explanation = controller.explanation {
                MathExplanationView(explanation: explanation)
            }
            if controller.isFeedback && !controller.showNumberPad {
                Button(controller.enterTitle) { controller.enter() }
                    .buttonStyle(.blendPrimary)
                    .accessibilityLabel(controller.enterLabel)
                    .accessibilityIdentifier("math.session.next")
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Overlays

    private var pauseOverlay: some View {
        ZStack {
            Blend.ground.opacity(0.94).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Paused")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Blend.text)
                    .accessibilityAddTraits(.isHeader)
                Text(controller.pauseCaption)
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
                    .multilineTextAlignment(.center)
                Button("Resume") { controller.setPaused(false) }
                    .buttonStyle(.blendPrimary)
                    .accessibilityIdentifier("math.session.resume")
                Button(controller.pauseLeaveTitle) { controller.leaveFromPause() }
                    .buttonStyle(.blendControl)
                    .accessibilityIdentifier("math.session.leave")
            }
            .padding(24)
            .frame(maxWidth: 420)
        }
        .accessibilityAddTraits(.isModal)
    }

    private func levelUpPill(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.up.circle.fill")
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Blend.text)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(Blend.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(accent.opacity(0.5), lineWidth: 1))
        .padding(.top, 56)
    }
}

/// Horizontal shake for an invalid answer.
private struct MathShake: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 7 * sin(animatableData * .pi * 4), y: 0))
    }
}

/// The endless difficulty sheet. Changes apply from the next problem.
private struct MathSessionDifficultySheet: View {
    let controller: MathSessionController
    @State private var config: EndlessConfig
    @State private var levels: [LevelStat] = []
    @Environment(\.dismiss) private var dismiss

    init(controller: MathSessionController) {
        self.controller = controller
        _config = State(initialValue: controller.pickerStartConfig())
    }

    var body: some View {
        NavigationStack {
            Form {
                MathDifficultyPicker(config: $config, levels: levels)
            }
            .scrollContentBackground(.hidden)
            .background(Blend.ground)
            .navigationTitle("Difficulty")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            levels = (try? controller.model.training.getLevelOverview()) ?? []
        }
        .onChange(of: config) { _, newValue in
            controller.updateEndlessConfig(newValue)
        }
    }
}
