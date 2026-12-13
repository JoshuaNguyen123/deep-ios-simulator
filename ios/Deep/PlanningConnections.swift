import EventKit
import SwiftUI
import UserNotifications

struct CompletionAlertToggle: View {
    @EnvironmentObject private var store: JournalStore
    @Binding var enabled: Bool
    @State private var requesting = false
    var refresh: () -> Void = {}

    var body: some View {
        Toggle("Notify when finished", isOn: Binding(get: { enabled }, set: request))
            .disabled(requesting)
            .accessibilityHint("Schedules a local alert when a focus timer reaches zero")
    }

    private func request(_ value: Bool) {
        guard value else { enabled = false; refresh(); return }
        guard !requesting else { return }
        requesting = true
        Task { @MainActor in
            defer { requesting = false; refresh() }
            do {
                enabled = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                if !enabled { store.message = "Allow notifications for Deep in iPhone Settings. Your timer still keeps time." }
            } catch {
                store.message = "Deep couldn’t request notifications. Check iPhone Settings or try again."
            }
        }
    }
}

private struct CompletionAlertSettings: View {
    @Environment(\.scenePhase) private var phase
    @AppStorage("deep.focusAlerts") private var enabled = false
    @State private var status: UNAuthorizationStatus?
    @State private var sound = false
    @State private var visible = false
    @State private var revision = 0
    @State private var scheduling = false
    @State private var testStatus: String?
    @AccessibilityFocusState private var testStatusFocused: Bool
    @State private var lockScreen = false

    private func testAlert() {
        guard !scheduling else { return }
        scheduling = true
        testStatus = nil
        Task { @MainActor in
            defer { scheduling = false }
            let content = UNMutableNotificationContent()
            content.title = "Deep test notification"
            content.body = "Local alerts are working on this iPhone."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
            let request = UNNotificationRequest(identifier: FocusCompletionAlert.testIdentifier,
                                                content: content, trigger: trigger)
            do {
                try await UNUserNotificationCenter.current().add(request)
                let time = Date().addingTimeInterval(10).formatted(date: .omitted, time: .standard)
                testStatus = "Test scheduled for \(time). Check Notification Center if you miss it."
            } catch {
                testStatus = "Couldn’t schedule the test. Check notification settings and try again."
            }
        }
    }

    var body: some View {
        Section {
            CompletionAlertToggle(enabled: $enabled, refresh: { revision += 1 })
            if status == .denied {
                Text("Notifications are off for Deep. Allow them in Settings to receive alerts.")
            } else if enabled, let status, status != .notDetermined {
                if !visible {
                    Text("Choose a notification location in Settings to see timer alerts.")
                }
                if visible && !lockScreen {
                    Text("Enable Lock Screen in notification settings to see alerts while locked.")
                }
                if !sound {
                    Text("Notification sounds are off for Deep.")
                }
            }
            if enabled && status == .authorized {
                Button("Send test alert in 10 seconds", action: testAlert)
                    .disabled(scheduling)
                    .accessibilityHint("Lock your phone after tapping to test the Lock Screen. Does not change your timer.")
                if let testStatus {
                    Text(testStatus).font(.footnote).accessibilityFocused($testStatusFocused)
                }
            }
            if let status, status != .notDetermined {
                Link("Notification settings", destination: URL(string: UIApplication.openNotificationSettingsURLString)!)
            }
        } header: {
            Label("Notifications", systemImage: "bell")
        } footer: {
            Text("Completion alerts work with your iPhone locked. They don’t include task names or notes. Silent mode and Focus can silence alerts.")
        }
        .onChange(of: testStatus) { _, value in testStatusFocused = value != nil }
        .task(id: revision) {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled else { return }
            status = settings.authorizationStatus
            lockScreen = settings.lockScreenSetting == .enabled
            sound = settings.soundSetting == .enabled
            visible = settings.alertSetting == .enabled || settings.lockScreenSetting == .enabled ||
                settings.notificationCenterSetting == .enabled
        }
        .onChange(of: phase) { _, next in if next == .active { revision += 1 } }
    }
}


