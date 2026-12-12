import SwiftUI
import Darwin

private func clockLabel(_ hour: Int) -> String {
    var style = Date.FormatStyle.dateTime.hour()
    style.timeZone = TimeZone(secondsFromGMT: 0)!
    return Date(timeIntervalSince1970: Double(hour % 24) * 3600).formatted(style)
}

private func windowLabel(_ hour: Int) -> String {
    clockLabel(hour) + " – " + clockLabel(hour + 2)
}

private struct Twilight: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.055, green: 0.095, blue: 0.20),
                                    Color(red: 0.12, green: 0.21, blue: 0.37)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.indigo.opacity(0.42), .clear], center: .bottomLeading,
                           startRadius: 0, endRadius: 250)
            RadialGradient(colors: [.teal.opacity(0.25), .clear], center: .topTrailing,
                           startRadius: 0, endRadius: 185)
        }
    }
}

/// One tick per quarter hour. The number of starts determines length.
/// Marks run clockwise from midnight, even in right-to-left locales.
private struct RhythmClock: View {
    let bins: [Int]
    let hour: Int
    var miniature = false

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let maxCount = Double(max(1, bins.max() ?? 0))
            func point(_ index: Double, _ radius: CGFloat) -> CGPoint {
                let angle = index * Double.pi / 48
                let dx = CGFloat(Darwin.sin(angle))
                let dy = CGFloat(Darwin.cos(angle))
                return CGPoint(x: center.x + dx * r * radius, y: center.y - dy * r * radius)
            }
            func stroke(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat) {
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let first = hour * 4
            let inner: CGFloat = miniature ? 0.48 : 0.62
            for i in 0..<96 {
                let chosen = (i - first + 96) % 96 < 8
                let amount = CGFloat(Darwin.sqrt(Double(bins[i]) / maxCount))
                let strength: CGFloat = i % 4 == 0 ? 0.085 : 0.032
                let length = bins[i] > 0 ? 0.12 + amount * (0.97 - inner - 0.12) : strength
                let ink = i < 24 || i >= 80 ? Color(red: 0.67, green: 0.63, blue: 1) : Color(red: 0.37, green: 0.82, blue: 0.99)
                let tick = bins[i] > 0 ? ink : Color.white.opacity(i % 4 == 0 ? 0.48 : 0.22)
                let color = chosen ? FocusStyle.sunlight : tick
                let width = r * (bins[i] > 0 ? 0.031 : 0.016)
                stroke(point(Double(i) + 0.5, inner), point(Double(i) + 0.5, inner + length), color, width)
            }
            var arc = Path()
            arc.addArc(center: center, radius: r * (inner - 0.055),
                       startAngle: .degrees(Double(hour) * 15 - 90),
                       endAngle: .degrees(Double(hour + 2) * 15 - 90), clockwise: false)
            context.stroke(arc, with: .color(FocusStyle.sunlight), style: StrokeStyle(lineWidth: r * 0.031, lineCap: .round))
            let sun = point(Double(first + 4), inner - 0.055)
            let radius = r * 0.042
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(FocusStyle.sunlight))
            if !miniature {
                for h in [0, 6, 12, 18] {
                    let label = Text(h == 0 ? "00" : String(h)).font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundColor(.white.opacity(0.8))
                    context.draw(label, at: point(Double(h * 4), 0.44))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(miniature)
    }
}

struct WindowInvitation: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let rhythm: FocusRhythm
    let period: String
    let openFocus: () -> Void
    @State private var showing = false

    var body: some View {
        let trial = store.journal.windowTrial
        let hour = trial?.hour ?? rhythm.initialHour
        let days = rhythm.windows[hour].regularDays
        Button { showing = true } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(trial == nil ? "Focus window" : "7-day experiment").font(.subheadline.weight(.medium))
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }.foregroundStyle(FocusStyle.sunlight)
                    if let trial {
                        Text(windowLabel(hour)).font(.title3.bold())
                        TrialSummary(trial: trial, entries: store.journal.sessions, compact: true)
                    } else if rhythm.suggestedHour != nil {
                        Text(windowLabel(hour)).font(.title3.bold())
                        Text("15+ min on \(days) days")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.9))
                        Text(period).font(.caption).foregroundStyle(.white.opacity(0.76))
                    } else {
                        Text("When do you get started?").font(.headline)
                        Text("Explore your day").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    RhythmClock(bins: rhythm.startsByQuarter, hour: hour, miniature: true)
                        .frame(width: 88, height: 88)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 13)
            .background { Twilight().clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("rhythm.open")
        .sheet(isPresented: $showing) {
            FocusRhythmView(rhythm: rhythm, period: period, initialHour: hour) {
                showing = false
                openFocus()
            }
        }
    }
}

