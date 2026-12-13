import Charts
import SwiftUI

private enum SubjectPalette: String, CaseIterable {
    case alpenglow = "Alpenglow"
    case moorland = "Moorland"
    case sierra = "Sierra"
    case glacier = "Glacier"

    var colors: [Color] {
        let pigments: [(Int, Int)]
        switch self {
        case .alpenglow: pigments = [(0x323558, 0x60669B), (0x767EB1, 0x9AA6D8), (0xE99B72, 0xF0AB83),
                                     (0x824460, 0xB97F9F), (0x457F8A, 0x67AFB9), (0xB19A60, 0xCCB87C)]
        case .moorland: pigments = [(0x45452A, 0x838459), (0x966246, 0xB67854), (0xD39E45, 0xE7B45D),
                                    (0x566B69, 0x809D9B), (0x793D28, 0xBD6347), (0xA0A06A, 0xC1BF8A)]
        case .sierra: pigments = [(0x21483D, 0x427969), (0xA95029, 0xCE7950), (0x749EAD, 0x8AB6C6),
                                  (0x967930, 0xD5AD5B), (0x453B36, 0x9C8C82), (0x62834A, 0x96B87C)]
        case .glacier: pigments = [(0x403641, 0x77627A), (0xA67D38, 0xC09752), (0x99B9C8, 0xAFCDDA),
                                   (0x525E7C, 0x788AB8), (0xA6593D, 0xC17861), (0x898279, 0xC5BBB0)]
        }
        return pigments.map { FocusStyle.adaptive(light: $0.0, dark: $0.1) }
    }
}

struct SubjectChartView: View {
    let report: FocusInsights
    let history: [FocusEntry]
    let period: InsightPeriod
    let calendar: Calendar
    let openFocus: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("insights.subjectPalette") private var palette = SubjectPalette.alpenglow
    @State private var choosingPalette = false
    @State private var timeline: SubjectTimeline?
    @State private var weeksBack = 0
    @State private var selected: Int?
    @State private var subject: String?
    @State private var ranks: [String: Int] = [:]

