import EventKit
import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var planning: ApplePlanning
    @Environment(\.scenePhase) private var scenePhase
    @Binding var tab: AppTab
    @State private var configuringBlocking = false
    @State private var adding = false
    @State private var daily: DailyFocus?
    private var focusedToday: Int { daily?.focusedToday ?? 0 }
    @SceneStorage("deep.dismissedPickup") private var dismissedPickup = ""
    @State private var earlierExpanded = false
    @State private var calendarEvents: [AgendaEvent] = []
    @SceneStorage("deep.quickStartTitle") private var quickTitle = ""
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let day = Journal.dayKey(timeline.date)
                let tasks = store.journal.openTasks(on: day)
                let selected = store.journal.selected(on: day)
                let live = store.journal.active
                let candidate = store.journal.continuation(on: day)
                let continuation = selected == nil ? candidate : nil
                let pickupKey = day + (candidate?.id ?? "")
                let secondary = selected != nil && dismissedPickup != pickupKey ? candidate : nil
                let choices = live == nil ? tasks.filter { $0.id != selected?.id } : tasks
                let earlier = store.journal.tasks.filter { !$0.done && $0.isEarlier(than: day) && $0.id != continuation?.id && $0.id != secondary?.id }
                    .sorted { ($0.day ?? "") > ($1.day ?? "") }

                List {
                    Section {
                        if let live {
                            TodayFeature(title: live.title, live: live, actionTitle: "Return to focus", symbol: "timer",
                                         calendarEvents: $calendarEvents, date: timeline.date,
                                         headingFocus: $headingFocused) { _, _ in tab = .focus }
                        } else if let task = selected ?? continuation {
                            let pickup = store.journal.pickup(for: task)
                            TodayFeature(title: task.title, note: pickup == task.title ? nil : pickup,
                                         actionTitle: continuation == nil ? "Begin focus" : "Continue",
                                         symbol: "play.fill", minutes: task.minutes,
                                         calendarEvents: $calendarEvents, date: timeline.date,
                                         headingFocus: $headingFocused) { duration, _ in
                                let saved = store.change { journal in
                                    if continuation != nil { journal.continueTask(taskID: task.id, minutes: duration, at: .now) }
                                    else { journal.begin(taskID: task.id, minutes: duration, at: .now) }
                                }
                                if saved, store.journal.active?.taskID == task.id { tab = .focus }
                            }.id(task.id)
                        } else {
                            TodayFeature(title: focusedToday > 0 ? "What’s next?" : "What will you work on?", draft: $quickTitle, actionTitle: "Start focus",
                                         symbol: "play.fill", minutes: 25, calendarEvents: $calendarEvents,
                                         date: timeline.date, headingFocus: $headingFocused) { duration, preferred in
                                let saved = store.change {
                                    let title = TaskDraft(quickTitle).title
                                    $0.addTask(title: title.isEmpty ? "Free focus" : title, minutes: preferred ?? 25, steps: [], startImmediately: true,
                                               initialBlockMinutes: duration, now: .now)
                                }
                                if saved, store.journal.active != nil { quickTitle = ""; tab = .focus }
                            }
                        }
                    } header: {
                        DailyHeading(date: timeline.date, welcome: live == nil && focusedToday == 0 && daily?.reading != nil)
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)

                    if live == nil, focusedToday > 0 {
                        let tomorrow = TaskDestination.tomorrow.day(relativeTo: timeline.date)
                        let first = store.journal.openTasks(on: tomorrow).first
                        Section {
                            NavigationLink {
                                PlanView(destination: .tomorrow) { tab = .focus }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(durationLabel(focusedToday) + " focused today", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline.weight(.medium)).foregroundStyle(FocusStyle.metal)
                                    Text(first.map { "First tomorrow · " + $0.title } ?? "Plan tomorrow’s first task")
                                        .font(.headline).fixedSize(horizontal: false, vertical: true)
                                    if let first {
                                        let pickup = store.journal.pickup(for: first)
                                        if pickup != first.title {
                                            Text(pickup).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }.accessibilityIdentifier("today.tomorrow")
                        }
                    }

                    if let secondary {
                        Section("Pick up again") {
                            Button {
                                let saved = store.change { $0.continueTask(taskID: secondary.id, minutes: nil, at: .now) }
                                if saved, store.journal.active?.taskID == secondary.id { tab = .focus }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(secondary.title).font(.headline)
                                        let note = store.journal.pickup(for: secondary)
                                        if note != secondary.title { Text(note).font(.subheadline).foregroundStyle(.secondary) }
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityHint("Resumes this task for " + spokenMinutes(secondary.minutes))
                            .swipeActions {
                                Button("Hide for today") { dismissedPickup = pickupKey }
                            }
                            .accessibilityAction(named: "Hide for today") { dismissedPickup = pickupKey }
                        }
                    }

                    if live == nil, let reading = daily?.reading {
                        Section {
                            NavigationLink {
                                FocusGrowthView()
                            } label: {
                                DailyReadingLabel(reading: reading)
                            }
                            .accessibilityIdentifier("today.growth")
                        }
                    }

                    if live == nil, let rhythm = daily?.rhythm, rhythm.suggestedHour != nil || store.journal.windowTrial != nil {
                        Section {
                            WindowInvitation(rhythm: rhythm, period: "Last 30 days") { tab = .focus }
                        }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    }

                    if !choices.isEmpty {
                        Section(live == nil ? "Other tasks" : "Next focus") {
                            ForEach(choices) { task in
                                let isSelected = task.id == selected?.id
                                Button {
                                    if store.change({ $0.selectedID = task.id }), live == nil { headingFocused = true }
                                } label: {
                                    MetadataRow(value: "\(task.minutes) min") {
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text(task.title).font(.body)
                                            if isSelected {
                                                Image(systemName: "checkmark").font(.caption.weight(.semibold))
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                    }
                                    .frame(minHeight: 44).contentShape(Rectangle())
                                }
                                .foregroundStyle(.primary).accessibilityAddTraits(isSelected ? .isSelected : [])
                                .accessibilityHint(live == nil ? "Selects this task for focus" : "Selects this task for after the current session")
                            }
                        }
                    }

                    if !earlier.isEmpty {
                        DisclosureGroup("Earlier tasks (\(earlier.count))", isExpanded: $earlierExpanded) {
                            ForEach(earlier) { task in
                                Button {
                                    store.change { $0.bringForward(taskID: task.id, to: day) }
                                } label: {
                                    MetadataRow(value: "To Today") { Text(task.title) }
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel("Bring \(task.title) to Today")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .modifier(TodayRhythmLoader(date: timeline.date, daily: $daily))
                .task(id: store.journal.calendarEnabled == true ? day : nil) { reloadCalendar() }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink { PlanView { tab = .focus } } label: { Label("Plan", systemImage: "calendar") }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { configuringBlocking = true } label: { Label("App blocking", systemImage: "shield") }
                        Button { adding = true } label: { Label("Add a task", systemImage: "plus") }
                    }
                }
            }
            .navigationTitle("Today")
            .onChange(of: scenePhase) { _, phase in if phase == .active { reloadCalendar() } }
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
                if scenePhase == .active { reloadCalendar() }
            }
            .sheet(isPresented: $configuringBlocking) { BlockingSettings() }
            .sheet(isPresented: $adding) {
                AddTaskView(initialTitle: quickTitle, openFocus: { tab = .focus }) { quickTitle = "" }.presentationDragIndicator(.visible)
            }
        }
    }

    private func reloadCalendar() {
        let next = store.journal.calendarEnabled == true ? planning.focusEvents(at: .now) : []
        if calendarEvents != next { calendarEvents = next }
    }
}

private struct TodayFeature: View {
    @EnvironmentObject private var planning: ApplePlanning
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    let title: String
    var live: ActiveFocus? = nil
    var note: String? = nil
    var draft: Binding<String>? = nil
    let actionTitle: String
    let symbol: String
    var minutes: Int? = nil
    @Binding var calendarEvents: [AgendaEvent]
    let date: Date
    let headingFocus: AccessibilityFocusState<Bool>.Binding
    let action: (_ blockMinutes: Int?, _ preferredMinutes: Int?) -> Void
    @State private var chosenMinutes: Int?
    @State private var customDuration = false

    var body: some View {
        let duration = chosenMinutes ?? draft.flatMap { TaskDraft($0.wrappedValue).minutes } ?? minutes
        let free = draft.map { TaskDraft($0.wrappedValue).title.isEmpty } ?? false
        let buttonTitle = free ? "Free focus" : actionTitle
        let sky: CGFloat = typeSize.isAccessibilitySize || verticalSize == .compact ? 36 : 96
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(.title, design: .serif, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).accessibilityFocused(headingFocus)
                .accessibilityIdentifier("today.heading")
            if let live {
                SessionTiming(focus: live, date: date)
                    .foregroundStyle(FocusStyle.sunlight).padding(.top, 6)
            }
            if let draft {
                TextField("Task name", text: draft, prompt: Text(typeSize.isAccessibilitySize ? "Optional" : "e.g. Read #Study 25m").foregroundColor(.white.opacity(0.85)))
                    .font(.body).tint(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35)).allowsHitTesting(false) }
                    .padding(.top, 12)
                    .submitLabel(.go).onSubmit { action(duration, duration) }
                    .accessibilityLabel("Task name").accessibilityHint("Optional. Add a subject and length, such as Read #Study 25m.")
                    .accessibilityIdentifier("today.quickTitle")
            }
            if let note {
                Text(note).font(.subheadline).padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { action(duration, duration) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: symbol).accessibilityHidden(true)
                        Text(buttonTitle)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.headline)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
                .tint(FocusStyle.sunlight)
                .foregroundStyle(FocusStyle.night)
                .environment(\.colorScheme, .dark)
                .accessibilityLabel(duration.map { "\(buttonTitle), \(spokenMinutes($0))" } ?? actionTitle)
                .accessibilityHint(free ? "Starts a timer without a task name" : draft == nil ? "Starts \(title)" : "Starts the task you entered")
                if let minutes, let duration {
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Menu {
                        ForEach(Set(TaskDraft.presets + [10, 25, 50, minutes, duration]).sorted(), id: \.self) { value in
                            Button { chosenMinutes = value } label: {
                                if value == duration { Label("\(value) min", systemImage: "checkmark") }
                                else { Text("\(value) min") }
                            }
                        }
                        Button("Custom duration…") { customDuration = true }
                    } label: {
                        HStack(spacing: 5) {
                            Text("\(duration) min").font(.subheadline.monospacedDigit())
                            Image(systemName: "chevron.down").font(.caption2)
                        }.frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Session length")
                    .accessibilityValue(spokenMinutes(duration))
                    .accessibilityIdentifier("session.duration")
                }
            }
            .padding(.top, 16)
            if let duration, let gap = FocusGap.beforeNextEvent(in: calendarEvents, at: date, targetMinutes: duration) {
                Button {
                    let now = Date()
                    let events = planning.focusEvents(at: now)
                    if calendarEvents != events { calendarEvents = events }
                    if let current = FocusGap.beforeNextEvent(in: events, at: now, targetMinutes: duration),
                       current.event.id == gap.event.id { action(current.minutes, duration) }
                } label: {
                    Label("Fit \(gap.minutes) min before \(gap.event.title)", systemImage: "calendar.badge.clock")
                        .font(.subheadline).multilineTextAlignment(.leading).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("focus.fitBeforeEvent")
                .accessibilityHint("Starts one shorter focus session")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white).padding(.horizontal, 18)
        .padding(.top, sky).padding(.bottom, 16)
        .background { RidgeBackdrop(date: date, sky: sky) }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(isPresented: $customDuration) {
            if let duration {
                SessionLengthSheet(currentMinutes: duration) { chosenMinutes = $0 }
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
        }
    }

}

private func spokenMinutes(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .wide))
}