struct TodayRhythmLoader: ViewModifier {
    @EnvironmentObject private var store: JournalStore
    let date: Date
    @Binding var rhythm: FocusRhythm?
    @Binding var focusedToday: Int

    private struct Key: Equatable {
        let entries: [FocusEntry]
        let day: Date
        let calendar: Calendar
    }

    func body(content: Content) -> some View {
        let calendar = Calendar.current
        let key = Key(entries: store.journal.sessions, day: calendar.startOfDay(for: date), calendar: calendar)
        content.task(id: key) {
            let now = date
            let result = await Task.detached(priority: .utility) {
                let start = InsightPeriod.month.bounds(ending: now, first: nil, calendar: key.calendar).start
                let recent = key.entries.filter { $0.startedAt >= start && $0.startedAt <= now && $0.seconds > 0 }
                    .sorted { $0.startedAt > $1.startedAt }
                let seconds = recent.reduce(0) { $0 + ($1.startedAt >= key.day ? $1.seconds : 0) }
                return (FocusRhythm(entries: recent, calendar: key.calendar), seconds)
            }.value
            if !Task.isCancelled {
                rhythm = result.0
                focusedToday = result.1
            }
        }
    }
}

private struct FocusRhythmView: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    let rhythm: FocusRhythm
    let period: String
    let initialHour: Int
    let openFocus: () -> Void
    @State private var selected: Int?
    @State private var comparison: FocusRhythm.Comparison?
    @State private var comparedHour: Int?
    @State private var confirmEnd = false

    private var hour: Int { selected ?? initialHour }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    dial
                        .listRowBackground(Twilight())
                        .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16))
                }
                if let trial = store.journal.windowTrial {
                    Section {
                        TrialSummary(trial: trial, entries: store.journal.sessions, compact: false)
                        Button("End experiment", role: .destructive) { confirmEnd = true }
                            .accessibilityIdentifier("rhythm.end")
                            .confirmationDialog("Remove this experiment?", isPresented: $confirmEnd, titleVisibility: .visible) {
                                Button("Remove experiment", role: .destructive) {
                                    store.change { $0.windowTrial = nil }
                                }
                            } message: { Text("Your saved sessions will stay in History.") }
                    } header: { Text("7-day experiment · " + windowLabel(trial.hour)) }
                } else {
                    Section {
                        Button {
                            let trial = WindowTrial(hour: hour, now: .now, calendar: .current)
                            store.change { $0.windowTrial = trial }
                        } label: {
                            Label("Try for 7 days", systemImage: "calendar.badge.plus")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .accessibilityIdentifier("rhythm.try")
                    } footer: {
                        Text("Start a session of 15 minutes or more on three days. Today tracks the next seven windows and compares them with the previous week.")
                    }
                }
                if let comparison, comparedHour == hour {
                    WindowComparison(comparison: comparison, openFocus: openFocus)
                }
                Section {
                    DisclosureGroup("How to read the dial") {
                        Text("Each tick covers 15 minutes. Taller ticks mean more starts. Tap the dial to move the gold two-hour window.")
                        Text("We count the full duration of sessions that start in the window. A day qualifies with at least one session of 15 minutes or longer. After midnight, the second hour of an overnight window counts with the evening before.")
                        Text("After five sessions, Deep highlights a window that repeats on at least three days. Ties favor more focus, capped at one hour per day. These patterns describe your history and may reflect your schedule.")
                    }.font(.subheadline)
                }
            }
            .navigationTitle("Focus window").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: hour) {
                let value = hour, model = rhythm
                let result = await Task.detached(priority: .userInitiated) { model.compare(hour: value) }.value
                if !Task.isCancelled { comparison = result; comparedHour = value }
            }
        }.tint(.blue)
    }

    private var dial: some View {
        let window = rhythm.windows[hour]
        return VStack(spacing: 10) {
            HStack {
                Text(period).font(.subheadline.weight(.medium))
                Spacer()
                if let suggestion = rhythm.suggestedHour {
                    if suggestion == hour {
                        Label("Most regular", systemImage: "sparkle").foregroundStyle(FocusStyle.sunlight)
                    } else {
                        Button("Reset") { selected = suggestion }.buttonStyle(.borderless).tint(FocusStyle.sunlight)
                    }
                }
            }.font(.subheadline)
            dialFace
            windowPicker
            let repeatLabel = window.regularDays == 1 ? "1 day" : "\(window.regularDays) days"
            Text("\(durationLabel(window.seconds)) total · \(repeatLabel) with 15+ min")
                .font(.subheadline).foregroundStyle(.white.opacity(0.86)).multilineTextAlignment(.center)
        }.foregroundStyle(.white)
    }

    private var dialFace: some View {
        let window = rhythm.windows[hour]
        return RhythmClock(bins: rhythm.startsByQuarter, hour: hour)
            .frame(maxWidth: 264)
            .overlay {
                VStack(spacing: 4) {
                    Image(systemName: icon).font(.title3).foregroundStyle(FocusStyle.sunlight)
                    Text(window.starts.formatted()).font(.system(.title, design: .rounded).bold())
                        .monospacedDigit().contentTransition(.numericText())
                    Text(window.starts == 1 ? "start" : "starts").font(.caption)
                }.dynamicTypeSize(...DynamicTypeSize.large)
            }
            .contentShape(Circle())
            .overlay { clockInput }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Session starts in " + windowLabel(hour)))
            .accessibilityValue(Text(window.starts.formatted()))
            .accessibilityAdjustableAction { direction in
                selected = (hour + (direction == .increment ? 1 : 23)) % 24
            }
            .accessibilityIdentifier("rhythm.clock")
            .sensoryFeedback(.selection, trigger: hour)
    }

    private var clockInput: some View {
        GeometryReader { box in
            Color.clear.contentShape(Circle()).onTapGesture { point in
                let dx = Double(point.x - box.size.width / 2)
                let dy = Double(point.y - box.size.height / 2)
                guard Darwin.hypot(dx, dy) > Double(box.size.width) * 0.17 else { return }
                let angle = Darwin.atan2(dx, -dy)
                selected = (Int((angle * 12 / Double.pi).rounded(.down)) + 24) % 24
            }
        }
    }

    private var windowPicker: some View {
        HStack {
            Button { selected = (hour + 23) % 24 } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }.accessibilityLabel("Earlier window")
            Spacer(minLength: 4)
            Text(windowLabel(hour)).font(.title2.bold()).monospacedDigit()
                .multilineTextAlignment(.center).accessibilityIdentifier("rhythm.time")
            Spacer(minLength: 4)
            Button { selected = (hour + 1) % 24 } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }.accessibilityLabel("Later window")
        }.buttonStyle(.plain)
    }

    private var icon: String {
        switch DayPart(hour: hour) {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }
}

