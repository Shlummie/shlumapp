import ChecklistCore
import SwiftUI

/// The Checklist tool's whole UI.
struct ChecklistRootView: View {
    let module: ChecklistModule

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Checklist")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        ModuleHomeButton()
                    }
                }
        }
        .task {
            module.loadIfNeeded()
            while !Task.isCancelled {
                module.refreshClock()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch module.phase {
        case .idle:
            BlendLoadingView(label: "Opening your checklist")
                .blendScreen()
        case .failed(let message, let canStartFresh):
            ScrollView {
                BlendEmptyState(
                    symbol: "exclamationmark.triangle",
                    title: "Your checklist couldn't be opened",
                    message: message
                ) {
                    VStack(spacing: 10) {
                        Button("Try again", action: module.retryLoad)
                            .buttonStyle(.blendControl)
                        if canStartFresh {
                            Button("Start a new checklist", action: module.startFresh)
                                .buttonStyle(.blendDanger)
                            Text("The unreadable file is kept beside the new one.")
                                .font(.footnote)
                                .foregroundStyle(Blend.muted)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            }
            .blendScreen()
        case .ready:
            ChecklistListView(module: module, scope: .today)
        }
    }
}

/// What the list presents as a sheet.
private enum ChecklistSheet: Identifiable {
    case newTask(title: String)
    /// Holds the task as it was when the editor opened, so the sheet keeps its content even if
    /// the task is completed or deleted while it is open.
    case edit(ChecklistTask)
    case snoozeUntil(UUID)
    case settings

    var id: String {
        switch self {
        case .newTask: "new"
        case .edit(let task): "edit-\(task.id.uuidString)"
        case .snoozeUntil(let id): "snooze-\(id.uuidString)"
        case .settings: "settings"
        }
    }
}

/// Which tasks a list shows.
private enum ChecklistListScope {
    /// The home: today's tasks, and what was completed today when completed tasks are shown.
    case today
    /// Every open task and the recent completions, with search.
    case all
}

private struct ChecklistListView: View {
    let module: ChecklistModule
    let scope: ChecklistListScope
    @State private var query = ""
    @State private var newTitle = ""
    @State private var sheet: ChecklistSheet?
    @State private var snoozeTarget: ChecklistTask?
    @State private var showsAllTasks = false
    @FocusState private var quickAddFocused: Bool
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        switch scope {
        case .today:
            list
                .navigationDestination(isPresented: $showsAllTasks) {
                    ChecklistListView(module: module, scope: .all)
                        .navigationTitle("All tasks")
                }
        case .all:
            list
                .searchable(text: $query, prompt: "Search tasks and notes")
        }
    }

    private var list: some View {
        let sections = scope == .today
            ? module.checklist.todaySections(now: module.now, calendar: module.calendar)
            : module.checklist.sections(now: module.now, calendar: module.calendar, matching: query)
        return List {
            Section {
                quickAddRow
            }
            .listRowBackground(Blend.surface)

            if sections.isEmpty {
                emptyRow
            }

            ForEach(ChecklistGroup.allCases, id: \.self) { group in
                let tasks = sections.tasks(in: group)
                if !tasks.isEmpty {
                    Section {
                        ForEach(tasks) { task in
                            taskRow(task)
                        }
                    } header: {
                        sectionHeader(group.title, count: tasks.count)
                    }
                }
            }

            if !sections.done.isEmpty {
                Section {
                    ForEach(sections.done) { record in
                        doneRow(record)
                    }
                } header: {
                    sectionHeader(scope == .today ? "Done today" : "Done", count: nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Blend.ground.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if scope == .today {
                    Button {
                        showsAllTasks = true
                    } label: {
                        Image(systemName: "list.bullet")
                            .minimumControlSize()
                    }
                    .accessibilityLabel("All tasks")
                    .accessibilityIdentifier("checklist.all")

                    Button {
                        sheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .minimumControlSize()
                    }
                    .accessibilityLabel("Checklist settings")
                    .accessibilityIdentifier("checklist.settings")
                }

                Button {
                    sheet = .newTask(title: "")
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .minimumControlSize()
                }
                .accessibilityLabel("New task")
                .accessibilityIdentifier("checklist.new")
            }
        }
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet)
                .environment(\.moduleAccent, accent)
                .tint(accent)
        }
        .confirmationDialog(
            snoozeTarget.map { "Snooze \($0.title)" } ?? "Snooze",
            isPresented: Binding(
                get: { snoozeTarget != nil },
                set: { if !$0 { snoozeTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: snoozeTarget
        ) { task in
            snoozeButtons(for: task)
            Button("Pick a time…") {
                sheet = .snoozeUntil(task.id)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let message = module.errorMessage {
                BlendBanner(kind: .error, message: message, dismiss: module.dismissError)
                    .padding(.bottom, 8)
            }
        }
    }

    // MARK: Rows

    private var quickAddRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            TextField("Add a task for today", text: $newTitle)
                .font(.body)
                .foregroundStyle(Blend.text)
                .submitLabel(.done)
                .focused($quickAddFocused)
                .onSubmit(quickAdd)
                .accessibilityLabel("Add a task for today")
                .accessibilityIdentifier("checklist.quickAdd")
            if !trimmedNewTitle.isEmpty {
                Button {
                    sheet = .newTask(title: trimmedNewTitle)
                    newTitle = ""
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .minimumControlSize()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Add with details")
                Button("Add", action: quickAdd)
                    .buttonStyle(.blendQuiet)
            }
        }
        .frame(minHeight: Blend.minTarget)
    }

    private var emptyRow: some View {
        Group {
            if scope == .today, completedToday {
                BlendEmptyState(
                    symbol: "checkmark.circle",
                    title: "All done today",
                    message: "Everything for today is checked off."
                )
            } else if scope == .today {
                BlendEmptyState(
                    symbol: "checklist",
                    title: "Nothing for today",
                    message: todayEmptyMessage
                )
            } else if query.isEmpty {
                BlendEmptyState(
                    symbol: "checklist",
                    title: "Nothing on your list",
                    message: "Type above to add something for today, or tap + to set a time, priority or repeat."
                )
            } else {
                BlendEmptyState(
                    symbol: "magnifyingglass",
                    title: "No matches",
                    message: module.checklist.settings.showCompleted
                        ? "Nothing in your tasks or recent completions matches \"\(query)\"."
                        : "Nothing in your tasks matches \"\(query)\"."
                )
            }
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }

    private var completedToday: Bool {
        !module.checklist.completions(on: ChecklistDay(module.now, calendar: module.calendar), calendar: module.calendar).isEmpty
    }

    /// Shown only when nothing is due today, so every open task is coming up later or has no date.
    private var todayEmptyMessage: String {
        switch module.checklist.tasks.count {
        case 0:
            "Your list is empty. Type above to add something for today, or tap + to set a time, priority or repeat."
        case 1:
            "1 task is coming up later or has no date. Find it under All tasks."
        case let count:
            "\(count) tasks are coming up later or have no date. Find them under All tasks."
        }
    }

    private func sectionHeader(_ title: String, count: Int?) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Blend.muted)
            if let count {
                Text("\(count)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Blend.faint)
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func taskRow(_ task: ChecklistTask) -> some View {
        ChecklistTaskRow(
            task: task,
            now: module.now,
            calendar: module.calendar,
            complete: { module.complete(task.id) },
            edit: { sheet = .edit(task) }
        )
        .listRowBackground(Blend.surface)
        .listRowSeparatorTint(Blend.line)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                module.complete(task.id)
            } label: {
                Label("Done", systemImage: "checkmark")
            }
            .tint(Blend.gain)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                module.delete(task.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                snoozeTarget = task
            } label: {
                Label("Snooze", systemImage: "zzz")
            }
            .tint(Blend.warning)
        }
        .contextMenu {
            Button {
                module.complete(task.id)
            } label: {
                Label("Done", systemImage: "checkmark.circle")
            }
            Button {
                sheet = .edit(task)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Menu {
                snoozeButtons(for: task)
                Button("Pick a time…") {
                    sheet = .snoozeUntil(task.id)
                }
            } label: {
                Label("Snooze", systemImage: "zzz")
            }
            if task.isSnoozed(at: module.now) {
                Button {
                    module.clearSnooze(task.id)
                } label: {
                    Label("Cancel snooze", systemImage: "bell.slash")
                }
            }
            if task.repeatRule.isRepeating {
                Button {
                    module.skip(task.id)
                } label: {
                    Label("Skip this time", systemImage: "forward.end")
                }
            }
            Divider()
            Button(role: .destructive) {
                module.delete(task.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func doneRow(_ record: ChecklistCompletion) -> some View {
        ChecklistDoneRow(
            record: record,
            now: module.now,
            calendar: module.calendar,
            undo: { module.uncomplete(record.id) }
        )
        .listRowBackground(Blend.surface)
        .listRowSeparatorTint(Blend.line)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                module.uncomplete(record.id)
            } label: {
                Label("Not done", systemImage: "arrow.uturn.backward")
            }
            .tint(Blend.warning)
        }
        .contextMenu {
            Button {
                module.uncomplete(record.id)
            } label: {
                Label("Mark not done", systemImage: "arrow.uturn.backward")
            }
        }
    }

    @ViewBuilder
    private func snoozeButtons(for task: ChecklistTask) -> some View {
        Button("10 minutes") { module.snooze(task.id, .tenMinutes) }
        Button("1 hour") { module.snooze(task.id, .oneHour) }
        Button("Tomorrow at \(reminderTimeText)") { module.snooze(task.id, .tomorrow) }
    }

    private var reminderTimeText: String {
        let time = module.checklist.settings.reminderTime
        return ChecklistFormat.timeText(ChecklistDay(module.now, calendar: module.calendar).date(at: time, in: module.calendar))
    }

    @ViewBuilder
    private func sheetContent(_ sheet: ChecklistSheet) -> some View {
        switch sheet {
        case .newTask(let title):
            ChecklistEditorView(module: module, task: nil, initialTitle: title)
        case .edit(let task):
            ChecklistEditorView(module: module, task: task, initialTitle: "")
        case .snoozeUntil(let id):
            ChecklistSnoozeSheet(module: module, taskID: id)
        case .settings:
            ChecklistSettingsView(module: module)
        }
    }

    private var trimmedNewTitle: String {
        newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func quickAdd() {
        guard !trimmedNewTitle.isEmpty else { return }
        if module.quickAdd(trimmedNewTitle) {
            newTitle = ""
        }
        quickAddFocused = true
    }
}

private struct ChecklistTaskRow: View {
    let task: ChecklistTask
    let now: Date
    let calendar: Calendar
    let complete: () -> Void
    let edit: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: complete) {
                Image(systemName: "circle")
                    .font(.title2)
                    .foregroundStyle(task.priority == .high ? Blend.warning : Blend.muted)
                    .minimumControlSize()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Mark \(task.title) done")

            Button(action: edit) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(task.title)
                            .font(.body)
                            .foregroundStyle(Blend.text)
                            .multilineTextAlignment(.leading)
                        if let detail {
                            Text(detail)
                                .font(.subheadline)
                                .foregroundStyle(detailColor)
                                .multilineTextAlignment(.leading)
                        }
                        if !task.notes.isEmpty {
                            Text(task.notes)
                                .font(.footnote)
                                .foregroundStyle(Blend.muted)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    priorityMark
                }
                .padding(.vertical, 10)
                .frame(minHeight: Blend.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityHint("Opens the task")
            .accessibilityAction(named: "Mark done", complete)
        }
    }

    private var detail: String? {
        ChecklistFormat.detailText(for: task, now: now, calendar: calendar)
    }

    private var detailColor: Color {
        task.isSnoozed(at: now) ? Blend.warning : Blend.muted
    }

    @ViewBuilder
    private var priorityMark: some View {
        switch task.priority {
        case .high:
            Image(systemName: "exclamationmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Blend.warning)
                .accessibilityHidden(true)
        case .low:
            Image(systemName: "arrow.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Blend.faint)
                .accessibilityHidden(true)
        case .normal:
            EmptyView()
        }
    }

    private var accessibilityText: String {
        var parts = [task.title]
        if let detail { parts.append(detail) }
        if task.priority != .normal { parts.append("\(ChecklistFormat.priorityTitle(task.priority)) priority") }
        if !task.notes.isEmpty { parts.append(task.notes) }
        return parts.joined(separator: ", ")
    }
}

private struct ChecklistDoneRow: View {
    let record: ChecklistCompletion
    let now: Date
    let calendar: Calendar
    let undo: () -> Void
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: undo) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(accent)
                    .minimumControlSize()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Mark \(record.title) not done")

            VStack(alignment: .leading, spacing: 3) {
                Text(record.title)
                    .font(.body)
                    .strikethrough(true, color: Blend.faint)
                    .foregroundStyle(Blend.muted)
                Text(ChecklistFormat.completedText(record.completedAt, now: now, calendar: calendar))
                    .font(.footnote)
                    .foregroundStyle(Blend.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        }
    }
}
