import OSLog
import Charts
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct HistoryView: View {
    @Binding var path: [String]
    let isVisible: Bool
    let openFocus: () -> Void
    @EnvironmentObject private var store: JournalStore
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var choosingFile = false
    @State private var query = ""
    @State private var notesOnly = false
    @State private var showingInsights = false
    @State private var showingExport = false
    @State private var showingPrivacy = false
    @State private var history: HistoryResults?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.journal.sessions.isEmpty {
                    ContentUnavailableView("No sessions yet", systemImage: "clock",
                                           description: Text("Saved focus blocks and pickup notes appear here."))
                        .accessibilityIdentifier("history.empty")
                } else {
                    let journal = store.journal
                    let request = HistoryRequest(entries: journal.sessions,
                                                 term: query.trimmingCharacters(in: .whitespacesAndNewlines),
                                                 notesOnly: notesOnly, calendar: localCalendar)
                    List {
                        if let history {
                            sessionRows(history, calendar: request.calendar)
                        } else {
                            ProgressView("Loading history").listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                                prompt: typeSize.isAccessibilitySize ? "Search" : "Tasks, subjects, notes")
                    .task(id: request) {
                        let work = Task.detached(priority: .userInitiated) {
                            HistoryResults(journal: journal, request: request)
                        }
                        let next = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                        if !Task.isCancelled, let next { history = next }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageSwipe { step in if step == -1 && path.isEmpty && query.isEmpty { openFocus() } }
            .navigationTitle("History")
            .onReceive(NotificationCenter.default.publisher(for: .deepJournalErased)) { _ in
                history = nil
                query = ""
                notesOnly = false
                path.removeAll()
            }
            .onChange(of: path) { previous, next in
                if !next.isEmpty { showingInsights = false }
                if next.isEmpty, scenePhase == .active, let id = previous.last {
                    InterruptedHistoryEdit.discard(id)
                }
            }
            .onChange(of: isVisible) { _, visible in
                if !visible { showingInsights = false }
            }
            .sheet(isPresented: $showingPrivacy) { JournalPrivacyView(isPresented: $showingPrivacy) }
            .sheet(isPresented: $showingExport) { JournalExportView(report: nil) }
            .sheet(isPresented: $showingInsights) {
                FocusInsightsView(entries: store.journal.sessions, tasks: store.journal.tasks, calendar: localCalendar) {
                    showingInsights = false
                    openFocus()
                }
            }
            .navigationDestination(for: String.self) { id in
                SessionNoteDestination(entryID: id, openFocus: openFocus, discardsOnDisappear: false)
            }
            .toolbar {
                if store.journal.sessions.isEmpty && !store.journal.tasks.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showingExport = true } label: {
                            Label("Export my data", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                if !store.journal.sessions.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Toggle(isOn: $notesOnly) {
                            Label("Only sessions with notes", systemImage: notesOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                        .toggleStyle(.button)
                        .tint(FocusStyle.slate)
                        .accessibilityValue(notesOnly ? "On" : "Off")
                        .accessibilityIdentifier("history.notesOnly")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showingPrivacy = true } label: {
                        Label("Data & privacy", systemImage: "hand.raised")
                    }
                    .accessibilityIdentifier("history.privacy")
                    .accessibilityHint("Privacy policy, exports and journal controls")
                    if store.importing {
                        ProgressView().accessibilityLabel("Importing desktop backup")
                    } else {
                        Menu {
                            Button("Choose files", systemImage: "folder") { choosingFile = true }
                            Button("Paste backup", systemImage: "doc.on.clipboard", action: pasteBackups)
                        } label: {
                            Label("Import Deep backup", systemImage: "square.and.arrow.down")
                        }
                        .accessibilityHint("Adds desktop JSON backups. Existing journal edits are kept.")
                    }
                }
            }
        }
        .sheet(isPresented: $choosingFile) {
            BackupPicker { inputs in
                choosingFile = false
                guard !inputs.isEmpty else { return }
                // Keep the delegate's exact selection across dismissal. A separate
                // onDismiss callback can still see the pre-presentation state.
                Task { await store.importBackups(inputs) }
            }
        }
    }

    private func pasteBackups() {
        Task {
            let inputs = await CopiedBackups.read()
            // Deep is inactive while iOS asks about the paste. An alert that
            // starts as Deep becomes active again can stay invisible.
            await Self.untilActive()
            PasteTrace.note("active")
            if inputs.isEmpty { store.message = "There’s no Deep backup to paste. Copy an exported backup, then try again." }
            else { await store.importBackups(inputs) }
        }
    }

    private static func untilActive() async {
        while !UIApplication.shared.connectedScenes.contains(where: { $0.activationState == .foregroundActive }) {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
    }

    @ViewBuilder
    private func sessionRows(_ history: HistoryResults, calendar: Calendar) -> some View {
        if history.notesOnly || !history.term.isEmpty {
            if history.count == 0 {
                ContentUnavailableView {
                    Label("No matching sessions", systemImage: "magnifyingglass")
                } actions: {
                    Button("Clear filters") { query = ""; notesOnly = false }
                }.listRowBackground(Color.clear)
            } else {
                let count = history.count
                Section(history.notesOnly ? "Sessions with notes" : "Search results") {
                    LabeledContent(count == 1 ? "1 session" : "\(count.formatted()) sessions",
                                   value: durationLabel(history.seconds))
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("history.matchSummary")
                }
            }
        } else {
            Section {
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    WeekHistorySummary(days: DailyFocusTotal.lastSevenDays(
                        ending: timeline.date, calendar: calendar, entriesByDay: history.byDay)) { showingInsights = true }
                }
                .listRowBackground(Color.clear)
                // iOS rounds this clear row too. Keep the first weekday out of its corner.
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 12, trailing: 4))
            }
        }
        ForEach(history.dates, id: \.self) { day in
            let entries = history.byDay[day] ?? []
            Section {
                ForEach(entries) { entry in
                    NavigationLink(value: entry.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            let subject = subjectMatch(for: entry, term: history.term)
                            Text("\(entry.startedAt, style: .time) · \(durationLabel(entry.seconds))\(subject.map { " · " + $0 } ?? "")")
                                .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                            if let minutes = entry.offTaskMinutes, minutes > 0 {
                                Label("Off task · " + offTaskLabel(minutes), systemImage: "hourglass")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let note = entry.note {
                                Text(note)
                                    .font(.callout).foregroundStyle(FocusStyle.supportingText)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 3)
                            }
                            if let thought = entry.reflection {
                                Text(thought).font(.callout).italic()
                                    .foregroundStyle(FocusStyle.supportingText).lineLimit(3)
                            }
                        }
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("history.entry")
                    .accessibilityHint("Edit the reflection, pickup note or mood")
                }
            } header: {
                let total = durationLabel(entries.reduce(0) { $0 + $1.seconds })
                Text("\(day, format: .dateTime.month(.wide).day().year()) · \(total)")
                    .textCase(nil).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(FocusStyle.supportingText)
                    .accessibilityIdentifier("history.dayTotal")
            }
        }
    }

    private func subjectMatch(for entry: FocusEntry, term: String) -> String? {
        guard !term.isEmpty, let subject = entry.subject?.trimmingCharacters(in: .whitespacesAndNewlines),
              subject.localizedCaseInsensitiveContains(term), !entry.title.localizedCaseInsensitiveContains(subject)
        else { return nil }
        return subject
    }

    private var localCalendar: Calendar {
        var local = calendar
        local.timeZone = timeZone
        return local
    }
}