private struct WindowComparison: View {
    let comparison: FocusRhythm.Comparison
    let openFocus: () -> Void

    var body: some View {
        let inside = comparison.inside
        let outside = comparison.outside
        Section {
            if inside.entries.count >= 3 && outside.entries.count >= 3 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { key }
                    VStack(alignment: .leading) { key }
                }.font(.caption)
                if let a = inside.medianSeconds, let b = outside.medianSeconds {
                    bars("Median session", Double(a), Double(b), max(Double(a), Double(b)),
                         durationLabel(a), durationLabel(b))
                }
                if inside.targets >= 3, outside.targets >= 3 {
                    bars("Reached target", Double(inside.reached) / Double(inside.targets),
                         Double(outside.reached) / Double(outside.targets), 1,
                         "\(inside.reached) of \(inside.targets)", "\(outside.reached) of \(outside.targets)")
                }
                if inside.pauseCounts >= 3, outside.pauseCounts >= 3 {
                    bars("No timer pauses", Double(inside.withoutPauses) / Double(inside.pauseCounts),
                         Double(outside.withoutPauses) / Double(outside.pauseCounts), 1,
                         "\(inside.withoutPauses) of \(inside.pauseCounts)", "\(outside.withoutPauses) of \(outside.pauseCounts)")
                }
                if inside.tracked >= 3, outside.tracked >= 3 {
                    bars("Reported off-task use · 1+ min",
                         Double(inside.reportedOffTask) / Double(inside.tracked),
                         Double(outside.reportedOffTask) / Double(outside.tracked), 1,
                         "\(inside.reportedOffTask) of \(inside.tracked)", "\(outside.reportedOffTask) of \(outside.tracked)")
                }
                if inside.desktopCounts >= 3, outside.desktopCounts >= 3 {
                    bars("Uninterrupted on desktop", Double(inside.uninterrupted) / Double(inside.desktopCounts),
                         Double(outside.uninterrupted) / Double(outside.desktopCounts), 1,
                         "\(inside.uninterrupted) of \(inside.desktopCounts)", "\(outside.uninterrupted) of \(outside.desktopCounts)")
                }
                if inside.ratings >= 3, outside.ratings >= 3, let a = inside.mood, let b = outside.mood {
                    let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
                    bars("Average mood", a, b, 10, "\(a.formatted(format))/10", "\(b.formatted(format))/10")
                }
            } else {
                Text("Comparisons appear with three sessions inside and three outside this window.")
                    .foregroundStyle(.secondary)
            }
            rows("In this window", inside.entries)
            rows("Other times", outside.entries)
        } header: { Text("How it compares") } footer: {
            Text("Each measure uses at least three records in each group. Pauses and interruptions use sessions of five minutes or longer.")
            if inside.tracked >= 3, outside.tracked >= 3 {
                Text("Off-task use counts tracked sessions of at least five minutes in which Screen Time reported a full minute in selected apps. Short visits may be missed.")
            }
        }
    }

    @ViewBuilder private var key: some View {
        Label("This window", systemImage: "circle.fill").foregroundStyle(.blue)
        Label("Other times", systemImage: "circle.fill").foregroundStyle(.secondary)
    }

    private func bars(_ title: String, _ a: Double, _ b: Double, _ limit: Double,
                      _ first: String, _ second: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            Grid(horizontalSpacing: 12, verticalSpacing: 5) {
                GridRow {
                    ProgressView(value: a, total: limit).tint(.blue)
                    Text(first).gridColumnAlignment(.trailing)
                }
                GridRow {
                    ProgressView(value: b, total: limit).tint(Color.secondary)
                    Text(second).foregroundStyle(.secondary)
                }
            }.font(.subheadline.monospacedDigit())
        }.padding(.vertical, 4)
            .accessibilityElement(children: .ignore).accessibilityLabel(title)
            .accessibilityValue("This window, \(first). Other times, \(second).")
    }

    @ViewBuilder
    private func rows(_ title: String, _ entries: [FocusEntry]) -> some View {
        if !entries.isEmpty {
            NavigationLink {
                List(entries) { entry in
                    SessionHistoryLink(entry: entry, showDesktopDetails: true, openFocus: openFocus)
                }.navigationTitle(title)
            } label: {
                LabeledContent(title, value: entries.count.formatted())
            }
        }
    }
}