private struct SessionLengthSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    let currentMinutes: Int
    let apply: (Int) -> Void

    var body: some View {
        let minutes = Int(input)
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Minutes") {
                        TextField("Minutes", text: $input, prompt: Text("\(currentMinutes)")).keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).accessibilityIdentifier("custom.minutes")
                    }
                } footer: { Text("Choose 1–720 minutes for this session.") }
            }
            .navigationTitle("Session length").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") {
                        if let minutes, (1...720).contains(minutes) { apply(minutes); dismiss() }
                    }.disabled(!(1...720).contains(minutes ?? 0))
                }
            }
        }
    }
}

struct AddTaskView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: JournalStore
    @State private var title: String
    let onAdd: () -> Void
    let openFocus: (() -> Void)?
    @State private var chosenMinutes: Int?
    @State private var steps = ""
    @State private var destination: TaskDestination
    let isJot: Bool
    @FocusState private var typingTitle: Bool

    init(initialTitle: String = "", destination: TaskDestination = .today, isJot: Bool = false,
         openFocus: (() -> Void)? = nil, onAdd: @escaping () -> Void = {}) {
        _title = State(initialValue: initialTitle)
        _destination = State(initialValue: destination)
        self.isJot = isJot
        self.openFocus = openFocus
        self.onAdd = onAdd
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What will you work on?", text: $title).focused($typingTitle)
                        .submitLabel(isJot ? .done : .return)
                        .onSubmit { if isJot { add() } }
                    Picker("Schedule", selection: $destination) {
                        ForEach(TaskDestination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu).accessibilityIdentifier("task.schedule")
                    if !isJot { focusTime }
                } header: {
                    Text("Task")
                } footer: {
                    Text("Add a subject with #, like “Practice scales #Guitar 15m”.")
                }
                if isJot {
                    DisclosureGroup("Focus time and checklist") { focusTime; checklist }
                } else {
                    Section("Checklist") { checklist }
                }
            }
            // Keep the start action reachable above the keyboard on a compact phone.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canBegin {
                    Button {
                        add(start: true)
                    } label: {
                        Label("Add & begin", systemImage: "play.fill").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .nativeActionStyle(prominent: true)
                    .tint(FocusStyle.filledSlate).foregroundStyle(.white)
                    .disabled(!canAdd)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.regularMaterial)
                    .accessibilityIdentifier("task.addAndBegin")
                }
            }
            .navigationTitle(isJot ? "Jot a task" : "New task").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(!canAdd)
                }
            }
            .onAppear { typingTitle = true }
        }
    }

    private var parsed: TaskDraft { TaskDraft(title) }
    private var minutes: Int { chosenMinutes ?? parsed.minutes ?? 25 }

    @ViewBuilder private var focusTime: some View {
        Picker("Quick length", selection: Binding(get: { minutes }, set: { chosenMinutes = $0 })) {
            ForEach(TaskDraft.presets, id: \.self) { value in
                Text("\(value)m").tag(value)
            }
            if !TaskDraft.presets.contains(minutes) { Text("\(minutes)m").tag(minutes) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("task.lengths")
        LabeledContent("Focus time") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("Minutes", value: Binding(get: { minutes }, set: { chosenMinutes = $0 }), format: .number)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(minWidth: 60)
                Text("min").fixedSize().foregroundStyle(.secondary)
            }
        }
    }

    private var checklist: some View {
        TextField("One step per line", text: $steps, axis: .vertical).lineLimit(3...12)
            .accessibilityIdentifier("task.steps")
    }

    private var canAdd: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...720).contains(minutes)
    }

    private var canBegin: Bool {
        !isJot && destination == .today && openFocus != nil && store.journal.active == nil
    }

    private func add(start: Bool = false) {
        guard canAdd, !start || canBegin else { return }
        if store.change({ $0.addTask(title: parsed.title, minutes: minutes, steps: steps.components(separatedBy: .newlines),
                                     destination: destination, selectForFocus: !isJot, startImmediately: start, now: .now) }) {
            title = ""
            onAdd()
            dismiss()
            if start, store.journal.active != nil { openFocus?() }
        }
    }
}
