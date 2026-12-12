import Charts
import SwiftUI

struct MoodPicker: View {
    @Binding var rating: Int?
    var original: Int? = nil

    var body: some View {
        Picker("Mood", selection: $rating) {
            Text(original.map { "Desktop · \($0)/10" } ?? "Unrated").tag(nil as Int?)
            ForEach(1...10, id: \.self) { value in
                Text("\(value)/10").tag(Optional(value))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("session.mood")
    }
}

private func decimal(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
}

private func rateText(_ rate: Double) -> String {
    if rate == 0 { return "0" }
    return rate < 0.05 ? "Under 0.1" : decimal(rate)
}

private extension DayPart {
    var title: String {
        switch self {
        case .morning: return "Mornings"
        case .afternoon: return "Afternoons"
        case .evening: return "Evenings"
        case .night: return "Nights"
        }
    }
}

private extension LengthBand {
    var title: String {
        switch self {
        case .short: return "Under 30 min"
        case .halfHour: return "30–44 min"
        case .threeQuarters: return "45–59 min"
        case .hour: return "60–89 min"
        case .long: return "90 min or longer"
        }
    }
}

struct FocusQualityView: View {
    let report: FocusInsights
    let comparisonPeriod: String
    let openFocus: () -> Void

    var body: some View {
        List {
            if let phone = report.phoneQuality {
                QualitySection(quality: phone, comparisonPeriod: comparisonPeriod, openFocus: openFocus)
            }
            if let desktop = report.desktopPatterns?.quality {
                QualitySection(quality: desktop, comparisonPeriod: comparisonPeriod, openFocus: openFocus)
            }
            if report.phoneQuality == nil && report.desktopPatterns?.quality == nil {
                Section {
                    ProgressView(value: Double(report.timerSessionCount), total: 5)
                        .tint(FocusStyle.metal)
                    Text("\(report.timerSessionCount) of 5 iPhone sessions")
                        .font(.headline)
                    Text("Save five sessions of at least five minutes with the timer, or select a longer period. Desktop sessions with recorded interruptions are measured separately.")
                        .foregroundStyle(FocusStyle.supportingText)
                } header: { Text("Building your baseline") }
            }
            if let trend = report.moodTrend, trend.highest != nil {
                Section {
                    MoodFinding(trend: trend, openFocus: openFocus)
                } header: { Text("Mood by time of day") } footer: {
                    Text("Compares ratings from sessions lasting at least five minutes.")
                }
            }
        }
        .navigationTitle("Focus quality")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct QualitySection: View {
    let quality: FocusQuality
    let comparisonPeriod: String
    let openFocus: () -> Void

    private var phone: Bool { quality.source == .phone }
    private var event: String { phone ? "pauses" : "interruptions" }
    private var title: String { phone ? "iPhone timer" : "Desktop" }

    var body: some View {
        let summary = quality.current
        let clean = quality.uninterrupted.count
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(clean) of \(summary.samples.count) without \(event)")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                ProgressView(value: Double(clean), total: Double(summary.samples.count))
                    .tint(FocusStyle.metal).accessibilityHidden(true)
                HStack {
                    Text("\(durationLabel(summary.seconds)) focused")
                    Spacer()
                    Text((Double(clean) / Double(summary.samples.count)).formatted(.percent.precision(.fractionLength(0))))
                }.font(.subheadline).foregroundStyle(FocusStyle.supportingText)
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("quality.\(phone ? "phone" : "desktop").clean")
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(phone ? "Pauses per focus hour" : "Interruptions per focus hour",
                               value: rateText(summary.rate))
                if let previous = quality.previousRate {
                    Text("\(summary.rate < previous ? "Down" : "Up") from \(rateText(previous)) in \(comparisonPeriod)")
                        .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                }
            }
            if let entry = quality.longest {
                NavigationLink {
                    SessionNoteDestination(entryID: entry.id, openFocus: openFocus)
                } label: {
                    MetadataRow(value: durationLabel(entry.seconds)) { Text("Longest without \(event)") }
                }
            }
            sampleLink(title: "All measured sessions", summary: summary)
        } header: { Text(title) } footer: {
            Text(phone
                 ? "Counts gaps between recorded timer runs in sessions of at least five minutes."
                 : "Uses desktop counts from sessions of at least five minutes. These can include pauses, time away and temporary unblocks.")
        }

        Section {
            if let (part, group) = quality.bestPart {
                sampleLink(title: part.title, summary: group, finding: true)
            }
            if let (length, group) = quality.bestLength {
                sampleLink(title: length.title, summary: group, finding: true)
            }
            if quality.bestPart == nil && quality.bestLength == nil {
                Text("No clear difference by start time or session length yet.")
                    .foregroundStyle(FocusStyle.supportingText)
            }
        } header: { Text("What works · \(title)") } footer: {
            Text("Each group needs five sessions and two hours of focus. A pattern appears when the rate is at least 25% below average across two or more eligible groups.")
        }
    }

    private func sampleLink(title: String, summary: FocusQuality.Summary, finding: Bool = false) -> some View {
        NavigationLink {
            List(summary.samples, id: \.entry.id) { sample in
                SessionHistoryLink(entry: sample.entry, showDesktopDetails: true, openFocus: openFocus)
            }.navigationTitle(title)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                MetadataRow(value: summary.samples.count.formatted()) { Text(title) }
                if finding {
                    Text("\(rateText(summary.rate)) \(event) per hour · \(rateText(quality.current.rate)) overall")
                        .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                }
            }.padding(.vertical, 3)
        }
    }
}

private struct MoodFinding: View {
    let trend: MoodTrend
    let openFocus: () -> Void

