import EventKit
import SwiftUI

struct TodayView: View {
    @Environment(\.deepTheme) private var theme
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var planning: ApplePlanning
    @Environment(\.scenePhase) private var scenePhase
    @Binding var tab: AppTab
    #if !DEEP_PERSONAL
    @State private var configuringBlocking = false
    #endif
    @State private var adding = false
    @EnvironmentObject private var appearance: AppearanceStore
    @State private var customizing = false
    @State private var daily: DailyFocus?
    private var focusedToday: Int { daily?.focusedToday ?? 0 }
    @SceneStorage("deep.dismissedPickup") private var dismissedPickup = ""
    @State private var earlierExpanded = false
    @State private var calendarEvents: [AgendaEvent] = []
    @SceneStorage("deep.quickStartTitle") private var legacyQuickTitle = ""
    private let draftKey = "deep.quickTitleDraft"
    @State private var quickTitle = ""
    @State private var restoredTitle = false
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let day = Journal.dayKey(timeline.date)
                let tasks = store.journal.openTasks(on: day)
                let selected = store.journal.selected(on: day)
                let live = store.journal.active
                let welcome = live == nil && focusedToday == 0 && daily?.reading != nil
                let part = DayPart(hour: Calendar.current.component(.hour, from: timeline.date))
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
                        Text(timeline.date, format: .dateTime.weekday(.wide).month(.wide).day())
                            .font(.subheadline.weight(.regular))
                            .foregroundStyle(FocusStyle.supportingText)
                            .textCase(nil)
                            .padding(.bottom, 16)
                            .accessibilityIdentifier("today.date")
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)

                    TodayRenewalSection(now: timeline.date)

                    if live == nil, focusedToday > 0 {
                        let tomorrow = TaskDestination.tomorrow.day(relativeTo: timeline.date)
                        let first = store.journal.openTasks(on: tomorrow).first
                        Section {
                            NavigationLink {
                                PlanView(destination: .tomorrow) { tab = .focus }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(durationLabel(focusedToday) + " focused today", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline.weight(.medium)).foregroundStyle(theme.detail)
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
                            .keepsOwnSwipe()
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

                    Section {
                        NavigationLink {
                            PlanningConnections()
                        } label: {
                            InsightActionLabel("Alerts, Calendar and Reminders", symbol: "bell")
                        }
                        .accessibilityIdentifier("today.connections")
                        .accessibilityHint("Set a timer alert or connect Apple Calendar and Reminders")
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

                    // Last, so it never pushes the day's own rows out of view.
                    TodayBackupInvitation(backups: store.backups, hasProgress: !store.journal.sessions.isEmpty)
                }
                .listStyle(.insetGrouped)
                .pageSwipe { step in if step == 1 { tab = .focus } }
                .navigationTitle(welcome ? part.greeting : "Today")
                .navigationBarTitleDisplayMode(.large)
                .modifier(TodayRhythmLoader(date: timeline.date, daily: $daily))
                .task(id: store.journal.calendarEnabled == true ? day : nil) { reloadCalendar() }
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        NavigationLink { PlanView { tab = .focus } } label: { Label("Plan", systemImage: "calendar") }
                        Button("Appearance", systemImage: "paintpalette") { customizing = true }
                            .accessibilityIdentifier("today.appearance")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        #if !DEEP_PERSONAL
                        Button { configuringBlocking = true } label: { Label("App blocking", systemImage: "shield") }
                        #endif
                        Button { adding = true } label: {
                            Label("Add a task", systemImage: "plus")
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .keyboardShortcut("n", modifiers: .command)
                        .accessibilityInputLabels(["Add a task", "New task", "Add task"])
                        .accessibilityHint("Type a task and press Go to begin, or tap Add to save it")
                    }
                }
            }
            // Checkpoint idle typing as well as tab changes and backgrounding.
            .task(id: quickTitle) {
                guard restoredTitle, !quickTitle.isEmpty else { return }
                do { try await Task.sleep(for: .milliseconds(500)) }
                catch { return }
                if !Task.isCancelled { persistTitle() }
            }
            .onAppear {
                guard !restoredTitle else { return }
                if let protectedTitle = DraftRecovery.string(forKey: draftKey) {
                    quickTitle = protectedTitle
                    legacyQuickTitle = ""
                } else if !legacyQuickTitle.isEmpty {
                    quickTitle = legacyQuickTitle
                    persistTitle()
                }
                restoredTitle = true
            }
            .onDisappear { if restoredTitle { persistTitle() } }
            .onReceive(NotificationCenter.default.publisher(for: .deepJournalErased)) { _ in
                legacyQuickTitle = ""
                quickTitle = ""
                dismissedPickup = ""
                daily = nil
                calendarEvents = []
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { reloadCalendar() }
                else if phase == .inactive && restoredTitle { persistTitle() }
            }
            .onChange(of: quickTitle.isEmpty) { _, empty in
                if empty { persistTitle() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
                if scenePhase == .active { reloadCalendar() }
            }
            .sheet(isPresented: $customizing) { AppearanceSheet(store: appearance) }
            #if !DEEP_PERSONAL
            .sheet(isPresented: $configuringBlocking) { BlockingSettings() }
            #endif
            .sheet(isPresented: $adding) {
                AddTaskView(initialTitle: quickTitle, openFocus: { tab = .focus }) { quickTitle = "" }.presentationDragIndicator(.visible)
            }
        }
    }

    private func persistTitle() {
        if quickTitle.isEmpty {
            legacyQuickTitle = ""
            DraftRecovery.removeObject(forKey: draftKey)
        } else if DraftRecovery.set(quickTitle, forKey: draftKey) {
            legacyQuickTitle = ""
        }
    }

    private func reloadCalendar() {
        let next = store.journal.calendarEnabled == true ? planning.focusEvents(at: .now) : []
        if calendarEvents != next { calendarEvents = next }
    }
}

