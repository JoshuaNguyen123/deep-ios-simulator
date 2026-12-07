import Charts
import SwiftUI

private extension InsightPeriod {
    var title: String {
        switch self {
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        case .quarter: return "Last 90 days"
        case let .year(year): return String(year)
        case .all: return "All time"
        }
    }
}

struct FocusInsightsView: View {
    let entries: [FocusEntry]
    let calendar: Calendar
    let openEntry: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var period: InsightPeriod = .week
    @State private var shareReport: FocusShareReport?
    @State private var choosingPeriod = false
    @State private var showingMeasures = false
    @State private var report: FocusInsights?
    @State private var loadedPeriod: InsightPeriod?

    private struct ReportKey: Equatable {
        let entries: [FocusEntry]
        let period: InsightPeriod
        let day: Date
        let calendar: Calendar
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let key = ReportKey(entries: entries, period: period,
                                    day: calendar.startOfDay(for: timeline.date), calendar: calendar)
                Group {
                    if let report, loadedPeriod == period {
                        dashboard(report)
                    } else {
                        ProgressView("Loading insights")
                    }
                }
                .task(id: key) {
                    let now = timeline.date
                    let work = Task.detached(priority: .userInitiated) {
                        FocusInsights(entries: key.entries, period: key.period, now: now, calendar: key.calendar)
                    }
                    let next = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                    guard !Task.isCancelled else { return }
                    report = next
                    loadedPeriod = key.period
                }
            }
            .navigationTitle("Insights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let report, loadedPeriod == period, !report.entries.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            shareReport = FocusShareReport(report, calendar: calendar, formatDuration: durationLabel)
                        } label: {
                            Label("Share focus summary", systemImage: "square.and.arrow.up")
                        }.accessibilityIdentifier("insights.share")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(isPresented: $choosingPeriod) { periodPicker }
        .sheet(item: $shareReport) { FocusShareView(report: $0) }
    }

    private func dashboard(_ report: FocusInsights) -> some View {
        let heading = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout())
        return List {
            Section {
                VStack(alignment: .leading, spacing: 9) {
                    heading {
                        Text("Focus time").font(.subheadline).foregroundStyle(.secondary)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Button { choosingPeriod = true } label: {
                            HStack(spacing: 5) {
                                Text(period.title)
                                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Period, \(period.title)")
                        .accessibilityIdentifier("insights.period")
                    }
                    Text(durationLabel(report.seconds))
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .accessibilityLabel("Focused time, \(durationLabel(report.seconds))")
                        .accessibilityIdentifier("insights.total")
                    if let previous = report.previousSeconds, previous > 0 {
                        let delta = report.seconds - previous
                        Text(comparison(delta)).font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("insights.comparison")
                    }
                    if !report.entries.isEmpty {
                        InsightTimeline(report: report, calendar: calendar, openEntry: openEntry).id(period)
                            .padding(.top, 5)
                    }
                }
                .padding(.vertical, 6)
            }
            if report.entries.isEmpty {
                ContentUnavailableView("No focus time in this period", systemImage: "chart.bar",
                                       description: Text("Choose another period to see earlier work."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    if typeSize.isAccessibilitySize {
                        LabeledContent("Sessions", value: String(report.entries.count))
                        LabeledContent("Active days", value: "\(report.activeDays) of \(report.dayCount)")
                    } else {
                        HStack {
                            measure("Sessions", value: "\(report.entries.count)")
                            Divider().padding(.vertical, 2)
                            measure("Active days", value: "\(report.activeDays) of \(report.dayCount)")
                        }.padding(.vertical, 3)
                    }
                    Button {
                        showingMeasures.toggle()
                    } label: {
                        HStack {
                            Text("Session details")
                            Spacer()
                            Image(systemName: showingMeasures ? "chevron.down" : "chevron.forward")
                                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Session details")
                    .accessibilityValue(showingMeasures ? "Expanded" : "Collapsed")
                    if showingMeasures {
                        LabeledContent("Average session", value: durationLabel(report.averageBlock))
                        LabeledContent("Longest session", value: durationLabel(report.longest))
                        LabeledContent("Per active day", value: durationLabel(report.perActiveDay))
                        if report.knownTargets > 0 {
                            LabeledContent("Ran to target", value: "\(report.reachedTarget) of \(report.knownTargets)")
                                .accessibilityHint("Uses sessions with a recorded target, within 30 seconds of the planned duration.")
                        }
                    }
                }
                Section {
                    NavigationLink {
                        InsightPatterns(report: report, calendar: calendar)
                    } label: { Label("Focus patterns", systemImage: "clock") }
                    NavigationLink {
                        InsightGroups(report: report, openEntry: openEntry)
                    } label: { Label("Tasks and subjects", systemImage: "list.bullet") }
                    .accessibilityIdentifier("insights.work")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var periodPicker: some View {
        let now = Date.now
        let years = Set(entries.lazy.filter { $0.seconds > 0 && $0.startedAt <= now }
            .map { calendar.component(.year, from: $0.startedAt) }).union([calendar.component(.year, from: now)])
        return NavigationStack {
            List {
                Section {
                    ForEach([InsightPeriod.week, .month, .quarter, .all], id: \.self) { periodOption($0) }
                }
                Section("Year") {
                    ForEach(years.sorted(by: >), id: \.self) { periodOption(.year($0)) }
                }
            }
            .navigationTitle("Period")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosingPeriod = false } }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func periodOption(_ item: InsightPeriod) -> some View {
        Button {
            period = item
            choosingPeriod = false
        } label: {
            HStack {
                Text(item.title).foregroundStyle(.primary)
                Spacer()
                if item == period { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(item == period ? .isSelected : [])
    }

    private func comparison(_ delta: Int) -> String {
        let reference: String
        switch period {
        case let .year(y): reference = "the same period in \(y - 1)"
        default: reference = "the previous \(period == .week ? 7 : (period == .month ? 30 : 90)) days"
        }
        if abs(delta) < 60 { return "About the same as \(reference)" }
        return "\(durationLabel(abs(delta))) \(delta > 0 ? "more" : "less") than \(reference)"
    }

    private func measure(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.medium)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct InsightTimeline: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let report: FocusInsights
    let calendar: Calendar
    let openEntry: (String) -> Void
    @State private var selection: String?
    private var selectedIndex: Int? {
        guard let selection, let index = Int(selection) else { return nil }
        return report.buckets.indices.contains(index) ? index : nil
    }

    var body: some View {
        let buckets = report.buckets
        let last = max(0, buckets.count - 1)
        let ticks = Array(Set(typeSize.isAccessibilitySize ? [0, last] : [0, last / 3, 2 * last / 3, last])).sorted()
        let inHours = (buckets.map(\.seconds).max() ?? 0) >= 7200
        let unit = inHours ? "Hours" : "Minutes"
        VStack(alignment: .leading, spacing: 6) {
            Chart(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                BarMark(x: .value("Period", String(index)),
                        y: .value(unit, Double(bucket.seconds) / (inHours ? 3600 : 60)),
                        width: .ratio(0.68))
                    .cornerRadius(2)
                    .foregroundStyle(index == selectedIndex ? FocusStyle.metal : FocusStyle.slate)
                    .accessibilityLabel(label(bucket.date, compact: false))
                    .accessibilityValue(durationLabel(bucket.seconds))
            }
            .chartXScale(domain: buckets.indices.map { String($0) })
            .chartXAxis {
                AxisMarks(values: ticks.map { String($0) }) { value in
                    if let category = value.as(String.self), let index = Int(category), buckets.indices.contains(index) {
                        let anchor: UnitPoint = index == 0 ? .topLeading : (index == last ? .topTrailing : .top)
                        AxisValueLabel(centered: true, anchor: anchor) {
                            Text(label(buckets[index].date, compact: true))
                        }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
            .chartXSelection(value: $selection)
            .frame(height: typeSize.isAccessibilitySize ? 156 : 126)
            .accessibilityLabel("Focused time by \(unitName)")
            .accessibilityIdentifier("insights.timeline")
            let selected = selectedIndex.map { buckets[$0] }
            NavigationLink {
                if let selected, selected.sessionCount > 0 {
                    sessionsView(selected)
                } else {
                    List(buckets.reversed().filter { $0.sessionCount > 0 }) { bucket in
                        NavigationLink {
                            sessionsView(bucket)
                        } label: {
                            MetadataRow(value: durationLabel(bucket.seconds)) {
                                Text(label(bucket.date, compact: false))
                            }
                        }
                        .accessibilityIdentifier("insights.date." + Journal.dayKey(bucket.date, zone: calendar.timeZone))
                    }
                    .navigationTitle("Focus by date")
                }
            } label: {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    Text(selected.map { label($0.date, compact: false) + " · " + durationLabel($0.seconds) }
                         ?? "\(unit) per \(unitName)")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                    HStack(spacing: 4) {
                        Text((selected?.sessionCount ?? 0) > 0 ? "View sessions" : "View dates")
                            .font(.footnote.weight(.medium))
                        Image(systemName: "chevron.forward").font(.caption2).accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("insights.dates")
        }
    }

    private func sessionsView(_ bucket: FocusInsights.Bucket) -> some View {
        InsightSessionList(title: label(bucket.date, compact: false), entries: report.sessions(in: bucket, calendar: calendar),
                           openEntry: openEntry)
    }

    private var unitName: String {
        switch report.bucketUnit { case .year: return "year"; case .month: return "month"; case .weekOfYear: return "week"; default: return "day" }
    }

    private func label(_ date: Date, compact: Bool) -> String {
        var format: Date.FormatStyle
        switch report.bucketUnit {
        case .year: format = .dateTime.year()
        case .month: format = compact ? .dateTime.month(.abbreviated) : .dateTime.month(.wide).year()
        case .weekOfYear: format = .dateTime.month().day()
        default:
            if compact, report.buckets.count == 7 { format = .dateTime.weekday(.abbreviated) }
            else { format = compact ? .dateTime.month().day() : .dateTime.weekday(.abbreviated).month().day() }
        }
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        let text = date.formatted(format)
        return !compact && report.bucketUnit == .weekOfYear ? "Week of \(text)" : text
    }
}

private struct InsightGroups: View {
    let report: FocusInsights
    let openEntry: (String) -> Void
    @State private var bySubject = false

    var body: some View {
        List {
            Picker("Group focus time", selection: $bySubject) {
                Text("Task").tag(false)
                Text("Subject").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if bySubject && report.subjects.isEmpty {
                ContentUnavailableView("No subjects in this period", systemImage: "tag", description:
                    Text("Name a task “Writing — First chapter” to group its focus time under Writing."))
                    .listRowBackground(Color.clear)
            } else {
                ForEach(bySubject ? report.subjects : report.tasks) { group in
                    groupLink(group)
                }
            }
        }
        .navigationTitle("Tasks and subjects")
    }

    private func groupLink(_ group: FocusInsights.Group) -> some View {
        NavigationLink {
            InsightSessionList(title: group.name, entries: group.entries, openEntry: openEntry)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(group.name, value: durationLabel(group.seconds))
                ProgressView(value: Double(group.seconds), total: Double(report.seconds))
                    .tint(FocusStyle.slate).accessibilityHidden(true)
            }.padding(.vertical, 3)
        }
        .accessibilityIdentifier("insights.group.\(group.id)")
    }
}

private struct InsightSessionList: View {
    let title: String
    let entries: [FocusEntry]
    let openEntry: (String) -> Void

    var body: some View {
        List(entries) { entry in
            Button { openEntry(entry.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title).font(.headline)
                    Text("\(entry.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(durationLabel(entry.seconds))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityIdentifier("insights.session.\(entry.id)")
        }
        .navigationTitle(title)
    }
}

private struct InsightPatterns: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let report: FocusInsights
    let calendar: Calendar
    @State private var byHour = true
    @State private var selectedWeekday: Int?

    var body: some View {
        let weekdayOrder = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
        let hours = selectedWeekday.map { report.hoursByWeekday[$0] } ?? report.hourly
        let values = byHour ? hours : report.weekdayAverages
        let order = byHour ? Array(0..<24) : weekdayOrder
        let ticks = typeSize.isAccessibilitySize
            ? (byHour ? [0, 12] : [weekdayOrder[0], weekdayOrder[6]])
            : (byHour ? [0, 6, 12, 18] : order)
        let ranked = order.filter { values[$0] > 0 }.sorted { values[$0] > values[$1] }
        List {
            Section {
                Picker("Group focus time", selection: $byHour) {
                    Text("Time of day").tag(true)
                    Text("Weekday").tag(false)
                }.pickerStyle(.segmented)
                if byHour {
                    Picker("Day", selection: $selectedWeekday) {
                        Text("All weekdays").tag(nil as Int?)
                        ForEach(weekdayOrder, id: \.self) { day in
                            Text(calendar.weekdaySymbols[day]).tag(Optional(day))
                        }
                    }.pickerStyle(.menu)
                }
                Chart(order, id: \.self) { index in
                    BarMark(x: .value("Time", label(index, short: true)),
                            y: .value("Minutes", Double(values[index]) / 60))
                        .foregroundStyle(FocusStyle.slate).cornerRadius(2)
                        .accessibilityLabel(label(index)).accessibilityValue(durationLabel(values[index]))
                }
                .chartXAxis {
                    AxisMarks(values: ticks.map { label($0, short: true) }) {
                        AxisValueLabel()
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
                .frame(height: 145).padding(.vertical, 8)
            } footer: {
                if !byHour { Text("Days without focus count toward each weekday’s average.") }
                if report.estimatedSessions == 0 {
                    Text("Counts only the time your timer ran.")
                } else if report.estimatedSessions == report.entries.count {
                    Text("These sessions have totals only. Each total is spread across the hours the session covered.")
                } else {
                    Text("Recorded intervals exclude pauses. \(report.estimatedSessions) of \(report.entries.count) sessions have totals only and use estimates.")
                }
            }
            Section(byHour ? "Focus by hour" : "Average by weekday") {
                if ranked.isEmpty { Text("No focus time").foregroundStyle(.secondary) }
                ForEach(ranked, id: \.self) { index in
                    if byHour {
                        LabeledContent(label(index), value: durationLabel(values[index]))
                    } else {
                        Button {
                            selectedWeekday = index
                            byHour = true
                        } label: {
                            LabeledContent(label(index)) {
                                HStack(spacing: 6) {
                                    Text(durationLabel(values[index]))
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                }
                            }
                        }.buttonStyle(.plain).accessibilityHint("Shows focus by hour for this weekday")
                    }
                }
            }
            if let start = report.typicalStart, let end = report.typicalEnd {
                Section {
                    LabeledContent("First session", value: clockTime(start))
                    LabeledContent("Last finish", value: clockTime(end))
                    if let peak = report.peakHour { LabeledContent("Busiest hour", value: clockTime(peak * 60)) }
                } header: { Text("Typical focus day") } footer: {
                    Text("Start and finish are the median of your active days in this period.")
                }
            }
        }
        .navigationTitle("Focus patterns")
    }

    private func label(_ index: Int, short: Bool = false) -> String {
        if !byHour { return short ? calendar.shortWeekdaySymbols[index] : calendar.weekdaySymbols[index] }
        return clockTime(index * 60, hourOnly: true)
    }

    private func clockTime(_ minutes: Int, hourOnly: Bool = false) -> String {
        let date = calendar.date(from: DateComponents(year: 2001, month: 1, day: 15,
                                                      hour: minutes % 1440 / 60, minute: minutes % 60))!
        var format = hourOnly ? Date.FormatStyle.dateTime.hour() : Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = calendar.timeZone
        let text = date.formatted(format)
        return minutes >= 1440 ? "\(text) (+\(minutes / 1440)d)" : text
    }
}
