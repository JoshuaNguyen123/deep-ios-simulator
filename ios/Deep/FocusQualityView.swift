import Charts
import SwiftUI

struct MoodPicker: View {
    @Binding var rating: Int?
    var original: Int? = nil
    @AppStorage("deep.moodWords") private var useWords = false
    private let words = ["Very low", "Low", "Difficult", "Uneasy", "Okay",
                         "Steady", "Good", "Very good", "Great", "Excellent"]

    var body: some View {
        Picker("Mood", selection: $rating) {
            Text(original.map { "Desktop · \($0)/10" } ?? "Unrated").tag(nil as Int?)
            ForEach(1...10, id: \.self) { value in
                Text(useWords ? words[value - 1] : "\(value)/10").tag(Optional(value))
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

extension DayPart {
    var title: String {
        switch self {
        case .morning: return "Mornings"
        case .afternoon: return "Afternoons"
        case .evening: return "Evenings"
        case .night: return "Nights"
        }
    }
}

extension LengthBand {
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

func offTaskLabel(_ minutes: Int) -> String {
    minutes > 0 ? "At least " + durationLabel(minutes * 60) : "No full minute reported"
}

#if !DEEP_NO_SCREEN_TIME
private struct OffTaskSection: View {
    let report: FocusInsights
    let openFocus: () -> Void
    @State private var settings = false

    var body: some View {
        let entries = report.trackedEntries
        Section {
            if !entries.isEmpty {
                NavigationLink {
                    List(entries) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            SessionHistoryLink(entry: entry, openFocus: openFocus)
                            Text(offTaskLabel(entry.offTaskMinutes ?? 0))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.navigationTitle("Off-task time")
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(offTaskLabel(report.offTaskMinutes)).font(.title2.bold()).monospacedDigit()
                        Text(entries.count == 1 ? "1 tracked session" : "\(entries.count) tracked sessions")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }
                .accessibilityIdentifier("insights.offTask")
            }
            Button { settings = true } label: {
                Label("Screen Time settings", systemImage: "hourglass")
            }.accessibilityIdentifier("quality.screenTime")
        } header: { Text("Off-task time") } footer: {
            if entries.isEmpty {
                Text("Choose Track time to measure use of selected apps during focus.")
            } else {
                Text("Screen Time reports usage in steps. Short visits may be missed. Timer totals stay unchanged.")
            }
        }
        .sheet(isPresented: $settings) { BlockingSettings() }
    }
}
#endif

struct FocusQualityView: View {
    let report: FocusInsights
    let comparisonPeriod: String
    let openFocus: () -> Void

    var body: some View {
        List {
            #if !DEEP_NO_SCREEN_TIME
            if !report.trackedEntries.isEmpty {
                OffTaskSection(report: report, openFocus: openFocus)
            }
            #endif
            if let phone = report.phoneQuality {
                QualitySection(quality: phone, comparisonPeriod: comparisonPeriod, openFocus: openFocus)
            }
            if let desktop = report.desktopPatterns?.quality {
                QualitySection(quality: desktop, comparisonPeriod: comparisonPeriod, openFocus: openFocus)
            }
            if report.phoneQuality == nil && report.desktopPatterns?.quality == nil {
                Section {
                    LabeledContent("iPhone sessions", value: "\(report.timerSessionCount) of 5")
                    ProgressView(value: Double(report.timerSessionCount), total: 5).accessibilityHidden(true)
                } footer: {
                    Text("Save five sessions of at least five minutes to see pause patterns. Desktop interruptions are counted separately.")
                }
            }
            if let trend = report.moodTrend, trend.highest != nil {
                Section("Mood") { MoodFinding(trend: trend, openFocus: openFocus) }
            }
            #if !DEEP_NO_SCREEN_TIME
            if report.trackedEntries.isEmpty {
                OffTaskSection(report: report, openFocus: openFocus)
            }
            #endif
        }
        .tint(FocusStyle.slate)
        .navigationTitle("Focus quality")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct QualitySection: View {
    let quality: FocusQuality
    let comparisonPeriod: String
    let openFocus: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var phone: Bool { quality.source == .phone }
    private var event: String { phone ? "pauses" : "interruptions" }
    private var title: String { phone ? "iPhone timer" : "Desktop" }

    var body: some View {
        let summary = quality.current
        let clean = quality.uninterrupted.count
        let fraction = Double(clean) / Double(summary.samples.count)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        Section {
            layout {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.14), lineWidth: 8)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(FocusStyle.sage,
                                style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                        .font(.headline).dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .monospacedDigit().minimumScaleFactor(0.7)
                }
                .frame(width: 68, height: 68).padding(5)
                VStack(alignment: .leading, spacing: 5) {
                    Text(phone ? "Without pauses" : "Uninterrupted").font(.headline)
                    Text("\(clean) of \(summary.samples.count) sessions").foregroundStyle(.secondary)
                    Text("\(durationLabel(summary.seconds)) total").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("quality.\(phone ? "phone" : "desktop").clean")
            VStack(alignment: .leading, spacing: 5) {
                LabeledContent(phone ? "Pauses per hour" : "Interruptions per hour", value: rateText(summary.rate))
                if let previous = quality.previousRate {
                    Text("\(summary.rate < previous ? "Down" : "Up") from \(rateText(previous)) in \(comparisonPeriod)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let entry = quality.longest {
                NavigationLink {
                    SessionNoteDestination(entryID: entry.id, openFocus: openFocus)
                } label: {
                    LabeledContent("Longest without \(event)", value: durationLabel(entry.seconds))
                }
            }
            sampleLink(title: "All sessions", summary: summary)
        } header: { Text(title) }

        Section {
            if let (part, group) = quality.bestPart {
                sampleLink(title: part.title, summary: group, icon: "clock")
            }
            if let (length, group) = quality.bestLength {
                sampleLink(title: length.title, summary: group, icon: "timer")
            }
            if quality.bestPart == nil && quality.bestLength == nil {
                Text("No clear pattern yet").foregroundStyle(.secondary)
            }
            DisclosureGroup("How this works") {
                Text(phone ? "A pause is a gap between timer runs. Only sessions of five minutes or longer count."
                           : "Desktop interruptions can include pauses, time away and temporary unblocks. Only sessions of five minutes or longer count.")
                Text("We compare groups with at least five sessions and two hours of focus. A pattern appears when there are at least five \(event) overall and a group’s rate is 25% or more below average.")
            }.font(.subheadline).foregroundStyle(.secondary)
        } header: { Text("Fewer \(event)") }
    }

    private func sampleLink(title: String, summary: FocusQuality.Summary, icon: String? = nil) -> some View {
        NavigationLink {
            List(summary.samples, id: \.entry.id) { sample in
                SessionHistoryLink(entry: sample.entry, showDesktopDetails: true, openFocus: openFocus)
            }.navigationTitle(title)
        } label: {
            if let icon {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                        Text("\(rateText(summary.rate)) per hour, \(rateText(quality.current.rate)) overall")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: icon).foregroundStyle(FocusStyle.sage) }
            } else {
                LabeledContent(title, value: summary.samples.count.formatted())
            }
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
                    Text("\(group.part.title) had the highest ratings").font(.headline)
                    Text("\(decimal(group.average)) of 10, compared with \(decimal(group.overall)) overall")
                        .font(.subheadline).foregroundStyle(Color.secondary)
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("deep.moodWords") private var useWords = false

    var body: some View {
        List {
            Section {
                if typeSize.isAccessibilitySize {
                    moodInput.pickerStyle(.inline)
                } else {
                    moodInput.pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            } header: {
                Text("Mood input")
            } footer: {
                Text("Review and History use this choice. Both keep the same 10-point scale.")
            }
            if let trend {
                let day = selectedDay(in: trend)
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Average mood").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(decimal(trend.average)).font(.largeTitle.bold()).monospacedDigit()
                            Text("of 10").font(.title3.weight(.medium)).foregroundStyle(.secondary)
                        }
                        graph(trend, day: day)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 20) { legend }
                            VStack(alignment: .leading) { legend }
                        }.font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                    if let day {
                        LabeledContent {
                            Text(decimal(day.average)).font(.headline).monospacedDigit().foregroundStyle(FocusStyle.metal)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(day.id, format: .dateTime.month().day().year())
                                Text(day.count == 1 ? "1 rating in 7 days" : "\(day.count) ratings in 7 days")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if trend.highest != nil {
                    Section {
                        MoodFinding(trend: trend, openFocus: openFocus)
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
                    description: Text("Rate a session in Review or edit it in History. Imported desktop ratings also appear here."))
                    .listRowBackground(Color.clear)
            }
        }
        .tint(FocusStyle.metal)
        .navigationTitle("Mood trend")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var moodInput: some View {
        Picker("Mood input", selection: $useWords) {
            Text("Numbers (1–10)").tag(false)
            Text("Words").tag(true)
        }
        .accessibilityIdentifier("insights.moodInput")
    }

    @ViewBuilder private var legend: some View {
        HStack(spacing: 5) {
            Circle().fill(Color.secondary.opacity(0.65)).frame(width: 7, height: 7)
            Text("Ratings")
        }
        HStack(spacing: 5) {
            Capsule().fill(FocusStyle.metal).frame(width: 16, height: 3)
            Text("7-day average")
        }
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
                        .symbolSize(34).foregroundStyle(Color.secondary.opacity(0.52))
                }
            }
            ForEach(trend.days) { item in
                AreaMark(x: .value("Day", item.id, unit: .day, calendar: calendar),
                         yStart: .value("Baseline", 1.0), yEnd: .value("7-day average", item.average))
                    .foregroundStyle(LinearGradient(colors: [FocusStyle.metal.opacity(0.22), FocusStyle.metal.opacity(0.01)],
                                                    startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
                LineMark(x: .value("Day", item.id, unit: .day, calendar: calendar),
                         y: .value("7-day average", item.average))
                    .foregroundStyle(FocusStyle.metal)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let day {
                RuleMark(x: .value("Day", day.id, unit: .day, calendar: calendar))
                    .foregroundStyle(Color.secondary.opacity(0.45))
                PointMark(x: .value("Day", day.id, unit: .day, calendar: calendar),
                          y: .value("7-day average", day.average))
                    .symbolSize(70).foregroundStyle(FocusStyle.metal)
            }
        }
        .chartYScale(domain: 1.0...10.0)
        .chartYAxis { AxisMarks(values: [1, 4, 7, 10]) }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .chartXSelection(value: Binding<Date?>(get: { selection }, set: { value in
            if let value { selection = value }
        }))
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
                    Text("\(calendar.weekdaySymbols[weekday]), \(hourLabel(hour))")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Text(durationLabel(total)).font(.largeTitle.bold()).monospacedDigit()
                        .accessibilityIdentifier("heatmap.total")
                    grid(maximum: maximum)
                    HStack(spacing: 4) {
                        Text("0")
                        ForEach(0...4, id: \.self) { level in
                            cell(level).frame(width: 16, height: 16)
                        }
                        Text(durationLabel(maximum))
                    }.font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing).accessibilityHidden(true)
                }.padding(.vertical, 6)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                    : AnyLayout(HStackLayout())
                layout {
                    Picker("Weekday", selection: $weekday) {
                        ForEach(days, id: \.self) { day in Text(calendar.weekdaySymbols[day]).tag(day) }
                    }
                    .accessibilityLabel("Weekday")
                    .accessibilityValue(calendar.weekdaySymbols[weekday])
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Picker("Hour", selection: $hour) {
                        ForEach(0..<24, id: \.self) { index in Text(hourLabel(index)).tag(index) }
                    }
                    .accessibilityLabel("Hour")
                    .accessibilityValue(hourLabel(hour))
                }.pickerStyle(.menu).labelsHidden().buttonStyle(.borderless)
            } footer: {
                if report.estimatedSessions > 0 {
                    Text("Hourly totals include estimates for sessions without timer intervals.")
                }
            }
            Section("Sessions") {
                if total == 0 {
                    Text("No focus time in this hour").foregroundStyle(Color.secondary)
                } else {
                    ForEach(report.contributions(duringHour: hour, weekday: weekday)) { credit in
                        SessionHistoryLink(entry: credit.entry, creditedSeconds: credit.seconds, openFocus: openFocus)
                    }
                }
            }
        }
        .tint(FocusStyle.slate)
        .sensoryFeedback(.selection, trigger: weekday * 24 + hour)
        .navigationTitle("Focus heatmap")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var spokenTotal: String {
        Duration.seconds(report.hoursByWeekday[weekday][hour])
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    private func hourLabel(_ hour: Int, hourOnly: Bool = false) -> String {
        var format = hourOnly ? Date.FormatStyle.dateTime.hour() : Date.FormatStyle.dateTime.hour().minute()
        // A fixed clock in UTC avoids missing hours on local DST transition dates.
        format.timeZone = TimeZone(secondsFromGMT: 0)!
        return Date(timeIntervalSince1970: Double(hour * 3600)).formatted(format)
    }

    // Height carries the same four levels as the tint, even in grayscale.
    private func cell(_ level: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2).fill(Color(uiColor: .tertiarySystemFill))
            if level > 0 {
                RoundedRectangle(cornerRadius: 2)
                    .fill(FocusStyle.sage.opacity(0.8 + Double(level) * 0.05))
                    .scaleEffect(x: 1, y: CGFloat(level) / 4, anchor: .bottom)
            }
        }
    }

    private func hourCell(day: Int, index: Int, maximum: Int, width: CGFloat) -> some View {
        let value = report.hoursByWeekday[day][index]
        let level = maximum > 0 ? Int(ceil(Double(value) * 4 / Double(maximum))) : 0
        return cell(level)
            .overlay {
                if day == weekday && index == hour {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary, lineWidth: 2).padding(-1)
                }
            }
            .padding(.horizontal, 0.7).frame(width: width)
    }

    private func dayRow(_ day: Int, maximum: Int) -> some View {
        GeometryReader { geometry in
            let width: CGFloat = geometry.size.width / 24
            HStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { index in
                    hourCell(day: day, index: index, maximum: maximum, width: width)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .contentShape(Rectangle())
            .onTapGesture { (point: CGPoint) in
                guard width > 0 else { return }
                weekday = day
                hour = Swift.max(0, Swift.min(23, Int(point.x / width)))
            }
        }.frame(height: 26)
    }

    private var ticks: some View {
        let labels: [Int] = typeSize.isAccessibilitySize ? [0, 12] : [0, 6, 12, 18]
        return HStack(spacing: 0) {
            ForEach(labels, id: \.self) { tick in
                Text(hourLabel(tick, hourOnly: true)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.environment(\.layoutDirection, .leftToRight)
    }

    private func grid(maximum: Int) -> some View {
        let names = typeSize.isAccessibilitySize ? calendar.veryShortWeekdaySymbols : calendar.shortWeekdaySymbols
        return Grid(horizontalSpacing: 6, verticalSpacing: 3) {
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                ticks
            }
            ForEach(days, id: \.self) { day in
                GridRow {
                    Text(names[day])
                        .foregroundStyle(weekday == day ? FocusStyle.metal : Color.secondary)
                        .gridColumnAlignment(.leading)
                    dayRow(day, maximum: maximum)
                }
            }
        }
        .font(.caption.weight(.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus by weekday and hour")
        .accessibilityValue("\(calendar.weekdaySymbols[weekday]), \(hourLabel(hour)), \(spokenTotal)")
        .accessibilityAdjustableAction { direction in
            let forward: Bool
            switch direction {
            case .increment: forward = true
            case .decrement: forward = false
            @unknown default: return
            }
            guard let next = report.adjacentFocusHour(weekday: weekday, hour: hour, forward: forward) else { return }
            weekday = next.weekday
            hour = next.hour
        }
        .accessibilityHint("Swipe up or down to move between hours with focus time. Use the weekday and hour menus to check any hour.")
        .accessibilityIdentifier("insights.heatmap.grid")
    }
}
