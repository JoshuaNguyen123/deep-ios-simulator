import Accessibility
import Charts
import SwiftUI
import UIKit

private extension InsightPeriod {
    func title(calendar: Calendar) -> String {
        switch self {
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        case .quarter: return "Last 90 days"
        case let .year(date): return Self.yearTitle(containing: date, calendar: calendar)
        case .all: return "All time"
        }
    }
}

private enum InsightDateDestination: Hashable {
    case allDates, bucket(Date)
}

struct FocusInsightsView: View {
    let entries: [FocusEntry]
    let tasks: [FocusTask]
    let calendar: Calendar
    let openFocus: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var period: InsightPeriod = .week
    @State private var shareReport: FocusShareReport?
    @State private var choosingPeriod = false
    @State private var showingMeasures = false
    @State private var report: FocusInsights?
    @State private var loadedPeriod: InsightPeriod?
    @State private var dateDestination: InsightDateDestination?
    @State private var dateReport: (report: FocusInsights, calendar: Calendar)?

    private struct ReportKey: Equatable {
        let entries: [FocusEntry]
        let tasks: [FocusTask]
        let period: InsightPeriod
        let day: Date
        let calendar: Calendar
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let key = ReportKey(entries: entries, tasks: tasks, period: period,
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
                        FocusInsights(entries: key.entries, tasks: key.tasks, period: key.period, now: now, calendar: key.calendar)
                    }
                    let next = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                    guard !Task.isCancelled else { return }
                    report = next
                    loadedPeriod = key.period
                }
            }
            .navigationDestination(item: $dateDestination) { destination in
                if let dateReport {
                    InsightDateList(report: dateReport.report, calendar: dateReport.calendar,
                                    destination: destination, openFocus: openFocus)
                }
            }
            .onChange(of: dateDestination) { _, destination in
                if destination == nil { dateReport = nil }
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
        .tint(FocusStyle.slate)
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
                        Text("Focus time").font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Button { choosingPeriod = true } label: {
                            HStack(spacing: 5) {
                                Text(period.title(calendar: calendar))
                                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Period, \(period.title(calendar: calendar))")
                        .accessibilityIdentifier("insights.period")
                    }
                    Text(durationLabel(report.seconds))
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.largeTitle.bold()).monospacedDigit()
                        .accessibilityLabel("Focused time, \(durationLabel(report.seconds))")
                        .accessibilityIdentifier("insights.total")
                    if let previous = report.previousSeconds, previous > 0 {
                        let delta = report.seconds - previous
                        Text(comparison(delta)).font(.footnote).foregroundStyle(FocusStyle.supportingText)
                            .accessibilityIdentifier("insights.comparison")
                    }
                    if !report.entries.isEmpty {
                        InsightTimeline(report: report, calendar: calendar) { destination in
                            // Keep the source rows the reader opened while the rolling report advances at midnight.
                            dateReport = (report, calendar)
                            dateDestination = destination
                        }.id(period)
                            .padding(.top, 5)
                    }
                }
                .padding(.vertical, 6)
            }
            if report.latestSessionDate != nil {
                NavigationLink {
                    FocusGrowthView()
                } label: { InsightActionLabel("My growth · All time", symbol: "leaf") }
                    .accessibilityIdentifier("insights.growth")
                if let top = report.subjects.first(where: { $0.id != "none" }) {
                    NavigationLink {
                        InsightGroups(report: report, period: period.title(calendar: calendar),
                                      openFocus: openFocus, bySubject: true)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "number").foregroundStyle(FocusStyle.sage)
                                .frame(width: 23).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Time by subject")
                                Text("\(top.name) · \(durationLabel(top.seconds))")
                                    .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .accessibilityIdentifier("insights.subjects")
                }
            }
            if report.entries.isEmpty {
                if let date = report.latestSessionDate, let year = calendar.dateInterval(of: .year, for: date) {
                    Section {
                        Button { period = .year(year.start) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("View \(InsightPeriod.yearTitle(containing: date, calendar: calendar))")
                                        .font(.body.weight(.medium))
                                    Text("Last session on \(date, format: .dateTime.month(.wide).day().year())")
                                        .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("insights.lastActiveYear")
                    }
                } else {
                    ContentUnavailableView("No focus time yet", systemImage: "chart.bar",
                                           description: Text("Save a session with recorded time to see your report."))
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    if typeSize.isAccessibilitySize {
                        LabeledContent("Sessions", value: report.entries.count.formatted())
                        LabeledContent("Active days", value: "\(report.activeDays.formatted()) of \(report.dayCount.formatted())")
                    } else {
                        HStack {
                            measure("Sessions", value: report.entries.count.formatted())
                            Divider().padding(.vertical, 2)
                            measure("Active days", value: "\(report.activeDays.formatted()) of \(report.dayCount.formatted())")
                        }.padding(.vertical, 3)
                    }
                    Button {
                        showingMeasures.toggle()
                    } label: {
                        HStack {
                            Text("Session details")
                            Spacer()
                            Image(systemName: showingMeasures ? "chevron.down" : "chevron.forward")
                                .font(.footnote.weight(.semibold)).foregroundStyle(FocusStyle.supportingText)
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
                            LabeledContent("Ran to target", value: "\(report.reachedTarget.formatted()) of \(report.knownTargets.formatted())")
                                .accessibilityHint("Uses sessions with a recorded target, within 30 seconds of the planned duration.")
                        }
                        if let pace = report.taskPace {
                            NavigationLink {
                                InsightTaskPace(pace: pace, openFocus: openFocus)
                            } label: {
                                MetadataRow(value: pace.medianRatio.formatted(.percent)) { Text("Task pace") }
                            }
                            .accessibilityHint("Compare focus time with the targets of finished tasks")
                            .accessibilityIdentifier("insights.pace")
                        }
                        if let stretches = report.timerStretches {
                            LabeledContent("In one stretch", value: "\(stretches.singleStretch.formatted()) of \(stretches.sessions.formatted())")
                                .accessibilityIdentifier("insights.singleStretch")
                            if stretches.singleStretch < stretches.sessions, let id = stretches.longestSessionID {
                                NavigationLink {
                                    SessionNoteDestination(entryID: id, openFocus: openFocus)
                                } label: {
                                    MetadataRow(value: durationLabel(stretches.longestSeconds)) { Text("Longest stretch") }
                                }
                                .accessibilityIdentifier("insights.longestStretch")
                            }
                        }
                    }
                } footer: {
                    if showingMeasures, report.timerStretches != nil {
                        Text("A stretch is time the timer ran continuously. This uses sessions of at least five minutes with recorded intervals.")
                    }
                }
                Section {
                    WindowInvitation(rhythm: report.rhythm, period: period.title(calendar: calendar), openFocus: openFocus)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section {
                    NavigationLink {
                        InsightPatterns(report: report, calendar: calendar, openFocus: openFocus)
                    } label: { InsightActionLabel("Focus patterns", symbol: "clock") }
                    NavigationLink {
                        InsightGroups(report: report, period: period.title(calendar: calendar), openFocus: openFocus)
                    } label: { InsightActionLabel("Tasks and subjects", symbol: "list.bullet") }
                    .accessibilityIdentifier("insights.work")
                    NavigationLink {
                        FocusHeatmap(report: report, calendar: calendar, openFocus: openFocus)
                    } label: { InsightActionLabel("Focus heatmap", symbol: "square.grid.3x3.fill") }
                    .accessibilityIdentifier("insights.heatmap")
                    NavigationLink {
                        FocusQualityView(report: report, comparisonPeriod: referencePeriod, openFocus: openFocus)
                    } label: { InsightActionLabel("Focus quality", symbol: "waveform.path.ecg") }
                    .accessibilityIdentifier("insights.quality")
                    NavigationLink {
                        MoodTrendView(trend: report.moodTrend, calendar: calendar, openFocus: openFocus)
                    } label: { InsightActionLabel("Mood trend", symbol: "face.smiling") }
                    .accessibilityIdentifier("insights.mood")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var periodPicker: some View {
        NavigationStack {
            List {
                Section {
                    ForEach([InsightPeriod.week, .month, .quarter, .all], id: \.self) { periodOption($0) }
                }
                Section("Year") {
                    ForEach(report?.availableYears ?? [], id: \.self) { periodOption(.year($0)) }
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
                Text(item.title(calendar: calendar)).foregroundStyle(.primary)
                Spacer()
                if item == period { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(item == period ? .isSelected : [])
    }

    private var referencePeriod: String {
        switch period {
        case let .year(date):
            let year = calendar.dateInterval(of: .year, for: date)!
            return "the same period in " + InsightPeriod.yearTitle(containing: year.start.addingTimeInterval(-1), calendar: calendar)
        case .all: return ""
        default: return "the previous \(period == .week ? 7 : (period == .month ? 30 : 90)) days"
        }
    }

    private func comparison(_ delta: Int) -> String {
        let reference = referencePeriod
        if abs(delta) < 60 { return "About the same as \(reference)" }
        return "\(durationLabel(abs(delta))) \(delta > 0 ? "more" : "less") than \(reference)"
    }

    private func measure(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(FocusStyle.supportingText)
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
    let showDates: (InsightDateDestination) -> Void
    @State private var selectedDate: Date?
    private var selectedIndex: Int? {
        guard let selectedDate else { return nil }
        return report.buckets.firstIndex { $0.date == selectedDate }
    }

    var body: some View {
        let buckets = report.buckets
        let highlighted = selectedIndex
        let last = max(0, buckets.count - 1)
        let ticks = Array(Set(typeSize.isAccessibilitySize ? [0, last] : [0, last / 3, 2 * last / 3, last])).sorted()
        let inHours = max(buckets.map(\.seconds).max() ?? 0, report.previousWeek?.max() ?? 0) >= 7200
        let unit = inHours ? "Hours" : "Minutes"
        VStack(alignment: .leading, spacing: 6) {
            Chart(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                if let prior = report.previousWeek, prior.indices.contains(index) {
                    BarMark(x: .value("Period", String(index)),
                            yStart: .value(unit, 0.0),
                            yEnd: .value(unit, Double(prior[index]) / (inHours ? 3600 : 60)),
                            width: .ratio(0.86))
                        .cornerRadius(4)
                        .foregroundStyle(Color.secondary.opacity(0.20))
                        .accessibilityHidden(true)
                }
                BarMark(x: .value("Period", String(index)),
                        yStart: .value(unit, 0.0),
                        yEnd: .value(unit, Double(bucket.seconds) / (inHours ? 3600 : 60)),
                        width: .ratio(0.68))
                    .cornerRadius(4)
                    .foregroundStyle(index == highlighted ? FocusStyle.metal : FocusStyle.sage)
                    .accessibilityLabel(label(bucket.date, compact: false))
                    .accessibilityValue(durationLabel(bucket.seconds))
                if index == highlighted {
                    RuleMark(x: .value("Period", String(index)))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .foregroundStyle(FocusStyle.supportingText)
                        .accessibilityHidden(true)
                }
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
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let frame = proxy.plotFrame {
                        let plot = geometry[frame]
                        ChartSelectionSurface { x in
                            let point = min(max(x, 0), max(0, plot.width - 0.5))
                            if let category = proxy.value(atX: point, as: String.self),
                               let index = Int(category), buckets.indices.contains(index) {
                                selectedDate = buckets[index].date
                            }
                        }
                        .frame(width: plot.width, height: plot.height)
                        .position(x: plot.midX, y: plot.midY)
                        .accessibilityHidden(true)
                    }
                }
            }
            .frame(height: typeSize.isAccessibilitySize ? 156 : 126)
            .accessibilityLabel("Focused time by \(unitName)")
            .accessibilityChartDescriptor(FocusTimeChartDescriptor(report: report, calendar: calendar))
            .accessibilityIdentifier("insights.timeline")
            let selected = highlighted.map { buckets[$0] }
            if let highlighted, let prior = report.previousWeek, prior.indices.contains(highlighted) {
                Text("Same day last week · " + durationLabel(prior[highlighted]))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                if let selected {
                    let value = label(selected.date, compact: false) + " · " + durationLabel(selected.seconds)
                    Button { selectedDate = nil } label: {
                        HStack(spacing: 4) {
                            Text(value).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "xmark.circle.fill").accessibilityHidden(true)
                        }
                        .font(.footnote).foregroundStyle(FocusStyle.supportingText)
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Clear selected date")
                    .accessibilityValue(value)
                    .accessibilityIdentifier("insights.clearDate")
                } else {
                    if report.previousWeek != nil {
                        Label("Prior week", systemImage: "square.fill")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("\(unit) per \(unitName)").font(.footnote).foregroundStyle(FocusStyle.supportingText)
                    }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                Button {
                    if let selected, selected.sessionCount > 0 { showDates(.bucket(selected.date)) }
                    else { showDates(.allDates) }
                } label: {
                    HStack(spacing: 4) {
                        Text((selected?.sessionCount ?? 0) > 0 ? "View sessions" : "View dates")
                            .font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.forward").font(.caption2).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("insights.dates")
            }
            .buttonStyle(.borderless)
        }
    }

    private var unitName: String {
        switch report.bucketUnit { case .year: return "year"; case .month: return "month"; case .weekOfYear: return "week"; default: return "day" }
    }

    private func label(_ date: Date, compact: Bool) -> String {
        report.dateLabel(date, compact: compact, calendar: calendar)
    }

}

private struct ChartSelectionSurface: UIViewRepresentable {
    let select: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let coordinator = context.coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.pick(_:)))
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.pick(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.select = select
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var select: (CGFloat) -> Void
        init(select: @escaping (CGFloat) -> Void) { self.select = select }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            // Let the surrounding native list own a vertical swipe from the first touch.
            let direction = pan.velocity(in: pan.view)
            return abs(direction.x) > abs(direction.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer is UIPanGestureRecognizer
        }

        @objc func pick(_ recognizer: UIGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed, .ended: select(recognizer.location(in: recognizer.view).x)
            default: break
            }
        }
    }
}

private extension FocusInsights {
    func dateLabel(_ date: Date, compact: Bool = false, calendar: Calendar) -> String {
        var format: Date.FormatStyle
        switch bucketUnit {
        case .year: format = .dateTime.year()
        case .month: format = compact ? .dateTime.month(.abbreviated) : .dateTime.month(.wide).year()
        case .weekOfYear: format = .dateTime.month().day()
        default:
            if compact, buckets.count == 7 { format = .dateTime.weekday(.abbreviated) }
            else { format = compact ? .dateTime.month().day() : .dateTime.weekday(.abbreviated).month().day() }
        }
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        let text = date.formatted(format)
        return !compact && bucketUnit == .weekOfYear ? "Week of \(text)" : text
    }
}

struct FocusTimeChartDescriptor: AXChartDescriptorRepresentable {
    let report: FocusInsights
    let calendar: Calendar

    func makeChartDescriptor() -> AXChartDescriptor {
        let categories = report.buckets.map { fullDate($0.date) }
        let dates = AXCategoricalDataAxisDescriptor(title: "Date", categoryOrder: categories)
        let last = max(1, report.buckets.map(\.seconds).max() ?? 0, report.previousWeek?.max() ?? 0)
        let time = AXNumericDataAxisDescriptor(title: "Focused time", range: 0...Double(last), gridlinePositions: []) {
            Duration.seconds(Int($0.rounded())).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
        }
        let points = zip(categories, report.buckets).map { date, bucket in
            let count = bucket.sessionCount
            let label = count == 1 ? "1 session" : "\(count.formatted()) sessions"
            return AXDataPoint(x: date, y: Double(bucket.seconds), label: label)
        }
        var series = [AXDataSeriesDescriptor(name: "Focused time", isContinuous: false, dataPoints: points)]
        if let prior = report.previousWeek {
            let comparison = zip(categories, prior).map { date, value in
                AXDataPoint(x: date, y: Double(value), label: "Same day last week")
            }
            series.append(AXDataSeriesDescriptor(name: "Previous week", isContinuous: false, dataPoints: comparison))
        }
        let days = report.activeDays == 1 ? "1 active day" : "\(report.activeDays.formatted()) active days"
        let summary = time.valueDescriptionProvider(Double(report.seconds)) + " across " + days + "."
        return AXChartDescriptor(title: "Focused time", summary: summary, xAxis: dates, yAxis: time, series: series)
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let next = makeChartDescriptor()
        descriptor.summary = next.summary
        descriptor.xAxis = next.xAxis
        descriptor.yAxis = next.yAxis
        descriptor.series = next.series
    }

    private func fullDate(_ date: Date) -> String {
        if report.bucketUnit == .year { return InsightPeriod.yearTitle(containing: date, calendar: calendar) }
        var style: Date.FormatStyle = report.bucketUnit == .month
            ? .dateTime.month(.wide).year()
            : .dateTime.weekday(.wide).month(.wide).day().year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        let label = date.formatted(style)
        return report.bucketUnit == .weekOfYear ? "Week of " + label : label
    }
}

private struct InsightDateList: View {
    let report: FocusInsights
    let calendar: Calendar
    let destination: InsightDateDestination
    let openFocus: () -> Void

    var body: some View {
        switch destination {
        case let .bucket(date):
            if let bucket = report.buckets.first(where: { $0.date == date }) { sessions(bucket) }
        case .allDates:
            List(report.buckets.reversed().filter { $0.sessionCount > 0 }) { bucket in
                NavigationLink {
                    sessions(bucket)
                } label: {
                    MetadataRow(value: durationLabel(bucket.seconds)) {
                        Text(report.dateLabel(bucket.date, calendar: calendar))
                    }
                }
                .accessibilityIdentifier("insights.date." + Journal.dayKey(bucket.date, zone: calendar.timeZone))
            }
            .navigationTitle("Focus by date")
        }
    }

    private func sessions(_ bucket: FocusInsights.Bucket) -> some View {
        InsightSessionList(title: report.dateLabel(bucket.date, calendar: calendar),
                           entries: report.sessions(in: bucket, calendar: calendar), openFocus: openFocus)
    }
}

private struct InsightTaskPace: View {
    let pace: TaskPace
    let openFocus: () -> Void

    var body: some View {
        List {
            Section {
                Text("Tasks used a median of \(Text(pace.medianRatio.formatted(.percent)).bold()) of their planned time.")
                    .fixedSize(horizontal: false, vertical: true)
                LabeledContent("Under by more than 10%", value: pace.underTarget.formatted())
                LabeledContent("Within 10% of target", value: pace.nearTarget.formatted())
                LabeledContent("Over by more than 10%", value: pace.overTarget.formatted())
            } footer: {
                Text("Based on \(pace.samples.count.formatted()) finished tasks scheduled in this period. Each has at least five minutes of linked focus. Earlier sessions on the same task count.")
            }
            if !pace.subjects.isEmpty {
                Section {
                    DisclosureGroup("By subject") {
                        ForEach(pace.subjects) { subject in
                            NavigationLink {
                                List {
                                    Section("\(subject.samples.count.formatted()) finished tasks") {
                                        ForEach(subject.samples) { sample in taskLink(sample) }
                                    }
                                }
                                .navigationTitle(subject.name)
                            } label: {
                                MetadataRow(value: subject.medianRatio.formatted(.percent)) { Text(subject.name) }
                            }
                            .accessibilityIdentifier("insights.pace.subject.\(subject.id)")
                        }
                    }
                }
            }
            Section("Finished tasks") {
                ForEach(pace.samples) { sample in taskLink(sample) }
            }
        }
        .navigationTitle("Task pace")
    }

    private func taskLink(_ sample: TaskPace.Sample) -> some View {
        NavigationLink {
            InsightSessionList(title: sample.task.title, entries: sample.group.entries, openFocus: openFocus)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(sample.task.title).font(.headline)
                if let context = sample.group.taskContext { TaskContextLabel(context: context) }
                Text("\(durationLabel(sample.group.seconds)) focused · \(durationLabel(sample.task.minutes * 60)) target")
                    .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
            }
        }
        .accessibilityIdentifier("insights.pace.\(sample.id)")
    }
}

private struct InsightGroups: View {
    let report: FocusInsights
    let openFocus: () -> Void
    let period: String
    @State private var bySubject: Bool

    init(report: FocusInsights, period: String, openFocus: @escaping () -> Void, bySubject: Bool = false) {
        self.report = report
        self.period = period
        self.openFocus = openFocus
        _bySubject = State(initialValue: bySubject)
    }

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
                    Text("Choose a subject when adding a task. Its saved focus time will appear here."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(bySubject ? report.subjects : report.tasks) { group in
                        groupLink(group)
                    }
                } header: {
                    if bySubject {
                        Text("\(period) · \(durationLabel(report.seconds))")
                    }
                }
            }
        }
        .navigationTitle(bySubject ? "Time by subject" : "Tasks and subjects")
    }

    private func groupLink(_ group: FocusInsights.Group) -> some View {
        NavigationLink {
            InsightSessionList(title: group.name, entries: group.entries, openFocus: openFocus)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                MetadataRow(value: durationLabel(group.seconds)) {
                    Text(group.name).fontWeight(.medium)
                }
                if let context = group.taskContext { TaskContextLabel(context: context) }
                if bySubject {
                    let share = Double(group.seconds) / Double(max(1, report.seconds))
                    let count = group.entries.count
                    Text("\(count == 1 ? "1 session" : "\(count) sessions") · \(share.formatted(.percent.precision(.fractionLength(0)))) of focus time")
                        .font(.footnote).foregroundStyle(FocusStyle.supportingText)
                }
                ProgressView(value: Double(group.seconds), total: Double(report.seconds))
                    .tint(bySubject && group.id != "none" ? FocusStyle.sage : FocusStyle.slate)
                    .accessibilityHidden(true)
            }.padding(.vertical, 3)
        }
        .accessibilityIdentifier("insights.group.\(group.id)")
    }
}

private struct TaskContextLabel: View {
    let context: FocusInsights.Group.TaskContext

    var body: some View {
        Group {
            switch context {
            case let .subject(subject): Text(subject)
            case let .lastSession(date): Text("Last session \(date.formatted(date: .abbreviated, time: .shortened))")
            }
        }
        .font(.footnote)
        .foregroundStyle(FocusStyle.supportingText)
    }
}

private struct InsightSessionList: View {
    let title: String
    let entries: [FocusEntry]
    let openFocus: () -> Void

    var body: some View {
        List(entries) { entry in
            SessionHistoryLink(entry: entry, openFocus: openFocus)
        }
        .navigationTitle(title)
    }
}

struct SessionHistoryLink: View {
    let entry: FocusEntry
    var creditedSeconds: Int?
    var showDesktopDetails = false
    var showsNote = false
    let openFocus: () -> Void

    var body: some View {
        NavigationLink {
            SessionNoteDestination(entryID: entry.id, openFocus: openFocus)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                if showsNote, let note = entry.note {
                    Text(note).font(.body).lineLimit(3)
                } else {
                    Text(entry.title).font(.headline)
                }
                Text("\(entry.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(durationLabel(entry.seconds))")
                    .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                if let creditedSeconds, creditedSeconds < entry.seconds {
                    Text(entry.verifiedRuns == nil ? "About \(durationLabel(creditedSeconds)) in this hour" : "\(durationLabel(creditedSeconds)) in this hour")
                        .font(.footnote).foregroundStyle(FocusStyle.supportingText)
                }
                if showDesktopDetails {
                    let mood = entry.moodRating.map { "Mood \($0)/10" }
                    let interruptions = entry.desktopContext?.interruptions.map { $0 == 1 ? "1 interruption" : "\($0.formatted()) interruptions" }
                    let pauses = entry.resumedPauses.map { $0 == 1 ? "1 pause" : "\($0.formatted()) pauses" }
                    Text([mood, interruptions, pauses].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(FocusStyle.supportingText)
                }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("insights.session.\(entry.id)")
    }
}

private struct InsightPatterns: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let report: FocusInsights
    let calendar: Calendar
    let openFocus: () -> Void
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
                if ranked.isEmpty { Text("No focus time").foregroundStyle(FocusStyle.supportingText) }
                ForEach(ranked, id: \.self) { index in
                    if byHour {
                        NavigationLink {
                            List(report.contributions(duringHour: index, weekday: selectedWeekday)) { credit in
                                SessionHistoryLink(entry: credit.entry, creditedSeconds: credit.seconds, openFocus: openFocus)
                            }
                            .navigationTitle(selectedWeekday.map { calendar.weekdaySymbols[$0] + ", " + label(index) } ?? label(index))
                        } label: {
                            LabeledContent(label(index), value: durationLabel(values[index]))
                        }
                        .accessibilityIdentifier("insights.hour.\(index)")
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
                    if let day = report.bestWeekday {
                        LabeledContent("Best day by average", value: calendar.weekdaySymbols[day])
                    }
                } header: { Text("Typical focus day") } footer: {
                    Text("Start and finish are the median of your active days in this period.")
                }
            }
            if let desktop = report.desktopPatterns {
                Section {
                    NavigationLink {
                        DesktopSessionPatterns(patterns: desktop, openFocus: openFocus)
                    } label: {
                        InsightActionLabel(desktop.title, symbol: "desktopcomputer")
                    }
                    .accessibilityIdentifier("insights.desktop")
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

private extension FocusInsights.DesktopPatterns {
    var title: LocalizedStringKey {
        if meanMood == nil { return "Interruptions" }
        return interruptionsPerHour == nil ? "Recorded mood" : "Mood and interruptions"
    }
}

private struct DesktopSessionPatterns: View {
    let patterns: FocusInsights.DesktopPatterns
    let openFocus: () -> Void

    var body: some View {
        List {
            if let mood = patterns.meanMood {
                Section {
                    LabeledContent("Average mood", value: "\(mood.formatted(.number.precision(.fractionLength(0...1)))) of 10")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("insights.desktop.mood")
                } footer: {
                    Text("Based on \(patterns.ratedSessions) mood ratings you saved on desktop.")
                }
            }
            if let rate = patterns.interruptionsPerHour {
                Section {
                    let value = rate > 0 && rate < 0.05 ? "Under 0.1" : rate.formatted(.number.precision(.fractionLength(0...1)))
                    LabeledContent("Interruptions per focus hour", value: value)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("insights.desktop.interruptions")
                } footer: {
                    Text("Uses \(patterns.countedSessions) desktop sessions of at least five minutes with a recorded count.")
                }
            }
            Section("Recorded sessions") {
                ForEach(patterns.entries) { entry in
                    SessionHistoryLink(entry: entry, showDesktopDetails: true, openFocus: openFocus)
                }
            }
        }
        .navigationTitle(patterns.title)
    }
}