private struct HistoryRequest: Equatable {
    let entries: [FocusEntry]
    let term: String
    let notesOnly: Bool
    let calendar: Calendar
}

private struct HistoryResults {
    let term: String
    let notesOnly: Bool
    let dates: [Date]
    let byDay: [Date: [FocusEntry]]
    let count: Int
    let seconds: Int

    init?(journal: Journal, request: HistoryRequest) {
        guard !Task.isCancelled else { return nil }
        term = request.term
        notesOnly = request.notesOnly
        let matches = journal.matchingSessions(query: request.term, notesOnly: request.notesOnly)
        guard !Task.isCancelled else { return nil }
        let ordered = matches.sorted { $0.startedAt > $1.startedAt }
        byDay = Dictionary(grouping: ordered) { request.calendar.startOfDay(for: $0.startedAt) }
        dates = byDay.keys.sorted(by: >)
        count = matches.count
        seconds = matches.reduce(0) { $0 + $1.seconds }
    }
}

struct SessionNoteDestination: View {
    @EnvironmentObject private var store: JournalStore
    let entryID: String
    let openFocus: () -> Void
    var discardsOnDisappear = true

    var body: some View {
        if let entry = store.journal.sessions.first(where: { $0.id == entryID }) {
            SessionNoteEditor(entry: entry, openFocus: openFocus, discardsOnDisappear: discardsOnDisappear).id(entry.id)
        } else {
            ContentUnavailableView("Session unavailable", systemImage: "clock")
        }
    }
}

enum InterruptedHistoryEdit {
    static func discard(_ id: String) {
        let current = DraftRecovery.string(forKey: HistoryEditDraft.entryKey)
        DraftRecovery.update([:], removing: HistoryEditDraft.keys(for: id, current: current))
    }