    var body: some View {
        if let group = trend.highest {
            NavigationLink {
                List(group.entries) { entry in
                    SessionHistoryLink(entry: entry, showDesktopDetails: true, openFocus: openFocus)
                }.navigationTitle(group.part.title)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Highest mood · \(group.part.title)").font(.headline)
                    Text("\(decimal(group.average))/10 across \(group.entries.count) sessions · \(decimal(group.overall)) overall")
                        .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                }
            }
        }
    }
}

struct MoodTrendView: View {
    let trend: MoodTrend?
    let calendar: Calendar
    let openFocus: () -> Void
    @State private var selection: Date?

    var body: some View {
        List {
            if let trend {
                let day = selectedDay(in: trend)
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Average mood · \(trend.entries.count) ratings")
                            .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                        Text("\(decimal(trend.average)) / 10")
                            .font(.system(.largeTitle, design: .serif, weight: .medium))
                        graph(trend, day: day)
                        if let day {
                            LabeledContent(day.id.formatted(date: .abbreviated, time: .omitted),
                                           value: "\(decimal(day.average)) / 10")
                                .font(.headline)
                            Text("7-day average · \(day.count) ratings")
                                .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                        }
                    }.padding(.vertical, 6)
                } footer: {
                    Text("Each dot is a rating. The line averages ratings from that day and the six days before it within this period. Touch the chart to inspect a day.")
                }
                if trend.highest != nil {
                    Section {
                        MoodFinding(trend: trend, openFocus: openFocus)
                    } footer: {
                        Text("Compares times of day with five or more rated sessions lasting at least five minutes each.")
                    }
                }
                if let day {
                    Section("Ratings on \(day.id.formatted(date: .abbreviated, time: .omitted))") {
                        ForEach(day.entries) { entry in
                            SessionHistoryLink(entry: entry, showDesktopDetails: true, openFocus: openFocus)
                        }
                    }
                }
                NavigationLink("All rated sessions") {
                    List(trend.entries) { entry in
                        SessionHistoryLink(entry: entry, showDesktopDetails: true, openFocus: openFocus)
                    }.navigationTitle("All ratings")
                }
            } else {
                ContentUnavailableView("No ratings in this period", systemImage: "face.smiling",
                    description: Text("Choose a mood from 1 to 10 when reviewing a session or editing it in History. Imported desktop ratings also appear here."))
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Mood trend")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func selectedDay(in trend: MoodTrend) -> MoodTrend.Day? {
        guard let selection else { return trend.days.last }
        let date = calendar.startOfDay(for: selection)
        return trend.days.min { abs($0.id.timeIntervalSince(date)) < abs($1.id.timeIntervalSince(date)) }
    }

    private func graph(_ trend: MoodTrend, day: MoodTrend.Day?) -> some View {
        Chart {
            ForEach(trend.entries) { entry in
                if let value = entry.moodRating {
                    PointMark(x: .value("Day", entry.startedAt, unit: .day, calendar: calendar),
                              y: .value("Rating", Double(value)))
                        .symbolSize(34).foregroundStyle(FocusStyle.slate.opacity(0.55))
                }
            }
            ForEach(trend.days) { item in
                LineMark(x: .value("Day", item.id, unit: .day, calendar: calendar),
                         y: .value("7-day average", item.average))
                    .foregroundStyle(FocusStyle.metal)
            }
            if let day {
                RuleMark(x: .value("Day", day.id, unit: .day, calendar: calendar))
                    .foregroundStyle(FocusStyle.supportingText.opacity(0.45))
                PointMark(x: .value("Day", day.id, unit: .day, calendar: calendar),
                          y: .value("7-day average", day.average))
                    .symbolSize(62).foregroundStyle(FocusStyle.metal)
            }
        }
        .chartYScale(domain: 1.0...10.0)
        .chartYAxis { AxisMarks(values: [1, 4, 7, 10]) }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .chartXSelection(value: $selection)
        .frame(height: 185).padding(.vertical, 8)
        .accessibilityLabel("Mood ratings and seven-day average")
        .accessibilityIdentifier("insights.moodChart")
    }
}