    var body: some View {
        if let timeline {
            let colors = palette.colors
            Section {
                summary(timeline, colors: colors)
                    .buttonStyle(.borderless)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 14, trailing: 16))
            }
            if timeline.groups.isEmpty {
                Text("No sessions this week").foregroundStyle(FocusStyle.supportingText)
            } else {
                Section {
                    ForEach(timeline.groups) { group in
                        row(group, timeline: timeline, colors: colors)
                    }
                } footer: {
                    Text("Tap a subject to isolate it. Tap the time to view sessions.")
                }
            }
        } else {
            ProgressView("Loading subjects").task(id: weeksBack) {
                let current = report, entries = history, back = weeksBack, local = calendar
                let work = Task.detached(priority: .userInitiated) {
                    SubjectTimeline.page(current: current, history: entries, weeksBack: back, calendar: local)
                }
                let page = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled else { return }
                // Keep a subject's color stable as its rank changes between weeks.
                for group in page.groups where group.id != "none" && ranks[group.id] == nil {
                    ranks[group.id] = ranks.count
                }
                timeline = page
            }
        }
    }

    private func color(_ id: String, in colors: [Color]) -> Color {
        guard let rank = ranks[id] else { return Color(uiColor: .systemGray) }
        return colors[rank % colors.count]
    }

    private func page(_ offset: Int) {
        selected = nil
        subject = nil
        weeksBack += offset
        timeline = nil
    }

    private func periodLabel(_ data: SubjectTimeline) -> String {
        if let selected, data.columns.indices.contains(selected) {
            return data.report.dateLabel(data.columns[selected].date, calendar: calendar)
        }
        let formatter = DateIntervalFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateTemplate = "MMMdyyyy"
        return formatter.string(from: data.report.firstDay, to: data.report.lastDay)
    }

    private func summary(_ data: SubjectTimeline, colors: [Color]) -> some View {
        let total = data.value(subject: subject, column: selected)
        let name = data.groups.first { $0.id == subject }?.name ?? "All subjects"
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return VStack(alignment: .leading, spacing: 4) {
            layout {
                Text(periodLabel(data)).font(.subheadline.weight(.medium))
                    .foregroundStyle(FocusStyle.supportingText)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if selected != nil {
                    Button("Clear") { selected = nil }
                        .frame(minHeight: 44)
                        .accessibilityLabel("Clear selected date")
                        .accessibilityIdentifier("subjects.clear")
                } else if period == .week {
                    HStack(spacing: 0) {
                        weekButton(older: true).disabled(!data.canGoBack)
                        weekButton(older: false).disabled(weeksBack == 0)
                    }
                }
            }
            .frame(minHeight: 44)
            layout {
                Text(durationLabel(total.seconds))
                    .font(.title.weight(.semibold)).monospacedDigit()
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.65)
                    .accessibilityIdentifier("subjects.total")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                paletteButton(colors)
            }
            Text("\(name) · \(total.sessions == 1 ? "1 session" : "\(total.sessions) sessions")")
                .font(.footnote).foregroundStyle(FocusStyle.supportingText)
                .accessibilityIdentifier("subjects.caption")
            if choosingPalette {
                paletteChoices.padding(.top, 6)
            }
            chart(data, colors: colors).padding(.top, 12)
        }
    }

    private func weekButton(older: Bool) -> some View {
        Button { page(older ? 1 : -1) } label: {
            Image(systemName: older ? "chevron.backward" : "chevron.forward")
                .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(older ? "Previous week" : "Next week")
        .accessibilityIdentifier(older ? "subjects.previous" : "subjects.next")
    }

    private func swatches(_ colors: [Color]) -> some View {
        HStack(spacing: -4) {
            ForEach(0..<3, id: \.self) { index in
                Circle().fill(colors[index]).frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 1))
            }
        }.accessibilityHidden(true)
    }

    private func paletteButton(_ colors: [Color]) -> some View {
        Button { choosingPalette.toggle() } label: {
            HStack(spacing: 5) {
                swatches(colors)
                Text(palette.rawValue)
                Image(systemName: choosingPalette ? "chevron.up" : "chevron.down").imageScale(.small)
            }
            .font(.footnote.weight(.medium))
            .fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Chart colors")
        .accessibilityValue(palette.rawValue)
        .accessibilityHint(choosingPalette ? "Hide palettes" : "Choose a palette")
        .accessibilityIdentifier("subjects.palette")
    }

    private var paletteChoices: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 138), spacing: 8)], spacing: 6) {
            ForEach(SubjectPalette.allCases, id: \.self) { option in
                Button {
                    palette = option
                    choosingPalette = false
                } label: {
                    HStack(spacing: 6) {
                        swatches(option.colors)
                        Text(option.rawValue).font(.subheadline)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(.primary.opacity(option == palette ? 0.1 : 0.035),
                                in: RoundedRectangle(cornerRadius: 10))
                }
                .accessibilityLabel(option.rawValue)
                .accessibilityAddTraits(option == palette ? .isSelected : [])
                .accessibilityIdentifier("subjects.palette." + option.rawValue)
            }
        }
    }

    // Draw each column once. Paired stops share one boundary, even if the
    // split lands between pixels. Only the outside top corners are rounded.
    private func bands(_ column: SubjectTimeline.Column, colors: [Color]) -> LinearGradient {
        var stops = [Gradient.Stop]()
        if let subject {
            let fill = color(subject, in: colors)
            stops = [.init(color: fill, location: 0), .init(color: fill, location: 1)]
        } else {
            let total = CGFloat(max(1, column.total.seconds))
            for segment in column.segments {
                let fill = color(segment.id, in: colors)
                stops.append(.init(color: fill, location: CGFloat(segment.start) / total))
                stops.append(.init(color: fill, location: CGFloat(segment.start + segment.total.seconds) / total))
            }
        }
        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }

    private func spokenBreakdown(_ column: SubjectTimeline.Column) -> String {
        column.segments.filter { subject == nil || subject == $0.id }
            .map { "\($0.name), \(durationLabel($0.total.seconds))" }
            .joined(separator: ". ")
    }

    private func chart(_ data: SubjectTimeline, colors: [Color]) -> some View {
        let columns = data.columns
        let maximum = columns.map { $0.value(for: subject).seconds }.max() ?? 0
        let divisor = maximum >= 7200 ? 3600.0 : (maximum >= 60 ? 60.0 : 1.0)
        let suffix = divisor == 3600 ? "h" : (divisor == 60 ? "m" : "s")
        let last = max(0, columns.count - 1)
        let ticks = columns.count <= 7 && !typeSize.isAccessibilitySize
            ? Array(columns.indices) : Array(Set([0, last / 2, last])).sorted()
        let radius: CGFloat = columns.count <= 7 ? 5 : 1.5
        return Chart(columns) { column in
            let seconds = column.value(for: subject).seconds
            if seconds > 0 {
                BarMark(x: .value("Date", String(column.id)),
                        y: .value("Focus time", Double(seconds) / divisor), width: .ratio(0.66))
                    .foregroundStyle(bands(column, colors: colors))
                    .alignsMarkStylesWithPlotArea(false)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius))
                    .opacity(selected == nil || selected == column.id ? 1 : 0.3)
                    .accessibilityLabel(data.report.dateLabel(column.date, calendar: calendar))
                    .accessibilityValue(spokenBreakdown(column))
            }
            if selected == column.id {
                RuleMark(x: .value("Date", String(column.id)))
                    .foregroundStyle(Color.secondary.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: columns.map { String($0.id) })
        .chartYScale(domain: 0.0...max(1.0, ceil(Double(maximum) / divisor)))
        .chartXAxis {
            AxisMarks(values: ticks.map { String($0) }) { tick in
                if let raw = tick.as(String.self), let index = Int(raw), columns.indices.contains(index) {
                    AxisValueLabel(centered: true) {
                        Text(data.report.dateLabel(columns[index].date, compact: true, calendar: calendar))
                            .font(.caption).foregroundStyle(FocusStyle.supportingText)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { tick in
                AxisGridLine()
                if let value = tick.as(Double.self) {
                    AxisValueLabel {
                        Text(value == 0 ? "0" : value.formatted() + suffix)
                            .font(.caption).foregroundStyle(FocusStyle.supportingText)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    let bounds = geometry[frame]
                    ChartSelectionSurface { x in
                        let point = min(max(0, x), max(0, bounds.width - 0.5))
                        if let raw = proxy.value(atX: point, as: String.self),
                           let index = Int(raw), columns.indices.contains(index) {
                            selected = index
                        }
                    }
                    .frame(width: bounds.width, height: bounds.height)
                    .position(x: bounds.midX, y: bounds.midY)
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 174)
        .accessibilityLabel("Focus time by subject")
        .accessibilityIdentifier("subjects.chart")
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: subject)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: palette)
    }

    private func row(_ group: FocusInsights.Group, timeline: SubjectTimeline, colors: [Color]) -> some View {
        let active = subject == group.id
        let duration = timeline.value(subject: group.id, column: selected)
        let overall = timeline.value(subject: nil, column: selected)
        let share = Double(duration.seconds) / Double(max(1, overall.seconds))
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            Button {
                subject = active ? nil : group.id
            } label: {
                HStack(spacing: 10) {
                    Circle().fill(color(group.id, in: colors))
                        .frame(width: 12, height: 12)
                        .overlay {
                            if active { Circle().stroke(.primary, lineWidth: 1.5).padding(-3) }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name).font(.body.weight(active ? .semibold : .regular))
                        Text("\(duration.sessions == 1 ? "1 session" : "\(duration.sessions) sessions") · \(share.formatted(.percent.precision(.fractionLength(0))))")
                            .font(.footnote).foregroundStyle(FocusStyle.supportingText)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(group.name)
            .accessibilityValue(durationLabel(duration.seconds))
            .accessibilityHint(active ? "Show all subjects" : "Show only this subject in the chart")
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier("subjects.filter.\(group.id)")
            NavigationLink {
                InsightSessionList(title: group.name,
                                   entries: timeline.sessions(in: group, column: selected, calendar: calendar),
                                   openFocus: openFocus)
            } label: {
                Text(durationLabel(duration.seconds))
                    .font(.subheadline)
                    .foregroundStyle(FocusStyle.supportingText)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .disabled(duration.sessions == 0)
            .accessibilityLabel("\(group.name) sessions, \(durationLabel(duration.seconds))")
            .accessibilityIdentifier("insights.group.\(group.id)")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}
