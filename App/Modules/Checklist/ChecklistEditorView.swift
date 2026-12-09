import ChecklistCore
import SwiftUI

/// New or existing task: title, notes, date with optional time, reminders, priority and repeat.
struct ChecklistEditorView: View {
    private enum RepeatKind: String, CaseIterable, Identifiable {
        case never, daily, weekly, everyDays

        var id: String { rawValue }

        var title: String {
            switch self {
            case .never: "Never"
            case .daily: "Daily"
            case .weekly: "Weekly"
            case .everyDays: "Every few days"
            }
        }
    }

    let module: ChecklistModule
    private let original: ChecklistTask?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var title: String
    @State private var notes: String
    @State private var hasDate: Bool
    @State private var day: Date
    @State private var hasTime: Bool
    @State private var time: Date
    @State private var priority: ChecklistPriority
    @State private var timeFrame: ChecklistTimeFrame
    @State private var repeatKind: RepeatKind
    @State private var weekdays: Set<ChecklistWeekday>
    @State private var interval: Int
    @State private var remind: Bool
    @State private var errorText: String?
    @State private var confirmingDelete = false
    @FocusState private var titleFocused: Bool

    init(module: ChecklistModule, task: ChecklistTask?, initialTitle: String) {
        self.module = module
        original = task
        let calendar = module.calendar
        let now = module.now
        let noon = ChecklistTime(hour: 12, minute: 0)
        let due = task?.due
        _title = State(initialValue: task?.title ?? initialTitle)
        _notes = State(initialValue: task?.notes ?? "")
        _hasDate = State(initialValue: task == nil || due != nil)
        _day = State(initialValue: (due?.day ?? ChecklistDay(now, calendar: calendar)).date(at: noon, in: calendar))
        _hasTime = State(initialValue: due?.time != nil)
        let defaultTime = Self.nextWholeHour(after: now, calendar: calendar)
        _time = State(initialValue: ChecklistDay(now, calendar: calendar).date(at: due?.time ?? defaultTime, in: calendar))
        _priority = State(initialValue: task?.priority ?? .normal)
        _timeFrame = State(initialValue: task?.timeFrame ?? .whenever)
        _remind = State(initialValue: task?.remindersEnabled ?? true)
        let rule = task?.repeatRule ?? .never
        switch rule {
        case .never:
            _repeatKind = State(initialValue: .never)
            _weekdays = State(initialValue: [])
            _interval = State(initialValue: 2)
        case .daily:
            _repeatKind = State(initialValue: .daily)
            _weekdays = State(initialValue: [])
            _interval = State(initialValue: 2)
        case .weekly(let days):
            _repeatKind = State(initialValue: .weekly)
            _weekdays = State(initialValue: days)
            _interval = State(initialValue: 2)
        case .everyDays(let count):
            _repeatKind = State(initialValue: count == 1 ? .daily : .everyDays)
            _weekdays = State(initialValue: [])
            _interval = State(initialValue: max(2, count))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title, axis: .vertical)
                        .font(.body)
                        .focused($titleFocused)
                        .accessibilityIdentifier("checklist.editor.title")
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...8)
                }
                .listRowBackground(Blend.surface)

                whenSection
                timeFrameSection
                prioritySection
                repeatSection

                if let original {
                    Section {
                        if original.repeatRule.isRepeating {
                            Button {
                                module.skip(original.id)
                                dismiss()
                            } label: {
                                Label("Skip this occurrence", systemImage: "forward.end")
                            }
                        }
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            Label("Delete task", systemImage: "trash")
                                .foregroundStyle(Blend.loss)
                        }
                    }
                    .listRowBackground(Blend.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Blend.ground.ignoresSafeArea())
            .foregroundStyle(Blend.text)
            .navigationTitle(original == nil ? "New Task" : "Edit Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(trimmedTitle.isEmpty)
                        .accessibilityIdentifier("checklist.editor.save")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let errorText {
                    BlendBanner(kind: .error, message: errorText) { self.errorText = nil }
                        .padding(.bottom, 8)
                }
            }
            .confirmationDialog(
                "Delete \(original?.title ?? "task")?",
                isPresented: $confirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let original {
                        dismiss()
                        module.delete(original.id)
                    }
                }
            } message: {
                Text(original?.repeatRule.isRepeating == true
                    ? "This removes the task and all its future repeats. Its completed history stays."
                    : "Its completed history stays.")
            }
            .onAppear {
                if original == nil, title.isEmpty { titleFocused = true }
            }
        }
        .presentationBackground(Blend.ground)
    }

    // MARK: Sections

    private var whenSection: some View {
        Section {
            Toggle("Date", isOn: animated($hasDate))
                .disabled(repeatKind != .never)
            if hasDate {
                DatePicker("Day", selection: $day, displayedComponents: .date)
                HStack(spacing: 8) {
                    Button("Today") { setDay(offset: 0) }
                    Button("Tomorrow") { setDay(offset: 1) }
                    Button("Next week") { setDay(offset: 7) }
                }
                .buttonStyle(.blendQuiet)
                Toggle("Time", isOn: animated($hasTime))
                if hasTime {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                }
            }
            Toggle("Remind me", isOn: $remind)
                .accessibilityIdentifier("checklist.editor.remind")
        } header: {
            Text("When")
        } footer: {
            if !whenFooter.isEmpty {
                Text(whenFooter)
            }
        }
        .listRowBackground(Blend.surface)
    }

    private var whenFooter: String {
        var lines: [String] = []
        if repeatKind != .never {
            lines.append("Repeating tasks always have a date.")
        } else if hasDate, !hasTime, remind {
            lines.append("Reminds you at \(reminderTimeText) on that day.")
        } else if !hasDate {
            lines.append(remind ? "No reminder. It stays under No date until you add one." : "It stays under No date until you add one.")
        }
        if !remind {
            lines.append("This task sends no reminders.")
        } else if !module.checklist.settings.remindersEnabled {
            lines.append("Reminders are off in Checklist settings.")
        }
        return lines.joined(separator: " ")
    }

    private var timeFrameSection: some View {
        Section {
            Picker("Time of day", selection: $timeFrame) {
                ForEach(ChecklistTimeFrame.allCases, id: \.self) { frame in
                    Text(frame.title).tag(frame)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Time of day")
            .accessibilityIdentifier("checklist.editor.timeFrame")
        } header: {
            Text("Time of day")
        } footer: {
            Text("Sorts your day: Morning, Midday, Whenever, then Night.")
        }
        .listRowBackground(Blend.surface)
    }

    private var prioritySection: some View {
        Section("Priority") {
            Picker("Priority", selection: $priority) {
                ForEach(ChecklistPriority.allCases, id: \.self) { priority in
                    Text(ChecklistFormat.priorityTitle(priority)).tag(priority)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Priority")
        }
        .listRowBackground(Blend.surface)
    }

    private var repeatSection: some View {
        Section {
            Picker("Repeat", selection: animated($repeatKind)) {
                ForEach(RepeatKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .onChange(of: repeatKind) { _, kind in
                guard kind != .never else { return }
                hasDate = true
                if kind == .weekly, weekdays.isEmpty {
                    weekdays = [ChecklistDay(day, calendar: module.calendar).weekday]
                }
            }
            if repeatKind == .weekly {
                ChecklistWeekdayPicker(selection: $weekdays, calendar: module.calendar)
            }
            if repeatKind == .everyDays {
                Stepper(value: $interval, in: 2...365) {
                    Text("Every \(interval) days")
                        .monospacedDigit()
                }
            }
        } header: {
            Text("Repeat")
        } footer: {
            if repeatKind != .never {
                Text("Completing or skipping moves it to the next time. A day left unfinished isn't carried over: each new day starts fresh with that day's occurrence.")
            }
        }
        .listRowBackground(Blend.surface)
    }

    // MARK: Actions

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var reminderTimeText: String {
        let calendar = module.calendar
        return ChecklistFormat.timeText(ChecklistDay(module.now, calendar: calendar).date(at: module.checklist.settings.reminderTime, in: calendar))
    }

    private func setDay(offset: Int) {
        let calendar = module.calendar
        let target = ChecklistDay(module.now, calendar: calendar).adding(days: offset)
        day = target.date(at: ChecklistTime(hour: 12, minute: 0), in: calendar)
    }

    private func makeDraft() -> ChecklistDraft {
        let calendar = module.calendar
        let due = hasDate
            ? ChecklistDue(day: ChecklistDay(day, calendar: calendar), time: hasTime ? ChecklistTime(time, calendar: calendar) : nil)
            : nil
        let rule: ChecklistRepeat
        switch repeatKind {
        case .never: rule = .never
        case .daily: rule = .daily
        case .weekly: rule = .weekly(weekdays)
        case .everyDays: rule = .everyDays(interval)
        }
        return ChecklistDraft(title: title, notes: notes, due: due, priority: priority, timeFrame: timeFrame, repeatRule: rule, remindersEnabled: remind)
    }

    private func save() {
        do {
            try module.save(makeDraft(), for: original?.id)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func animated<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        reduceMotion ? binding : binding.animation(.default)
    }

    private static func nextWholeHour(after now: Date, calendar: Calendar) -> ChecklistTime {
        let hour = ChecklistTime(now, calendar: calendar).hour
        return ChecklistTime(hour: min(hour + 1, 23), minute: 0)
    }
}

/// Seven toggles for a weekly repeat, in the locale's week order. At least one stays on.
struct ChecklistWeekdayPicker: View {
    @Binding var selection: Set<ChecklistWeekday>
    let calendar: Calendar
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ChecklistWeekday.ordered(startingAt: calendar.firstWeekday), id: \.self) { weekday in
                let isOn = selection.contains(weekday)
                Button {
                    toggle(weekday)
                } label: {
                    Text(calendar.veryShortWeekdaySymbols[weekday.rawValue - 1])
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOn ? Blend.ground : Blend.text)
                        .frame(maxWidth: .infinity, minHeight: Blend.minTarget)
                        .background(
                            isOn ? accent : Blend.raised,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[weekday.rawValue - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func toggle(_ weekday: ChecklistWeekday) {
        if selection.contains(weekday) {
            guard selection.count > 1 else { return }
            selection.remove(weekday)
        } else {
            selection.insert(weekday)
        }
    }
}

/// Snooze until a chosen date and time.
struct ChecklistSnoozeSheet: View {
    let module: ChecklistModule
    let taskID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(module: ChecklistModule, taskID: UUID) {
        self.module = module
        self.taskID = taskID
        _date = State(initialValue: module.now.addingTimeInterval(2 * 3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Remind me", selection: $date, in: module.now..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.graphical)
                } footer: {
                    if let task = module.checklist.task(taskID) {
                        Text("Reminds you about \(task.title) at this time. It stays on your list until you complete it.")
                    }
                }
                .listRowBackground(Blend.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Blend.ground.ignoresSafeArea())
            .navigationTitle("Snooze Until")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Snooze") {
                        module.snooze(taskID, .until(date))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Blend.ground)
    }
}