struct FocusHeatmap: View {
    let report: FocusInsights
    let calendar: Calendar
    let openFocus: () -> Void
    @State private var weekday: Int
    @State private var hour: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    init(report: FocusInsights, calendar: Calendar, openFocus: @escaping () -> Void) {
        self.report = report
        self.calendar = calendar
        self.openFocus = openFocus
        let peak = report.peakCell(firstWeekday: calendar.firstWeekday)
        _weekday = State(initialValue: peak.weekday)
        _hour = State(initialValue: peak.hour)
    }

    private var days: [Int] { (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 } }

    var body: some View {
        let maximum = report.hoursByWeekday.compactMap { $0.max() }.max() ?? 0
        let total = report.hoursByWeekday[weekday][hour]
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Focus in this hour").font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                    Text(durationLabel(total)).font(.system(.largeTitle, design: .serif, weight: .medium))
                        .accessibilityIdentifier("heatmap.total")
                    grid(maximum: maximum)
                    HStack(spacing: 5) {
                        Text("Less")
                        ForEach(0...4, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 3).fill(color(level)).frame(width: 16, height: 12)
                        }
                        Text("More")
                    }.font(.caption).foregroundStyle(FocusStyle.supportingText)
                        .frame(maxWidth: .infinity, alignment: .trailing).accessibilityHidden(true)
                }.padding(.vertical, 6)
                Picker("Day", selection: $weekday) {
                    ForEach(days, id: \.self) { day in Text(calendar.weekdaySymbols[day]).tag(day) }
                }.pickerStyle(.menu)
                Picker("Hour", selection: $hour) {
                    ForEach(0..<24, id: \.self) { index in Text(hourLabel(index)).tag(index) }
                }.pickerStyle(.menu)
            } footer: {
                Text("Tap a cell or choose a weekday and hour. Time is split across the hours it covered. Recorded pauses are excluded.")
                if report.estimatedSessions > 0 {
                    Text("Hourly time is estimated for \(report.estimatedSessions) sessions without recorded intervals.")
                }
            }
            Section("\(calendar.weekdaySymbols[weekday]) · \(hourLabel(hour))") {
                if total == 0 {
                    Text("No focus time in this hour").foregroundStyle(FocusStyle.supportingText)
                } else {
                    ForEach(report.contributions(duringHour: hour, weekday: weekday)) { credit in
                        SessionHistoryLink(entry: credit.entry, creditedSeconds: credit.seconds, openFocus: openFocus)
                    }
                }
            }
        }
        .navigationTitle("Focus heatmap")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func hourLabel(_ hour: Int) -> String {
        var format = Date.FormatStyle.dateTime.hour().minute()
        // A fixed clock in UTC avoids missing hours on local DST transition dates.
        format.timeZone = TimeZone(secondsFromGMT: 0)!
        return Date(timeIntervalSince1970: Double(hour * 3600)).formatted(format)
    }

    private func color(_ level: Int) -> Color {
        level == 0 ? Color.secondary.opacity(0.12) : FocusStyle.metal.opacity(Double(level) * 0.24)
    }

    private func grid(maximum: Int) -> some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 3) {
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                HStack(spacing: 0) {
                    ForEach([0, 6, 12, 18], id: \.self) { tick in
                        Text(String(format: "%02d", tick)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.environment(\.layoutDirection, .leftToRight)
            }
            ForEach(days, id: \.self) { day in
                GridRow {
                    Text(typeSize.isAccessibilitySize ? calendar.veryShortWeekdaySymbols[day] : calendar.shortWeekdaySymbols[day])
                        .foregroundStyle(weekday == day ? FocusStyle.metal : FocusStyle.supportingText)
                        .gridColumnAlignment(.leading)
                    GeometryReader { geometry in
                        let width = geometry.size.width / 24
                        HStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { index in
                                let value = report.hoursByWeekday[day][index]
                                let level = maximum > 0 ? Int(ceil(Double(value) * 4 / Double(maximum))) : 0
                                RoundedRectangle(cornerRadius: 2).fill(color(level))
                                    .overlay {
                                        if day == weekday && index == hour {
                                            RoundedRectangle(cornerRadius: 2).strokeBorder(Color.primary, lineWidth: 2)
                                        }
                                    }
                                    .padding(.horizontal, 0.7).frame(width: width)
                            }
                        }.environment(\.layoutDirection, .leftToRight)
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            guard width > 0 else { return }
                            weekday = day
                            hour = max(0, min(23, Int(point.x / width)))
                        }
                    }.frame(height: 26)
                }
            }
        }
        .font(.caption.weight(.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus by weekday and hour")
        .accessibilityValue("\(calendar.weekdaySymbols[weekday]), \(hourLabel(hour)), \(durationLabel(report.hoursByWeekday[weekday][hour]))")
        .accessibilityHint("Use the day and hour menus below to explore.")
        .accessibilityIdentifier("insights.heatmap.grid")
    }
}