private struct TrialSummary: View {
    let trial: WindowTrial
    let entries: [FocusEntry]
    let compact: Bool

    private struct Request: Equatable {
        let trial: WindowTrial
        let entries: [FocusEntry]
        let hour: Date?
    }

    @State private var progress: WindowTrial.Progress?

    var body: some View {
        let request = Request(trial: trial, entries: entries, hour: Calendar.current.dateInterval(of: .hour, for: .now)?.start)
        Group {
            if let progress {
                summary(progress)
            } else {
                ProgressView()
            }
        }
        .task(id: request) {
            let result = await Task.detached(priority: .utility) {
                request.trial.progress(entries: request.entries, now: .now)
            }.value
            if !Task.isCancelled { progress = result }
        }
    }

    private func summary(_ progress: WindowTrial.Progress) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if compact {
                Text(progress.finished ? "See your results" : progress.completed >= 3 ? "Goal reached" :
                        "\(progress.completed) of 3 days")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.9))
            } else {
                Text(progress.finished ? "Your week in focus" :
                     (progress.completed >= 3 ? "Goal reached" : "\(progress.completed) of 3 days"))
                    .font(.headline).accessibilityIdentifier("rhythm.progress")
                let first = progress.days[0]
                let last = progress.days[6]
                Text(dateLabel(first) + " – " + dateLabel(last))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: compact ? 5 : 7) {
                ForEach(0..<7, id: \.self) { index in
                    let done = progress.seconds[index] > 0
                    VStack(spacing: 6) {
                        if !compact {
                            Text(dateLabel(progress.days[index], weekday: true)).font(.caption2)
                                .foregroundStyle(.secondary).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        }
                        Capsule().fill(done ? (compact ? FocusStyle.sunlight : Color.blue) :
                                        (compact ? Color.white.opacity(0.26) : Color.secondary.opacity(0.2)))
                            .frame(height: compact ? 5 : 9)
                            .overlay {
                                if progress.currentIndex == index {
                                    Capsule().strokeBorder(compact ? Color.white : Color.primary, lineWidth: 1.5)
                                }
                            }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(dateLabel(progress.days[index]))
                    .accessibilityValue(done ? durationLabel(progress.seconds[index]) : "No qualifying session")
                }
            }
            if !compact {
                if progress.finished {
                    Text("You focused for 15+ minutes on \(progress.completed) of 7 days, compared with \(progress.previous) the week before.")
                    LabeledContent("Time in qualifying sessions", value: durationLabel(progress.total))
                } else {
                    Text("Start a session in this window and save at least 15 minutes. Any three days count.")
                    Text("Previous week · \(progress.previous) of 7 days").foregroundStyle(.secondary)
                }
                if trial.timeZone.identifier != TimeZone.current.identifier {
                    Text("Times in \(trial.timeZone.identifier)").foregroundStyle(.secondary)
                }
            }
        }
        .font(.subheadline)
    }

    private func dateLabel(_ date: Date, weekday: Bool = false) -> String {
        var style = weekday ? Date.FormatStyle.dateTime.weekday(.narrow) : Date.FormatStyle.dateTime.month().day()
        style.timeZone = trial.timeZone
        return date.formatted(style)
    }
}
