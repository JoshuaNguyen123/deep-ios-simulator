import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var store: JournalStore
    @State private var destination = TaskDestination.today
    let openFocus: () -> Void
    @State private var adding = false
    @State private var inspectingTask: FocusTask?
    @State private var renamingTask: FocusTask?
    @State private var titleDraft = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let tasks = store.journal.openTasks(on: destination.day(relativeTo: timeline.date))
            List {
                Picker("Schedule", selection: $destination) {
                    ForEach(TaskDestination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)

                if tasks.isEmpty {
                    Text(destination == .later ? "No tasks saved for later." : "No tasks planned.")
                        .foregroundStyle(.secondary).listRowBackground(Color.clear)
                } else {
                    ForEach(tasks) { task in
                        let inFocus = store.journal.active?.taskID == task.id
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(task.title).font(.headline)
                                Text(inFocus ? "In focus" : "\(task.minutes) min")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !inFocus {
                                Menu {
                                    Button("Task details", systemImage: "list.bullet") { inspectingTask = task }
                                    Button("Rename") {
                                        titleDraft = task.title
                                        renamingTask = task
                                    }
                                    Button("Mark complete") {
                                        store.change { $0.completePlannedTask(task.id) }
                                    }
                                    Divider()
                                    ForEach(TaskDestination.allCases.filter { $0 != destination }, id: \.self) { choice in
                                        Button("Move to \(choice.rawValue)") {
                                            store.change { $0.moveTask(task.id, to: choice, at: .now) }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityLabel("Options for \(task.title)")
                                .accessibilityIdentifier("Move \(task.title)")
                            }
                        }
                    }
                }
                if store.journal.calendarEnabled == true && destination != .later {
                    CalendarAgenda(destination: destination, now: timeline.date)
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle("Plan")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink { PlanningConnections() } label: {
                    Label("Calendar and Reminders", systemImage: "link")
                }
                Button { adding = true } label: { Label("Add planned task", systemImage: "plus") }
            }
        }
        .alert("Rename task", isPresented: Binding(
            get: { renamingTask != nil }, set: { if !$0 { renamingTask = nil } }
        ), presenting: renamingTask) { task in
            TextField("Task title", text: $titleDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") { store.change { $0.renamePlannedTask(task.id, title: titleDraft) } }
                .disabled(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .sheet(item: $inspectingTask) { task in
            TaskDetailsSheet(taskID: task.id, openFocus: {
                inspectingTask = nil
                openFocus()
            })
        }
        .sheet(isPresented: $adding) { AddTaskView(destination: destination).presentationDragIndicator(.visible) }
    }
}
