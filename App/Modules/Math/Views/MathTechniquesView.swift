import MathCore
import SwiftUI

/// The technique catalog: what each method is, when to use it, a worked example, and "Practice this".
struct MathTechniquesView: View {
    let model: MathModel

    var body: some View {
        NavigationStack {
            List(TechniqueCatalog.all, id: \.id) { technique in
                NavigationLink(value: technique.id) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(technique.title)
                            .font(.headline)
                            .foregroundStyle(Blend.text)
                        Text(technique.summary)
                            .font(.subheadline)
                            .foregroundStyle(Blend.muted)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Blend.surface)
            }
            .scrollContentBackground(.hidden)
            .mathScreen("Techniques")
            .navigationDestination(for: TechniqueId.self) { id in
                MathTechniqueDetailView(model: model, technique: TechniqueCatalog.get(id))
            }
        }
    }
}

private struct MathTechniqueDetailView: View {
    let model: MathModel
    let technique: Technique
    @Environment(\.moduleAccent) private var accent

    private var practiceTitle: String {
        if let drill = technique.practice.drill {
            return "Practice this · \(SkillAreas.drillLabel(drill))"
        }
        return "Practice this · Adaptive"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(technique.summary)
                    .font(.body)
                    .foregroundStyle(Blend.text)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 8) {
                    BlendSectionHeading(title: "When to use it")
                    Text(technique.whenToUse)
                        .font(.body)
                        .foregroundStyle(Blend.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .blendCard()

                VStack(alignment: .leading, spacing: 10) {
                    BlendSectionHeading(title: "Key ideas")
                    ForEach(Array(technique.keyIdeas.enumerated()), id: \.offset) { _, idea in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle()
                                .fill(accent)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(idea)
                                .font(.body)
                                .foregroundStyle(Blend.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .blendCard()

                VStack(alignment: .leading, spacing: 12) {
                    BlendSectionHeading(title: "Worked example")
                    Text(MathFormat.problem(technique.example, culture: model.culture))
                        .font(.system(.title, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Blend.text)
                        .accessibilityLabel(MathFormat.spoken(technique.example, culture: model.culture))
                    MathExplanationView(explanation: ExplanationBuilder.build(technique.example, culture: model.culture))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)

                Button(practiceTitle) {
                    let target = technique.practice
                    model.startEndless(EndlessConfig(
                        adaptive: true,
                        startLevel: model.training.progressionLevel,
                        drill: target.drill,
                        shortcutFilter: target.filter
                    ))
                }
                .buttonStyle(.blendPrimary)
            }
            .padding(Blend.pad)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .blendScreen()
        .navigationTitle(technique.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
