import ChecklistCore
import SwiftUI
import UIKit

/// The reminder switch, notification permission, reminder time, and completed tasks.
struct ChecklistSettingsView: View {
    let module: ChecklistModule
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var requesting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Reminders", isOn: remindersEnabled)
                        .accessibilityIdentifier("checklist.settings.reminders")
                    if module.checklist.settings.remindersEnabled {
                        LabeledContent("Notifications") {
                            Text(module.permission.title)
                                .foregroundStyle(permissionColor)
                        }
                        switch module.permission {
                        case .notDetermined:
                            Button {
                                requestPermission()
                            } label: {
                                Label("Allow notifications", systemImage: "bell.badge")
                            }
                            .buttonStyle(.blendPrimary)
                            .disabled(requesting)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        case .denied:
                            Button {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                    openURL(url)
                                }
                            } label: {
                                Label("Open iOS Settings", systemImage: "gear")
                            }
                        case .allowed, .unknown:
                            EmptyView()
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    if module.checklist.settings.remindersEnabled {
                        Text(permissionFooter)
                    } else {
                        Text("Off: Checklist sends no notifications.")
                    }
                }
                .listRowBackground(Blend.surface)

                Section {
                    DatePicker("Reminder time", selection: reminderTime, displayedComponents: .hourAndMinute)
                } footer: {
                    Text("Tasks with a date but no time remind you at this time. Snoozing until tomorrow also uses it.")
                }
                .listRowBackground(Blend.surface)

                Section {
                    Toggle("Show completed tasks", isOn: showCompleted)
                        .accessibilityIdentifier("checklist.settings.showCompleted")
                } header: {
                    Text("Completed")
                } footer: {
                    Text("Shows what you finished today on the home, and recent ones under All tasks, where you can mark them not done.")
                }
                .listRowBackground(Blend.surface)

                Section {
                    LabeledContent("Completed items kept") {
                        Text("\(module.checklist.history.count)")
                            .monospacedDigit()
                            .foregroundStyle(Blend.muted)
                    }
                } footer: {
                    Text("The newest \(Checklist.historyLimit.formatted()) completions are kept, shown or not.")
                }
                .listRowBackground(Blend.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Blend.ground.ignoresSafeArea())
            .navigationTitle("Checklist Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                await module.refreshPermission()
            }
        }
        .presentationBackground(Blend.ground)
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                let calendar = module.calendar
                return ChecklistDay(module.now, calendar: calendar).date(at: module.checklist.settings.reminderTime, in: calendar)
            },
            set: { date in
                module.setReminderTime(ChecklistTime(date, calendar: module.calendar))
            }
        )
    }

    private var remindersEnabled: Binding<Bool> {
        Binding(
            get: { module.checklist.settings.remindersEnabled },
            set: { module.setRemindersEnabled($0) }
        )
    }

    private var showCompleted: Binding<Bool> {
        Binding(
            get: { module.checklist.settings.showCompleted },
            set: { module.setShowCompleted($0) }
        )
    }

    private var permissionColor: Color {
        switch module.permission {
        case .allowed: Blend.gain
        case .denied: Blend.loss
        case .notDetermined, .unknown: Blend.muted
        }
    }

    private var permissionFooter: String {
        switch module.permission {
        case .unknown:
            "Checking whether shlumapp may send reminders."
        case .notDetermined:
            "Reminders arrive with Done and Snooze buttons, so you can handle a task without opening the app."
        case .denied:
            "Reminders are off for shlumapp. Turn on notifications in iOS Settings to get them."
        case .allowed:
            "Reminders arrive with Done and Snooze buttons, so you can handle a task without opening the app."
        }
    }

    private func requestPermission() {
        requesting = true
        Task {
            await module.requestNotificationPermission()
            requesting = false
        }
    }
}