private struct TodayFeature: View {
    @Environment(\.deepTheme) private var theme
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
        let typed = draft.map { TaskDraft($0.wrappedValue) }
        let duration = chosenMinutes ?? typed?.minutes ?? minutes
        let free = typed?.title.isEmpty ?? false
        let buttonTitle = free ? "Free focus" : actionTitle
        let sky: CGFloat = typeSize.isAccessibilitySize || verticalSize == .compact ? 36 : 116
        let heading = FocusEntry.taskHeading(for: title)
        VStack(alignment: .leading, spacing: 0) {
            if let subject = heading.subject {
                Text(subject)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.highlight)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 5)
                    .accessibilityHidden(true)
            }
            Text(heading.task)
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader).accessibilityFocused(headingFocus)
                .accessibilityIdentifier("today.heading")
            if let live {
                SessionTiming(focus: live, date: date)
                    .foregroundStyle(theme.highlight).padding(.top, 6)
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
                    .onChange(of: typed?.minutes) { _, minutes in
                        if minutes != nil { chosenMinutes = nil }
                    }
                    .accessibilityLabel("Task name").accessibilityHint("Optional. Add a subject and length, such as Read #Study 25m.")
                    .accessibilityIdentifier("today.quickTitle")
                    .keepsOwnSwipe()
            }
            if let note {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: 12) {
                        controls(duration: duration, free: free, buttonTitle: buttonTitle, stacked: false)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    controls(duration: duration, free: free, buttonTitle: buttonTitle, stacked: true)
                }
            }
            .padding(.top, 20)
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
        .foregroundStyle(.white).padding(.horizontal, 20)
        .padding(.top, sky).padding(.bottom, 20)
        .background { RidgeBackdrop(date: date, sky: sky) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sheet(isPresented: $customDuration) {
            if let duration {
                SessionLengthSheet(currentMinutes: duration) { chosenMinutes = $0 }
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder
    private func controls(duration: Int?, free: Bool, buttonTitle: String, stacked: Bool) -> some View {
        Button { action(duration, duration) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(buttonTitle)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline)
            .frame(maxWidth: stacked ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .tint(theme.highlight)
        .foregroundStyle(FocusStyle.night)
        .environment(\.colorScheme, .dark)
        .accessibilityLabel(duration.map { "\(buttonTitle), \(spokenMinutes($0))" } ?? actionTitle)
        .accessibilityHint(free ? "Starts a timer without a task name" : draft == nil ? "Starts \(title)" : "Starts the task you entered")
        if let minutes, let duration {
            if !stacked { Spacer(minLength: 0) }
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

}

func spokenMinutes(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .wide))
}
