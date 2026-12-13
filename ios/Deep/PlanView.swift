import EventKit
import EventKitUI
import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @State private var destination: TaskDestination
    let openFocus: () -> Void
    @State private var adding = false
    @State private var inspectingTask: FocusTask?
    @State private var renamingTask: FocusTask?
    @State private var titleDraft = ""
    @State private var calendarDraft: FocusEventDraft?

    init(destination: TaskDestination = .today, openFocus: @escaping () -> Void) {
        _destination = State(initialValue: destination)
        self.openFocus = openFocus
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let tasks = store.journal.openTasks(on: destination.day(relativeTo: timeline.date))
            List {
                Picker("Schedule", selection: $destination) {
                    ForEach(TaskDestination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)

                if tasks.isEmpty {
                    Button { adding = true } label: {
                        Label(destination == .tomorrow ? "Choose tomorrow’s first task" : "Add a task",
                              systemImage: "plus.circle.fill")
                            .font(.headline).frame(minHeight: 44)
                    }.listRowBackground(Color.clear)
                } else {
                    let first = destination == .today ? store.journal.selected(on: Journal.dayKey(timeline.date)) : tasks.first
                    let total = tasks.reduce(0) { $0 + $1.minutes }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(durationLabel(total * 60))
                            .font(.system(.largeTitle, design: .serif, weight: .medium))
                        Text(tasks.count == 1 ? "1 open task" : "\(tasks.count) open tasks")
                            .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                    }.padding(.vertical, 6).listRowBackground(Color.clear)
                    ForEach(tasks) { task in
                        let inFocus = store.journal.active?.taskID == task.id
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                if !inFocus && task.id == first?.id && destination != .later {
                                    Label(destination == .tomorrow ? "First tomorrow" : "Up next", systemImage: "sunrise.fill")
                                        .font(.subheadline.weight(.medium)).foregroundStyle(FocusStyle.metal)
                                }
                                Text(task.title).font(.headline)
                                Text(inFocus ? "In focus" : "\(task.minutes) min")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if destination == .today && store.journal.active == nil {
                                Button {
                                    let saved = store.change { $0.begin(taskID: task.id, at: .now) }
                                    if saved, store.journal.active?.taskID == task.id {
                                        dismiss()
                                        openFocus()
                                    }
                                } label: {
                                    Image(systemName: "play.circle.fill").font(.title2)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.borderless).accessibilityLabel("Start " + task.title)
                            }
                            if !inFocus {
                                Menu {
                                    if destination != .later && task.id != first?.id {
                                        Button("Make first", systemImage: "arrow.up.to.line") {
                                            store.change { $0.prioritize(task.id, at: .now) }
                                        }
                                    }
                                    Button("Task details", systemImage: "list.bullet") { inspectingTask = task }
                                    Button("Add to Calendar", systemImage: "calendar.badge.plus") {
                                        calendarDraft = FocusEventDraft(task: task, destination: destination, now: .now)
                                    }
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
        .sheet(item: $calendarDraft) { draft in
            FocusEventEditor(draft: draft) { calendarDraft = nil }
                .interactiveDismissDisabled()
        }
        .sheet(item: $inspectingTask) { task in
            TaskDetailsSheet(taskID: task.id, openFocus: {
                inspectingTask = nil
                dismiss()
                openFocus()
            })
        }
        .sheet(isPresented: $adding) {
            AddTaskView(destination: destination, openFocus: {
                adding = false
                dismiss()
                openFocus()
            }).presentationDragIndicator(.visible)
        }
    }
}

// iOS 17+ presents this editor outside the app process. Adding an event
// does not require connecting the user's calendar to the agenda.
private struct FocusEventEditor: UIViewControllerRepresentable {
    let draft: FocusEventDraft
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(close: close) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let editor = EKEventEditViewController()
        let events = EKEventStore()
        let event = EKEvent(eventStore: events)
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.addAlarm(EKAlarm(relativeOffset: 0))
        editor.eventStore = events
        editor.event = event
        editor.editViewDelegate = context.coordinator
        return editor
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            close()
        }
    }
}
