import EventKit
import SwiftUI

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
                    if !planning.hasAccess(.event) { settingsLink }
                    Button("Disconnect Calendar") { store.change { $0.calendarEnabled = false } }
                } else {
                    Button("Connect Calendar") {
                        request(.event) { store.change { $0.calendarEnabled = true } }
                    }
                }
            } header: {
                Label("Calendar", systemImage: "calendar")
            } footer: {
                Text("See upcoming events in Today and Tomorrow in Plan. Deep only reads your calendar.")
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
                }
            } header: {
                Label("Reminders", systemImage: "checklist")
            } footer: {
                Text("Sync open tasks with one list. Titles, planned dates and completion sync both ways. Repeating reminders stay in Reminders.")
            }

            if let issue = planning.accessProblem {
                Section {
                    Text(issue)
                    settingsLink
                }
            }
        }
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(requesting)
        .onAppear { planning.loadLists() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { planning.loadLists() } }
        .sheet(isPresented: $choosing) {
            NavigationStack {
                List {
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


/// The normal start button always remains available. This second action starts
/// one shorter block and leaves the task's preferred duration alone.
struct CalendarFitButton: View {
    @EnvironmentObject private var planning: ApplePlanning
    @Environment(\.scenePhase) private var scenePhase
    @State private var events: [AgendaEvent] = []
    let targetMinutes: Int
    let start: (Int) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            Group {
                if let gap = FocusGap.beforeNextEvent(in: events, at: tick.date, targetMinutes: targetMinutes) {
                    Button {
                        // The menu or keyboard may have been open for a while.
                        // Check the real remaining time before starting a block.
                        let now = Date()
                        let current = loadEvents(at: now)
                        events = current
                        if let updated = FocusGap.beforeNextEvent(in: current, at: now, targetMinutes: targetMinutes),
                           updated.event.id == gap.event.id { start(updated.minutes) }
                    } label: {
                        Label("Fit \(gap.minutes) min before \(gap.event.title)", systemImage: "calendar.badge.clock")
                            .font(.subheadline).multilineTextAlignment(.leading).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("focus.fitBeforeEvent")
                    .accessibilityHint("Starts one shorter focus session")
                }
            }
        }
        .task { events = loadEvents(at: .now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in events = loadEvents(at: .now) }
        .onChange(of: scenePhase) { _, phase in if phase == .active { events = loadEvents(at: .now) } }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
            if scenePhase == .active { events = loadEvents(at: .now) }
        }
    }

    private func loadEvents(at date: Date) -> [AgendaEvent] {
        let today = planning.agenda(on: date)
        guard let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date) else { return today }
        return today + planning.agenda(on: tomorrow)
    }
}