struct PlanningConnections: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var planning: ApplePlanning
    @Environment(\.scenePhase) private var scenePhase
    @State private var choosing = false
    @State private var requesting = false

    private var listID: String? { store.journal.reminders?.listID }

    var body: some View {
        Form {
            Section {
                if store.journal.calendarEnabled == true {
                    if !planning.hasAccess(.event) {
                        Text("Calendar access is off. Allow full access to show events in Plan.")
                        settingsLink
                    }
                    Button("Disconnect Calendar") { store.change { $0.calendarEnabled = false } }
                } else {
                    Button("Connect Calendar") {
                        request(.event) { store.change { $0.calendarEnabled = true } }
                    }
                }
            } header: {
                Label("Calendar", systemImage: "calendar")
            } footer: {
                Text("Show upcoming events and find time to focus. To schedule a task, choose Add to Calendar in its Plan menu.")
            }

            Section {
                if let listID {
                    LabeledContent("List", value: planning.lists.first { $0.id == listID }?.name ?? "Unavailable")
                    Button("Sync now") { planning.refresh(store) }.disabled(planning.syncing)
                }
                Button(listID == nil ? "Choose a list" : "Change list") {
                    request(.reminder) {
                        planning.loadLists()
                        choosing = true
                    }
                }
                if listID != nil {
                    Button("Disconnect Reminders") { store.change { $0.reminders?.listID = nil } }
                    if let issue = planning.syncProblem { Text(issue).foregroundStyle(.secondary) }
                    if !planning.hasAccess(.reminder) { settingsLink }
                }
            } header: {
                Label("Reminders", systemImage: "checklist")
            } footer: {
                Text("Sync open tasks with one list. Titles, planned dates and completion sync both ways. Anyone sharing that list can see task names. Repeating reminders stay in Reminders.")
            }

            if let issue = planning.accessProblem {
                Section {
                    Text(issue)
                    settingsLink
                }
            }
            CompletionAlertSettings()
        }
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(requesting)
        .onAppear { planning.loadLists() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { planning.loadLists() } }
        .sheet(isPresented: $choosing) {
            NavigationStack {
                List {
                    Text("Choosing a list syncs your open tasks with that account. Use a private list to keep titles to yourself.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(planning.lists) { list in
                        Button {
                            connect(list.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(list.name).foregroundStyle(.primary)
                                    Text(list.account).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if list.id == listID { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityIdentifier("reminders.list." + list.name)
                        .accessibilityAddTraits(list.id == listID ? .isSelected : [])
                    }
                    Button("Create a Deep list") {
                        if let id = planning.createList() { connect(id) }
                    }
                    if let issue = planning.accessProblem { Text(issue).foregroundStyle(.secondary) }
                }
                .navigationTitle("Reminders list")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } }
                }
            }
        }
    }

    private var settingsLink: some View {
        Link("Open iPhone Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
    }

    private func connect(_ id: String) {
        if store.change({ journal in
            var settings = journal.reminders ?? ReminderSettings()
            settings.listID = id
            journal.reminders = settings
        }) { choosing = false }
    }

    private func request(_ type: EKEntityType, then action: @escaping @MainActor () -> Void) {
        requesting = true
        Task { @MainActor in
            defer { requesting = false }
            if await planning.requestAccess(type) { action() }
        }
    }
}

struct CalendarAgenda: View {
    @EnvironmentObject private var planning: ApplePlanning
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.calendar) private var calendar
    let destination: TaskDestination
    let now: Date
    @State private var entries: [AgendaEvent] = []

    private var day: Date {
        calendar.date(byAdding: .day, value: destination == .tomorrow ? 1 : 0, to: calendar.startOfDay(for: now)) ?? now
    }

    var body: some View {
        Section("Calendar") {
            if !planning.hasAccess(.event) {
                Text("Calendar access is off in Settings.").foregroundStyle(.secondary)
            } else {
                let upcoming = entries.filter { $0.end > now }
                if upcoming.isEmpty {
                    Text("No upcoming events.").foregroundStyle(.secondary)
                }
                ForEach(upcoming) { event in
                    LabeledContent {
                        if event.allDay { Text("All day") }
                        else if event.start < now { Text("In progress") }
                        else { Text(event.start, style: .time).monospacedDigit() }
                    } label: { Text(event.title) }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task(id: day) { reload() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in reload() }
    }

    private func reload() { entries = planning.agenda(on: day) }
}
