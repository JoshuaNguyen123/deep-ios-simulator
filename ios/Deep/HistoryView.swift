import Charts
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @State private var choosingFile = false
    @State private var showingImport = false
    @State private var query = ""
    @State private var notesOnly = false

    var body: some View {
        NavigationStack {
            Group {
                if store.journal.sessions.isEmpty {
                    ContentUnavailableView("No sessions yet", systemImage: "clock",
                                           description: Text("Saved focus blocks and pickup notes appear here."))
                } else {
                    let calendar = localCalendar
                    let matches = store.journal.matchingSessions(query: query, notesOnly: notesOnly)
                    let filtering = notesOnly || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    let byDay = Dictionary(grouping: matches) { calendar.startOfDay(for: $0.startedAt) }
                    List {
                        if filtering {
                            if matches.isEmpty {
                                ContentUnavailableView {
                                    Label("No matching sessions", systemImage: "magnifyingglass")
                                } actions: {
                                    Button("Clear filters") { query = ""; notesOnly = false }
                                }.listRowBackground(Color.clear)
                            } else {
                                let count = matches.count
                                Section(notesOnly ? "Sessions with notes" : "Search results") {
                                    LabeledContent(count == 1 ? "1 session" : "\(count) sessions",
                                                   value: durationLabel(matches.reduce(0) { $0 + $1.seconds }))
                                        .accessibilityElement(children: .combine)
                                        .accessibilityIdentifier("history.matchSummary")
                                }
                            }
                        } else {
                            Section {
                                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                                    WeekHistorySummary(days: DailyFocusTotal.lastSevenDays(
                                        ending: timeline.date, calendar: calendar, entriesByDay: byDay))
                                }
                                .listRowBackground(
                                    Color(uiColor: .secondarySystemGroupedBackground)
                                        .overlay(FocusStyle.slate.opacity(0.07))
                                )
                            }
                        }
                        ForEach(byDay.keys.sorted(by: >), id: \.self) { day in
                            Section {
                                ForEach((byDay[day] ?? []).sorted { $0.startedAt > $1.startedAt }) { entry in
                                    NavigationLink(value: entry.id) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.title).font(.headline)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Text("\(entry.startedAt, style: .time) · \(durationLabel(entry.seconds))")
                                                .font(.subheadline).foregroundStyle(.secondary)
                                            if let note = entry.note {
                                                HStack(alignment: .firstTextBaseline, spacing: 7) {
                                                    Image(systemName: "quote.opening")
                                                        .font(.caption).foregroundStyle(FocusStyle.metal)
                                                        .accessibilityHidden(true)
                                                    Text(note).fixedSize(horizontal: false, vertical: true)
                                                }
                                                .padding(.top, 3)
                                            }
                                        }
                                        .padding(.vertical, 4)
                                    }
                                    .accessibilityIdentifier("history.entry")
                                    .accessibilityHint("Opens the pickup note for editing")
                                }
                            } header: {
                                Text(day, format: .dateTime.month(.wide).day().year()).textCase(nil)
                            }
                        }
                    }.listStyle(.insetGrouped)
                        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Tasks and notes")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("History")
            .navigationDestination(for: String.self) { id in
                if let entry = store.journal.sessions.first(where: { $0.id == id }) {
                    SessionNoteEditor(entry: entry)
                }
            }
            .toolbar {
                if !store.journal.sessions.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Toggle("Only sessions with notes", isOn: $notesOnly).menuActionDismissBehavior(.enabled)
                        } label: {
                            Image(systemName: notesOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel("History filters").accessibilityValue(notesOnly ? "Only sessions with notes" : "All sessions")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingImport = true } label: { Image(systemName: "square.and.arrow.down") }
                        .accessibilityLabel("Import Deep backup")
                }
            }
            .confirmationDialog("Import desktop tasks and focus history?", isPresented: $showingImport, titleVisibility: .visible) {
                Button("Choose JSON backup") { choosingFile = true }
            } message: { Text("Adds scheduled and Later tasks, their checklists, and saved focus sessions. Existing entries are kept.") }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
                switch result {
                case let .success(url): store.importBackup(url)
                case let .failure(error):
                    if (error as NSError).code != NSUserCancelledError { store.message = error.localizedDescription }
                }
            }
        }
    }

    private var localCalendar: Calendar {
        var local = calendar
        local.timeZone = timeZone
        return local
    }
}

private struct SessionNoteEditor: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @State private var note: String
    let entry: FocusEntry

    init(entry: FocusEntry) {
        self.entry = entry
        _note = State(initialValue: entry.note ?? "")
    }

    var body: some View {
        Form {
            Section {
                SessionNoteHeader(entry: entry)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section("Where should I pick up?") {
                TextField("Optional note", text: $note, axis: .vertical)
                    .lineLimit(4...12)
                    .tint(FocusStyle.metal)
                    .accessibilityIdentifier("history.note")
            }
        }
        .navigationTitle("Session note")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if store.change({ $0.updateSessionNote(id: entry.id, note: note) }) { dismiss() }
                }
                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines) == (entry.note ?? ""))
            }
        }
    }
}

private struct SessionNoteHeader: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let entry: FocusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.startedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.subheadline.weight(.medium))
            Text(entry.title)
                .font(.system(.title, design: .serif, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Label(durationLabel(entry.seconds), systemImage: "timer")
                .font(.subheadline.weight(.medium))
                .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.bottom, 17).padding(.top, 42)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { geometry in
                Image("BlueHour").resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .overlay {
                        LinearGradient(colors: [
                            FocusStyle.night.opacity(contrast == .increased ? 0.92 : 0.73),
                            FocusStyle.night.opacity(0.18)
                        ], startPoint: .bottomLeading, endPoint: .topTrailing)
                    }
                    .overlay {
                        LinearGradient(colors: [.clear, FocusStyle.night.opacity(0.82)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct WeekHistorySummary: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var plotHeight: CGFloat = 70
    let days: [DailyFocusTotal]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(alignment: .center, spacing: 16) {
                    total.fixedSize(horizontal: true, vertical: false)
                    plot.frame(minWidth: 138)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                total
                plot
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.week")
    }

    private var total: some View {
        let seconds = days.reduce(0) { $0 + $1.seconds }
        return VStack(alignment: .leading, spacing: 5) {
            Text("Last 7 days").font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text(durationLabel(seconds))
                .font(.system(.title, design: .serif, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Total focused time")
                .accessibilityValue(durationLabel(seconds))
        }
    }

    private var plot: some View {
        Chart(days) { item in
            BarMark(
                x: .value("Day", item.day, unit: .day),
                y: .value("Focused minutes", Double(item.seconds) / 60),
                width: .ratio(0.55)
            )
            .cornerRadius(4)
            .foregroundStyle(item.day == days.last?.day ? FocusStyle.metal : FocusStyle.slate)
            .accessibilityLabel(item.day.formatted(.dateTime.weekday(.wide).month().day()))
            .accessibilityValue(durationLabel(item.seconds))
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) {
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...max(1, Double(days.map(\.seconds).max() ?? 0) / 60))
        .frame(height: plotHeight)
        .accessibilityLabel("Daily focus time")
    }
}