    static func entry(in journal: Journal) -> String? {
        guard let drafts = try? DraftRecovery.file.contents(),
              let id = drafts[HistoryEditDraft.entryKey],
              let entry = journal.sessions.first(where: { $0.id == id }) else { return nil }
        return HistoryEditDraft(entry: entry, drafts: drafts).changes.isEmpty ? nil : id
    }
}

private struct SessionNoteEditor: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    // The editor owns the live text. The protected file is a recovery copy, never a
    // competing source of text while the keyboard is delivering keystrokes.
    @State private var edit: HistoryEditDraft
    let entry: FocusEntry
    let openFocus: () -> Void
    let discardsOnDisappear: Bool

    init(entry: FocusEntry, openFocus: @escaping () -> Void, discardsOnDisappear: Bool) {
        self.entry = entry
        self.openFocus = openFocus
        self.discardsOnDisappear = discardsOnDisappear
        _edit = State(initialValue: HistoryEditDraft(entry: entry, drafts: (try? DraftRecovery.file.contents()) ?? [:]))
    }

    private var note: String { edit.note }
    private var reflection: String { edit.reflection }
    private var mood: Int? { edit.mood }

    private func binding<T>(_ field: WritableKeyPath<HistoryEditDraft, T>) -> Binding<T> {
        Binding(get: { edit[keyPath: field] }, set: { value in
            edit[keyPath: field] = value
            // Store the editor location and changed fields in a single protected write.
            let changes = edit.changes
            if changes.isEmpty { clearDraft() }
            else { DraftRecovery.update(changes, removing: HistoryEditDraft.keys(for: entry.id, current: nil)) }
        })
    }

    private func clearDraft() {
        InterruptedHistoryEdit.discard(entry.id)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                SessionNoteHeader(entry: entry)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reflection").font(.subheadline.weight(.semibold))
                    TextField("How did it go? (optional)", text: binding(\.reflection), axis: .vertical)
                        .lineLimit(1...8)
                        .frame(minHeight: 44, alignment: .leading)
                        .accessibilityIdentifier("history.reflection")
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text("Where should I pick up?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FocusStyle.supportingText)
                        .accessibilityHidden(true)
                    Text(note.isEmpty ? "Optional note" : note)
                        .font(.body).lineSpacing(3)
                        .lineLimit(4...12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 5).padding(.vertical, 8)
                        .foregroundStyle(note.isEmpty ? Color(uiColor: .placeholderText) : .clear)
                        .accessibilityHidden(true)
                        .overlay {
                            TextEditor(text: binding(\.note))
                                .font(.body).lineSpacing(3)
                                .scrollContentBackground(.hidden)
                                .tint(FocusStyle.metal)
                                .accessibilityLabel("Where should I pick up?")
                                .accessibilityIdentifier("history.note")
                        }
                }
                if let id = entry.taskID, let task = store.journal.tasks.first(where: { $0.id == id && !$0.done }),
                   store.journal.active == nil || store.journal.active?.taskID == id {
                    let running = store.journal.active != nil
                    let title = running ? "Return to focus" : (task.day == Journal.dayKey(.now) ? "Resume task" : "Move to Today and resume")
                    Button {
                        let saved = store.change { journal in
                            journal.updateSessionNote(id: entry.id, note: note)
                            journal.updateReflection(id: entry.id, text: reflection)
                            journal.updateMood(id: entry.id, rating: mood)
                            journal.startPlannedTask(id, from: entry.id, at: .now)
                        }
                        if saved, store.journal.active?.taskID == id {
                            clearDraft()
                            dismiss()
                            openFocus()
                        }
                    } label: { Label(title, systemImage: "play.fill") }
                    .nativeActionStyle().controlSize(.large)
                    .accessibilityHint("Keeps this note and opens the task’s focus session")
                }
                if let date = entry.pickupAt, date > Date() {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Pickup reminder", value: date.formatted(date: .abbreviated, time: .shortened))
                        Button("Cancel pickup reminder") {
                            store.change { $0.cancelPickupReminder(entryID: entry.id) }
                        }
                    }
                }
                if let minutes = entry.offTaskMinutes {
                    LabeledContent("Off-task time", value: offTaskLabel(minutes))
                }
                if let stretches = entry.recordedStretches, stretches.count > 1 {
                    RecordedIntervals(stretches: stretches)
                }
                LabeledContent {
                    MoodPicker(rating: binding(\.mood), original: entry.desktopContext?.mood).labelsHidden()
                        .accessibilityLabel("Mood")
                } label: { Text("Mood") }
                if let context = entry.desktopContext {
                    DisclosureGroup("Desktop details") {
                        VStack(spacing: 10) {
                            if let mood = context.mood { LabeledContent("Mood", value: "\(mood) of 10") }
                            if let count = context.interruptions { LabeledContent("Interruptions", value: count.formatted()) }
                        }
                        .padding(.top, 8)
                    }
                    .tint(FocusStyle.slate)
                }
            }
            .frame(maxWidth: 540, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Session note")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            // History owns its Back action. A tab switch can cover the same note without popping it.
            if discardsOnDisappear && scenePhase == .active { clearDraft() }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if note.trimmingCharacters(in: .whitespacesAndNewlines) != (entry.note ?? "") ||
                    reflection.trimmingCharacters(in: .whitespacesAndNewlines) != (entry.reflection ?? "") || mood != entry.localMood {
                    Button("Save") {
                        if store.change({ journal in
                            journal.updateSessionNote(id: entry.id, note: note)
                            journal.updateReflection(id: entry.id, text: reflection)
                            journal.updateMood(id: entry.id, rating: mood)
                        }) {
                            clearDraft()
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

private struct RecordedIntervals: View {
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    let stretches: [FocusStretch]

    var body: some View {
        DisclosureGroup {
            let formatter = intervalFormatter
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(stretches.enumerated()), id: \.offset) { index, stretch in
                    let run = stretch.interval
                    MetadataRow(value: stretch.seconds == 0 ? "Under 1 sec" : durationLabel(stretch.seconds)) {
                        Text(formatter.string(from: run.start, to: run.end))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("history.interval.\(index)")
                }
                Text("Only time the timer ran counts toward the session total.")
                    .font(.footnote).foregroundStyle(FocusStyle.supportingText)
            }
            .padding(.top, 10)
        } label: {
            Text("Timer intervals").frame(minHeight: 44)
        }
        .tint(FocusStyle.slate)
    }

    private var intervalFormatter: DateIntervalFormatter {
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateTemplate = stretches.contains(where: { $0.seconds < 60 }) ? "MMMdjmmss" : "MMMdjmm"
        return formatter
    }
}

private struct SessionNoteHeader: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: FocusEntry

    var body: some View {
        let hour = calendar.dateComponents(in: timeZone, from: entry.startedAt).hour ?? 12
        VStack(alignment: .leading, spacing: 8) {
            HorizonPrint(hour: hour)
                .frame(height: typeSize.isAccessibilitySize ? 54 : 94)
                .padding(.bottom, 12)
            Text(entry.title)
                .font(.system(.largeTitle, design: .serif, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("\(entry.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(durationLabel(entry.seconds))")
                .font(.subheadline)
                .foregroundStyle(FocusStyle.supportingText)
        }
    }
}

/// A two-ridge print. The session's local start hour sets the position of its disc.
private struct HorizonPrint: View {
    @Environment(\.colorScheme) private var scheme
    let hour: Int

    var body: some View {
        Canvas { context, size in
            let dark = scheme == .dark
            let paper = dark ? Color(red: 0.12, green: 0.16, blue: 0.18)
                             : Color(red: 0.95, green: 0.93, blue: 0.88)
            let farInk = dark ? Color(red: 0.25, green: 0.33, blue: 0.34)
                              : Color(red: 0.68, green: 0.73, blue: 0.68)
            let nearInk = dark ? Color(red: 0.47, green: 0.55, blue: 0.51)
                               : Color(red: 0.28, green: 0.37, blue: 0.35)
            let w = size.width, h = size.height
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(paper))

            let daylight = (6..<18).contains(hour)
            let progress = CGFloat((hour + 18) % 12) / 11
            let diameter = h * 0.27
            let disc = CGRect(x: w * (0.18 + progress * 0.62) - diameter / 2,
                              y: h * (0.25 - 0.15 * sin(progress * .pi)),
                              width: diameter, height: diameter)
            context.fill(Path(ellipseIn: disc), with: .color(daylight ? FocusStyle.metal : farInk))

            var distant = Path()
            distant.move(to: CGPoint(x: 0, y: h * 0.69))
            distant.addQuadCurve(to: CGPoint(x: 0.43*w, y: 0.40*h), control: CGPoint(x: 0.26*w, y: 0.31*h))
            distant.addQuadCurve(to: CGPoint(x: w, y: 0.34*h), control: CGPoint(x: 0.78*w, y: 0.59*h))
            distant.addLine(to: CGPoint(x: w, y: h))
            distant.addLine(to: CGPoint(x: 0, y: h))
            distant.closeSubpath()
            context.fill(distant, with: .color(farInk))

            var crest = Path()
            crest.move(to: CGPoint(x: 0, y: 0.49*h))
            crest.addCurve(to: CGPoint(x: w, y: 0.58*h), control1: CGPoint(x: 0.36*w, y: 0.41*h),
                           control2: CGPoint(x: 0.58*w, y: 1.22*h))
            var hillside = crest
            hillside.addLine(to: CGPoint(x: w, y: h))
            hillside.addLine(to: CGPoint(x: 0, y: h))
            hillside.closeSubpath()
            context.fill(hillside, with: .color(nearInk))

            var cuts = context
            cuts.clip(to: hillside)
            for _ in 0..<5 {
                cuts.translateBy(x: 0, y: h * 0.084)
                cuts.stroke(crest, with: .color(paper.opacity(0.55)), lineWidth: 0.65)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct WeekHistorySummary: View {
    @Environment(\.deepTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var plotHeight: CGFloat = 56
    let days: [DailyFocusTotal]
    let openInsights: () -> Void

    var body: some View {
        let seconds = days.reduce(0) { $0 + $1.seconds }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Last 7 days").font(.subheadline.weight(.medium)).foregroundStyle(FocusStyle.supportingText)
                Spacer()
                Button(action: openInsights) {
                    HStack(spacing: 4) {
                        Text("Insights")
                        Image(systemName: "chevron.right").imageScale(.small)
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.buttonStyle(.borderless).accessibilityIdentifier("history.insights")
            }
            Text(durationLabel(seconds))
                .font(.system(.largeTitle, design: .serif, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Total focused time")
                .accessibilityValue(durationLabel(seconds))
            if let peak = days.max(by: { $0.seconds < $1.seconds }), peak.seconds > 0 {
                let active = days.filter { $0.seconds > 0 }.count
                let count = active == 1 ? "1 active day" : "\(active) active days"
                let day = peak.day.formatted(.dateTime.weekday(.wide))
                let tied = days.filter { $0.seconds == peak.seconds }.count > 1
                let detail = tied ? "Daily high of " + durationLabel(peak.seconds) : durationLabel(peak.seconds) + " on " + day
                Text(count + " · " + detail)
                    .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("history.weekPeak")
            }
            plot.padding(.top, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.week")
    }

    private var plot: some View {
        Chart(days) { item in
            let x = PlottableValue.value("Day", item.day)
            let y = PlottableValue.value("Focused minutes", Double(item.seconds) / 60)
            AreaMark(x: x, y: y)
                .interpolationMethod(.monotone)
                .foregroundStyle(LinearGradient(colors: [theme.tint.opacity(0.36),
                                                         theme.tint.opacity(0.04)],
                                                startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            LineMark(x: x, y: y)
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(theme.tint)
                .accessibilityHidden(true)
            PointMark(x: x, y: y)
                .symbolSize(item.day == days.last?.day ? 35 : 12)
                .foregroundStyle(item.day == days.last?.day ? theme.detail : theme.tint)
                .accessibilityLabel(item.day.formatted(.dateTime.weekday(.wide).month().day()))
                .accessibilityValue(durationLabel(item.seconds))
        }
        .chartXAxis {
            AxisMarks(preset: .aligned, values: days.map(\.day)) { value in
                if let day = value.as(Date.self) {
                    AxisValueLabel(centered: false, anchor: .top, collisionResolution: .disabled) {
                        Text(day, format: .dateTime.weekday(.narrow))
                    }
                }
            }
        }
        .chartXScale(range: .plotDimension(startPadding: 8, endPadding: 8))
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...max(1, Double(days.map(\.seconds).max() ?? 0) / 60))
        .frame(height: plotHeight)
        .accessibilityLabel("Daily focus time")
    }
}

/// Backups copied in another app. iOS asks before Deep reads them, and only
/// after the person chooses Paste backup.
@MainActor enum PasteTrace {
    static func note(_ text: String) {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        var top = scene?.keyWindow?.rootViewController
        var chain = ""
        while let next = top?.presentedViewController {
            chain += " > " + String(describing: type(of: next)) + (next.isBeingDismissed ? "(leaving)" : "")
            top = next
        }
        Logger(subsystem: "Deep", category: "Paste").notice("PASTE \(text, privacy: .public) scene=\(scene?.activationState.rawValue ?? -9) presented=\(chain, privacy: .public)")
    }
}

private enum CopiedBackups {
    private static let types: [UTType] = [.json, .utf8PlainText]

    @MainActor static func read() async -> [DesktopBackupInput] {
        var inputs: [DesktopBackupInput] = []
        PasteTrace.note("read start")
        let providers = UIPasteboard.general.itemProviders
        PasteTrace.note("providers \(providers.count)")
        for provider in providers {
            guard let type = types.map(\.identifier).first(where: provider.hasItemConformingToTypeIdentifier),
                  let data = await load(provider, as: type) else { PasteTrace.note("no data"); continue }
            PasteTrace.note("loaded \(data.count)")
            inputs.append(DesktopBackupInput(name: "Pasted backup \(inputs.count + 1)") { data })
        }
        return inputs
    }

    private static func load(_ provider: NSItemProvider, as type: String) async -> Data? {
        await withCheckedContinuation { done in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in done.resume(returning: data) }
        }
    }
}

private struct BackupPicker: UIViewControllerRepresentable {
    let completion: ([DesktopBackupInput]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    @MainActor final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: ([DesktopBackupInput]) -> Void

        init(_ completion: @escaping ([DesktopBackupInput]) -> Void) {
            self.completion = completion
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            completion(urls.map(DesktopBackupInput.pickedCopy))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            completion([])
        }
    }
}

private struct JournalPrivacyView: View {
    @EnvironmentObject private var store: JournalStore
    @Binding var isPresented: Bool
    #if !DEEP_PERSONAL
    @AppStorage("deep.widgetTitles") private var showWidgetTitles = false
    #endif
    @State private var exporting = false
    @State private var confirmingErase = false
    @State private var eraseError = false

    private var canErase: Bool {
        store.journal.active == nil && !store.importing && !store.loadFailed
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        KeepingProgressView()
                    } label: {
                        #if DEEP_PERSONAL
                        InsightActionLabel("Backup, renewal and updates", symbol: "externaldrive.badge.icloud")
                        #else
                        InsightActionLabel("Automatic backup", symbol: "externaldrive.badge.icloud")
                        #endif
                    }
                    .accessibilityIdentifier("privacy.autoBackup")
                    Button { exporting = true } label: {
                        InsightActionLabel("Export my data", symbol: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("privacy.export")
                    NavigationLink {
                        JournalRestoreView()
                    } label: {
                        InsightActionLabel("Restore from file", symbol: "arrow.down.doc")
                    }
                    .accessibilityIdentifier("privacy.restore")
                    #if !DEEP_PERSONAL
                    Toggle("Show task names in Home Screen widgets", isOn: $showWidgetTitles)
                        .accessibilityIdentifier("privacy.widgetTitles")
                    #endif
                } footer: {
                    #if !DEEP_PERSONAL
                    Text("Names are hidden by default. Anyone who can see a widget may see a name if you enable this. Notes and reflections stay out of widgets.")
                    #endif
                }
                Section {
                    Text("Deep works without an account. The developer does not collect, sell or track your activity. Your journal, ratings and drafts are stored on this iPhone. Your device backup settings may include app data.")
                    Text("Focus summaries, growth and mood trends are calculated on your device. Deep doesn’t send them to a server or an AI service.")
                } header: {
                    Text("Privacy policy")
                }
                Section("Optional connections") {
                    Text("Calendar shows upcoming events in Plan. Events you save in Apple’s editor can share your task title with the chosen calendar’s account and viewers. Reminders can sync task titles, dates, completion and a link to the task with a list you choose. That list’s account and anyone it’s shared with may see those changes.")
                    #if !DEEP_NO_SCREEN_TIME
                    Text("Screen Time can restrict chosen apps during focus and record time away. Deep stores the selection on this device. You can stop blocking or clear the selection in App blocking.")
                    #endif
                    #if !DEEP_PERSONAL
                    Text("Notifications give generic reminders. Live Activities can show timer status on the Lock Screen and paired Apple Watch. Manage permissions in iOS Settings.")
                    #else
                    Text("Notifications give generic reminders. Manage permissions in iOS Settings.")
                    #endif
                    Text("If you choose a background photo, Deep keeps a resized copy. Choose a built-in landscape and tap Done to remove the copy.")
                    Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                        InsightActionLabel("Open iPhone Settings", symbol: "gear")
                    }
                }
                Section("Copies and sharing") {
                    Text("A full journal restore replaces local entries. Restoring a CSV adds missing sessions. Choose Encrypted backup to protect a copy with a password. Other exports contain readable private text. If you choose a cloud drive or share a file, that service or recipient gets the copy you send.")
                }
                Section {
                    Button("Erase journal", role: .destructive) { confirmingErase = true }
                        .disabled(!canErase)
                        .accessibilityIdentifier("privacy.erase")
                } header: {
                    Text("Retention and deletion")
                } footer: {
                    Text("Your journal stays until you erase it or delete Deep. Erasing clears tasks, sessions, drafts and reminders scheduled by Deep, and disconnects Calendar and Reminders. It leaves appearance settings, your original photos, Calendar events, Apple Reminders, backups and exported files alone. Finish or discard an active session first.")
                }
            }
            .navigationTitle("Data & privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { isPresented = false } }
            }
            .sheet(isPresented: $exporting) { JournalExportView(report: nil) }
            .navigationDestination(isPresented: $confirmingErase) {
                List {
                    Section {
                        Text("This permanently removes tasks, sessions, notes, drafts and ratings from Deep on this iPhone. It cannot be undone.")
                        LabeledContent("Tasks", value: String(store.journal.tasks.count))
                        LabeledContent("Sessions", value: String(store.journal.sessions.count))
                    } footer: {
                        Text("Cancel to export a backup first. Calendar events, Apple Reminders and exported files are kept.")
                    }
                    Section {
                        Button("Cancel", role: .cancel) { confirmingErase = false }
                            .accessibilityIdentifier("privacy.cancelErase")
                        Button("Erase journal permanently", role: .destructive) { eraseJournal() }
                            .disabled(!canErase)
                            .accessibilityIdentifier("privacy.confirmErase")
                    }
                }
                .navigationTitle("Erase journal?")
                .navigationBarTitleDisplayMode(.inline)
                .alert("Couldn’t finish erasing", isPresented: $eraseError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Some local data may remain. Unlock your device and try erasing again.")
                }
            }
        }
    }

    private func eraseJournal() {
        guard canErase else { eraseError = true; return }
        guard store.change(hideWidgetTitles: true, { $0 = Journal() }) else { eraseError = true; return }
        #if !DEEP_PERSONAL
        showWidgetTitles = false
        #endif
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        NotificationCenter.default.post(name: .deepJournalErased, object: nil)
        do {
            try DraftRecovery.erase()
            #if !DEEP_NO_SCREEN_TIME
            try FocusShieldStore.ledger().stop(keeping: nil)
            #endif
            isPresented = false
        } catch {
            eraseError = true
        }
    }
}

struct JournalRestoreView: View {
    var damaged: Data? = nil
    @State private var savingCopy = false
    @EnvironmentObject private var store: JournalStore
    @State private var choosing = false
    @State private var reading = false
    @State private var review: JournalRecovery?
    @State private var locked: LockedJournal?
    @State private var password = ""
    @AccessibilityFocusState private var statusFocused: Bool
    @AccessibilityFocusState private var reviewFocused: Bool
    @State private var confirming = false
    @State private var status: String?

    private var blocked: Bool {
        if let damaged { return !store.loadFailed || store.damagedFile != damaged || store.importing }
        return store.journal.active != nil || store.importing || store.loadFailed
    }

    var body: some View {
        List {
            if damaged != nil {
                Section {
                    Button("Save damaged file to Files") { savingCopy = true }
                        .disabled(reading || blocked)
                } footer: {
                    Text("This copy may contain private text. Choose On My iPhone to keep it local. It preserves the original file for troubleshooting and cannot be used as a full backup.")
                }
            }
            Section {
                Button { choosing = true } label: {
                    InsightActionLabel("Choose file", symbol: "folder")
                }
                .accessibilityIdentifier("restore.choose")
                .disabled(reading || blocked)
                if reading { ProgressView("Checking file") }
            } footer: {
                if damaged != nil {
                    Text("Select an encrypted backup or full JSON journal exported from Deep for iPhone. A CSV cannot replace a damaged journal.")
                } else if blocked {
                    Text("Finish or discard the timer and wait for any import to finish.")
                } else {
                    Text("Choose an encrypted backup or iPhone journal JSON to replace your journal, or a Deep sessions CSV to add missing sessions. You can check the file before saving.")
                }
            }
            if let locked {
                Section("Encrypted backup") {
                    SecureField("Backup password", text: $password)
                    Button("Unlock and review") { unlock(locked) }
                        .disabled(password.isEmpty)
                    Button("Cancel", role: .cancel) {
                        self.locked = nil
                        password = ""
                        status = nil
                    }
                }
                .disabled(blocked || reading)
            }
            if let review {
                Section {
                    if let date = review.exportedAt {
                        LabeledContent("Exported", value: date.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent("Tasks", value: String(review.result.tasks.count))
                    } else {
                        LabeledContent("Duplicates skipped", value: String(review.skipped))
                    }
                    LabeledContent(review.replaces ? "Sessions" : "New sessions", value: String(review.sessionCount))
                    if review.result.active != nil {
                        Text("An unfinished timer returns paused. A finished session will be ready for review.")
                    }
                } header: {
                    Text("Review restore").accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($reviewFocused)
                }
                Section {
                    if review.replaces {
                        Button("Replace journal", role: .destructive) { confirming = true }
                            .accessibilityIdentifier("restore.replace")
                    } else if review.sessionCount > 0 {
                        Button("Add sessions") { confirming = true }
                            .accessibilityIdentifier("restore.add")
                    } else {
                        Text("All sessions are already here.")
                    }
                    Button("Cancel", role: .cancel) { self.review = nil }
                } footer: {
                    if review.replaces {
                        #if !DEEP_PERSONAL
                        Text("Widget task names will be hidden until you turn them on again.")
                        #endif
                        if damaged != nil {
                            Text("This permanently replaces the damaged file, clears drafts and alerts, and disconnects Calendar and Reminders. Save a copy first if you want to keep the original.")
                        } else {
                            Text("This replaces \(review.original.tasks.count) tasks and \(review.original.sessions.count) sessions, clears drafts and scheduled alerts, and disconnects Calendar and Reminders. Export a copy of your current journal first if you want to keep it.")
                        }
                    } else {
                        Text("CSV keeps existing tasks and sessions. Checklists, timer state and task links require a full journal.")
                    }
                }
                .disabled(blocked || reading)
            }
            if let status {
                Section {
                    Text(status).accessibilityIdentifier("restore.status")
                        .accessibilityFocused($statusFocused)
                }
            }
        }
        .onChange(of: status) { _, message in statusFocused = message != nil }
        .onChange(of: review != nil) { _, ready in reviewFocused = ready }
        .navigationTitle("Restore from file")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $savingCopy, document: damaged.map { JournalDocument(data: $0) },
                      contentType: .json, defaultFilename: "Deep-Damaged-Journal") { result in
            switch result {
            case .success: status = "Original file copied. Your journal is unchanged."
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { status = "Couldn’t copy the file. Try another location." }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: damaged == nil ? [.json, .commaSeparatedText] : [.json]) { selection in
            do {
                let input = DesktopBackupInput.document(try selection.get())
                prepare(input)
            } catch {
                if (error as? CocoaError)?.code != .userCancelled {
                    status = "Couldn’t read the file. Your journal is unchanged."
                }
            }
        }
        .alert(review?.replaces == true ? "Replace this journal?" : "Add these sessions?",
               isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            if review?.replaces == true {
                Button("Replace journal", role: .destructive) { restore() }
            } else {
                Button("Add sessions") { restore() }
            }
        } message: {
            Text(review?.replaces == true ? "Only the tasks and history in this file will remain. This cannot be undone." : "Your existing journal will be kept.")
        }
    }

    private func prepare(_ input: DesktopBackupInput) {
        guard !blocked, !reading else { return }
        let original = store.journal
        review = nil
        locked = nil
        password = ""
        status = nil
        reading = true
        Task { @MainActor in
            defer { reading = false }
            do {
                let (encrypted, preview) = try await Task.detached(priority: .userInitiated) { () throws -> (LockedJournal?, JournalRecovery?) in
                    let data = try input.read()
                    if let encrypted = LockedJournal.recognize(data) { return (encrypted, nil) }
                    return (nil, try JournalRecovery(data, current: original))
                }.value
                if let encrypted { locked = encrypted; return }
                guard let candidate = preview else { throw RecoveryIssue.invalid }
                guard store.journal == original else { throw RecoveryIssue.changed }
                guard damaged == nil || candidate.replaces else { throw RecoveryIssue.invalid }
                review = candidate
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func unlock(_ box: LockedJournal) {
        guard !blocked, !reading else { return }
        let original = store.journal
        let phrase = password
        password = ""
        reading = true
        status = nil
        Task { @MainActor in
            defer { reading = false }
            do {
                let candidate = try await Task.detached(priority: .userInitiated) {
                    try JournalRecovery(box.unlock(phrase), current: original)
                }.value
                guard store.journal == original else { throw RecoveryIssue.changed }
                guard candidate.replaces else { throw RecoveryIssue.invalid }
                locked = nil
                review = candidate
            } catch { status = error.localizedDescription }
        }
    }

    private func restore() {
        guard let review, !blocked, !reading else { return }
        self.review = nil
        guard review.original == store.journal else { status = RecoveryIssue.changed.localizedDescription; return }
        guard store.restore(review, damaged: damaged) else {
            status = "Couldn’t save the file. Your journal is unchanged."
            return
        }
        if review.replaces {
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            NotificationCenter.default.post(name: .deepJournalErased, object: nil)
            do { try DraftRecovery.erase() } catch {
                if damaged != nil { store.message = "Journal restored. Some old drafts could not be cleared." }
                else { status = "Journal restored. Some old drafts could not be cleared." }
                return
            }
        }
        if damaged != nil { store.message = "Journal restored." }
        status = review.replaces ? "Journal restored." : "Added \(review.sessionCount) sessions."
    }
}
