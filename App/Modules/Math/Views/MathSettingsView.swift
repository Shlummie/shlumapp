import CoreTransferable
import MathCore
import SwiftUI
import UniformTypeIdentifiers

/// Practice options, the daily reminder, and progress export, import, and reset.
struct MathSettingsView: View {
    let model: MathModel

    @State private var importing = false
    @State private var pendingImport: Data?
    @State private var confirmingImport = false
    @State private var confirmingReset = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                practiceSection
                reminderSection
                dataSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .disabled(busy)
            .mathScreen("Settings")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                readImport(url)
            case .failure(let error):
                model.errorMessage = "The file could not open: \(error.localizedDescription)"
            }
        }
        .alert("Import progress", isPresented: $confirmingImport, presenting: pendingImport) { data in
            Button("Replace", role: .destructive) {
                pendingImport = nil
                run { await model.importProgress(data) }
            }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: { _ in
            Text("Replace your current progress? A backup is saved first.")
        }
        .alert("Reset progress", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) {
                run { await model.resetProgress() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Delete all sessions, answers, and level progress? A backup is saved first. Your settings stay.")
        }
        .task { await model.rescheduleReminderIfStale() }
    }

    // MARK: Sections

    private var practiceSection: some View {
        Section {
            Picker("Daily questions", selection: Binding(
                get: { model.settings.dailyQuestionCount },
                set: { count in
                    model.updateSettings { $0.dailyQuestionCount = count }
                    Task { await model.rescheduleReminder() }
                }
            )) {
                ForEach(AppSettings.dailyQuestionCounts, id: \.self) { count in
                    Text("\(count)").tag(count)
                }
            }
            toggle(
                "Enter correct answers automatically",
                detail: "A correct answer goes in as soon as you type it, and the next question follows. A wrong answer still needs Check.",
                value: \.autoSubmitCorrect
            )
            toggle(
                "Number pad",
                detail: "Show a number pad during practice instead of the keyboard.",
                value: \.showNumberPad
            )
            toggle(
                "Show the steps automatically",
                detail: "Open the worked steps after every wrong answer.",
                value: \.autoShowSolution
            )
            toggle(
                "Show response time",
                detail: "Endless mode shows how long each correct answer took.",
                value: \.showResponseTime
            )
            toggle(
                "Sound",
                detail: "Short tones for correct, wrong, and a finished set.",
                value: \.soundEnabled
            )
        } header: {
            Text("Practice")
        } footer: {
            Text("Daily questions apply to tomorrow's set, or today's if you have not started it.")
        }
        .listRowBackground(Blend.surface)
    }

    private var reminderSection: some View {
        Section {
            Toggle("Daily reminder", isOn: Binding(
                get: { model.settings.reminderEnabled },
                set: { enabled in run { await model.setReminderEnabled(enabled) } }
            ))
            .accessibilityIdentifier("math.settings.reminder")
            if model.settings.reminderEnabled {
                DatePicker("Time", selection: Binding(
                    get: { reminderDate },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        let time = TimeOnly(hour: parts.hour ?? 19, minute: parts.minute ?? 0)
                        run { await model.setReminderTime(time) }
                    }
                ), displayedComponents: .hourAndMinute)
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text(model.reminderStatus)
        }
        .listRowBackground(Blend.surface)
    }

    private var dataSection: some View {
        Section {
            ShareLink(
                item: MathProgressExport(model: model),
                preview: SharePreview("Mentalmather progress", image: Image(systemName: "doc.text"))
            ) {
                settingsRow("Export progress", detail: "Save all progress and settings to a JSON file.", symbol: "square.and.arrow.up")
            }
            Button {
                importing = true
            } label: {
                settingsRow(
                    "Import progress",
                    detail: "Replace your progress with an export file, such as one from the PC. A backup is saved first.",
                    symbol: "square.and.arrow.down"
                )
            }
            Button(role: .destructive) {
                confirmingReset = true
            } label: {
                settingsRow(
                    "Reset progress",
                    detail: "Delete all sessions and level progress. A backup is saved first.",
                    symbol: "trash",
                    tint: Blend.loss
                )
            }
        } header: {
            Text("Data")
        }
        .listRowBackground(Blend.surface)
    }

    private var aboutSection: some View {
        Section {
            BlendInfoRow(label: "Mentalmather", value: "Version \(MathModel.appVersion)")
        } header: {
            Text("About")
        } footer: {
            Text("Mental multiplication practice. Works offline; your data stays on this iPhone.")
        }
        .listRowBackground(Blend.surface)
    }

    // MARK: Pieces

    private var reminderDate: Date {
        let time = model.settings.reminderTime
        return Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
    }

    private func toggle(_ title: String, detail: String, value: WritableKeyPath<AppSettings, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { model.settings[keyPath: value] },
            set: { on in model.updateSettings { $0[keyPath: value] = on } }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(Blend.text)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func settingsRow(_ title: String, detail: String, symbol: String, tint: Color? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint ?? Blend.text)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(tint ?? Blend.text)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(minHeight: Blend.minTarget)
        .contentShape(Rectangle())
    }

    private func readImport(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            pendingImport = try Data(contentsOf: url)
            confirmingImport = true
        } catch {
            model.errorMessage = "The file could not be read: \(error.localizedDescription)"
        }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        busy = true
        Task {
            await work()
            busy = false
        }
    }
}

/// The export file for ShareLink. The JSON is written when the share sheet asks for it.
struct MathProgressExport: Transferable {
    let model: MathModel

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { export in
            let url = try await export.model.exportFile()
            return SentTransferredFile(url)
        }
    }
}
