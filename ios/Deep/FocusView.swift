import SwiftUI
import UserNotifications

private func timerPreference(_ key: String) -> String {
    #if DEBUG
    // A test journal can be reopened, but its display choices shouldn't
    // change the clock in another journal or the installed app.
    if let id = ProcessInfo.processInfo.environment["DEEP_UI_TEST_JOURNAL"].flatMap(UUID.init(uuidString:)) {
        return key + "." + id.uuidString
    }
    #endif
    return key
}

struct FocusView: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var blocking: AppBlocking
    @Binding var tab: AppTab
    @Binding var alertsEnabled: Bool
    @AppStorage(timerPreference("deep.showClockFace")) private var showClockFace = false
    @AppStorage(timerPreference("deep.showHorizon")) private var showHorizon = true
    @State private var sheet: SessionSheet?
    @State private var requestingAlerts = false
    @State private var elapsedFocus: ActiveFocus?
    @State private var day = Journal.dayKey(.now)

    var body: some View {
        NavigationStack {
            Group {
                if let focus = store.journal.active {
                    if elapsedFocus == focus || focus.endDate(at: .now) != nil {
                        ReviewSession(focus: focus, tab: $tab).id(focus.id).navigationTitle("Review session")
                    } else {
                        let task = store.journal.tasks.first { $0.id == focus.taskID }
                        let savedSessions = task.map { store.journal.savedSessions(for: $0) } ?? []
                        let pickup = task.flatMap { task -> String? in
                            let text = store.journal.pickup(for: task, from: savedSessions)
                            return text == task.title ? nil : text
                        }
                        TimelineView(.periodic(from: focus.startedAt, by: 1)) { tick in
                            SessionTimer(focus: focus, date: tick.date, showClockFace: showClockFace,
                                         showHorizon: showHorizon, pickup: pickup, openDetails: { sheet = .details }) {
                                store.change { $0.pauseOrResume(at: .now) }
                            }
                            .onChange(of: focus.endDate(at: tick.date), initial: true) { _, end in
                                if end != nil { elapsedFocus = focus }
                            }
                        }
                        .safeAreaInset(edge: .bottom) {
                            if blocking.checkingAccess {
                                ProgressView("Checking Screen Time").font(.footnote)
                            } else if let problem = blocking.problem {
                                Button { sheet = .blocking } label: { Text(problem).font(.footnote).frame(minHeight: 44) }
                                    .padding(.horizontal)
                                    .accessibilityIdentifier("focus.blockingIssue")
                                    .accessibilityHint("Open app blocking settings")
                            } else if blocking.tracking, blocking.reading?.segment != nil,
                                      let minutes = blocking.minutes(for: focus.id) {
                                Button { sheet = .blocking } label: {
                                    Label(minutes == 0 ? "Tracking off-task time" : "Off task · " + offTaskLabel(minutes),
                                          systemImage: "hourglass")
                                        .font(.footnote).frame(minHeight: 44)
                                }
                            } else if blocking.armedFocus == focus {
                                Button { sheet = .blocking } label: {
                                    Label("App blocking on", systemImage: "shield.fill")
                                        .font(.footnote).frame(minHeight: 44)
                                }
                                .accessibilityHint("Change which apps are blocked")
                            }
                        }
                        .toolbar(.hidden, for: .tabBar)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { tab = .today } label: { Label("Back to Today", systemImage: "chevron.down") }
                                    .accessibilityHint("Leaves the session running or paused")
                            }
                            ToolbarItemGroup(placement: .topBarTrailing) {
                                Button { sheet = .jot } label: { Label("Jot a task", systemImage: "square.and.pencil") }
                                    .accessibilityHint("Capture a task without leaving the timer")
                                Menu {
                                    Button("Finish session", systemImage: "checkmark") {
                                        store.change { $0.finish(at: .now) }
                                    }
                                    if focus.canExtend {
                                        Button("Add 5 minutes", systemImage: "plus.circle") {
                                            store.change { journal in
                                                if journal.active?.id == focus.id { journal.active?.extendFiveMinutes(at: .now) }
                                            }
                                        }
                                    }
                                    if let task, !task.steps.isEmpty || task.note != nil || task.link != nil || task.dueDay != nil || pickup != nil || !savedSessions.isEmpty {
                                        Button("Task details", systemImage: "list.bullet") { sheet = .details }
                                    }
                                    if store.journal.openTasks(on: day).contains(where: { $0.id != focus.taskID }) {
                                        Button("Switch task", systemImage: "arrow.left.arrow.right") { sheet = .switchTask }
                                    }
                                    Divider()
                                    Button("App blocking", systemImage: "shield") { sheet = .blocking }
                                    Toggle("Mountain view", isOn: $showHorizon)
                                        .menuActionDismissBehavior(.enabled)
                                    Toggle("Clock face", isOn: $showClockFace)
                                        .menuActionDismissBehavior(.enabled)
                                    Toggle("Notify when finished", isOn: Binding(get: { alertsEnabled }, set: setAlerts))
                                        .disabled(requestingAlerts)
                                } label: { Label("Session options", systemImage: "ellipsis") }
                                .accessibilityLabel("Session options")
                            }
                        }
                    }
                } else {
                    ContentUnavailableView {
                        Label("Ready to focus", systemImage: "timer")
                    } actions: { Button("Choose a task") { tab = .today } }
                    .navigationTitle("Focus")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { sheet = .blocking } label: { Label("App blocking", systemImage: "shield") }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { day = Journal.dayKey(.now) }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                day = Journal.dayKey(.now)
            }
            .sheet(item: $sheet) { destination in
                switch destination {
                case .blocking:
                    BlockingSettings()
                case .switchTask:
                    if let focus = store.journal.active {
                        SwitchTaskView(sessionID: focus.id).presentationDragIndicator(.visible)
                    }
                case .details:
                    if let focus = store.journal.active {
                        TaskDetailsSheet(taskID: focus.taskID).presentationDragIndicator(.visible)
                    }
                case .jot:
                    if store.journal.active != nil { AddTaskView(destination: .later, isJot: true).presentationDragIndicator(.visible) }
                }
            }
        }
    }

    private func setAlerts(_ enabled: Bool) {
        if !enabled { alertsEnabled = false; return }
        requestingAlerts = true
        Task { @MainActor in
            defer { requestingAlerts = false }
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                alertsEnabled = granted
                if !granted { store.message = "You can allow completion alerts in iPhone Settings. Your timer still keeps time." }
            } catch {
                store.message = error.localizedDescription
            }
        }
    }
}

private enum SessionSheet: String, Identifiable {
    case switchTask, details, jot, blocking
    var id: Self { self }
}

private struct SessionTimer: View {
    @ScaledMetric(relativeTo: .largeTitle) private var digits: CGFloat = 80
    let focus: ActiveFocus
    let date: Date
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @EnvironmentObject private var blocking: AppBlocking
    let showClockFace: Bool
    let showHorizon: Bool
    let pickup: String?
    let openDetails: () -> Void
    let toggle: () -> Void

    private var paused: Bool {
        if case .paused = focus.clock { return true }
        return false
    }

    var body: some View {
        let remaining = focus.remaining(at: date)
        let seconds = Int(ceil(remaining))
        let progress = focus.completedFraction(at: date)
        let scenery = showHorizon && verticalSize != .compact
        let hasFooter = blocking.reading?.segment != nil || blocking.checkingAccess || blocking.problem != nil || blocking.armedFocus == focus
        GeometryReader { viewport in
            let size = viewport.size
            let diameter = min(max(0, size.width - 48), min(digits * 3, 350))
            if typeSize.isAccessibilitySize {
                largeTimer(seconds: seconds, progress: progress, size: size, scenery: scenery)
            } else {
                let fraction: CGFloat = showClockFace ? 0.25 : 0.39
                let artHeight = scenery ? min(size.height * fraction, size.width * 0.84) : 0
                ScrollView {
                    VStack(spacing: 0) {
                        controls(seconds: seconds, progress: progress, diameter: diameter)
                            .frame(maxWidth: .infinity, minHeight: size.height - artHeight)
                        if artHeight > 0 {
                            horizon(progress: progress).frame(height: artHeight)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .ignoresSafeArea(.container, edges: scenery && !hasFooter ? .bottom : [])
    }

    private func horizon(progress: Double) -> some View {
        FocusHorizon(progress: progress, paused: paused,
                     part: DayPart(hour: Calendar.current.component(.hour, from: date)))
    }

    // Keep the action outside the scrolling content. At the largest sizes,
    // let the clock take precedence if a long task would push it offscreen.
    private func largeTimer(seconds: Int, progress: Double, size: CGSize, scenery: Bool) -> some View {
        let height = scenery ? min(size.height * 0.40, size.width * 0.84) : 0
        let diameter = min(max(0, size.width - 56), max(176, size.height * 0.39))
        let clock = VStack(spacing: 8) {
            countdown(seconds: seconds, progress: progress, diameter: diameter, availableWidth: size.width)
            SessionTiming(focus: focus, date: date, simplified: true)
                .foregroundStyle(FocusStyle.supportingText)
        }
        let title = Text(focus.title)
            .font(.system(.footnote, design: .serif, weight: .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        return VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 16) {
                    title
                    clock
                    pickupButton
                }
                .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    VStack(spacing: 20) {
                        clock
                        title
                        pickupButton
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 22).padding(.vertical, 12)

            ZStack(alignment: .bottom) {
                if scenery { horizon(progress: progress).frame(height: height) }
                HorizonAction(paused: paused, overRidge: scenery, toggle: toggle)
                    .padding(.horizontal, 20)
                    .padding(.bottom, scenery ? max(24, height * 0.14) : 12)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: size.width, height: size.height)
    }

    private var timerTitle: some View {
        Text(focus.title).font(.system(.title2, design: .serif, weight: .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func countdown(seconds: Int, progress: Double, diameter: CGFloat, availableWidth: CGFloat? = nil) -> some View {
        let size = availableWidth.map { min(digits, max(1, $0 * 0.28)) } ?? digits
        return Text(clockDigits(seconds))
            .font(.system(size: size, weight: .light, design: .rounded)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(showClockFace ? 0.25 : 0.4)
            .padding(.horizontal, showClockFace ? 22 : 0)
            .frame(width: showClockFace ? diameter : nil, height: showClockFace ? diameter : nil)
            .background {
                if showClockFace {
                    ClockFace(remainingFraction: 1 - progress)
                        .accessibilityHidden(true)
                }
            }
            // The dial and digits convey the same time. Expose one reading
            // even when SwiftUI wraps the clock in a separate layout node.
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier(showClockFace ? "session.clockFace" : "session.countdown")
            .accessibilityLabel(paused ? "Paused, time remaining" : "Time remaining")
            .accessibilityValue(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
    }

    @ViewBuilder
    private var pickupButton: some View {
        if let pickup {
            Button(action: openDetails) {
                HStack(spacing: 8) {
                    Image(systemName: "text.alignleft").accessibilityHidden(true)
                    Text(pickup).lineLimit(2).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.forward").font(.caption).accessibilityHidden(true)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("session.pickup")
            .accessibilityLabel("Where to pick up")
            .accessibilityValue(pickup)
            .accessibilityHint("Opens task details")
        }
    }

    private func controls(seconds: Int, progress: Double, diameter: CGFloat) -> some View {
        VStack(spacing: 0) {
            timerTitle
            countdown(seconds: seconds, progress: progress, diameter: diameter)
                .padding(.top, showClockFace ? 20 : 6)
            SessionTiming(focus: focus, date: date)
                .foregroundStyle(FocusStyle.supportingText)
                .padding(.top, showClockFace ? 16 : 4)
            Button(action: toggle) {
                Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                    .font(.headline).foregroundStyle(paused ? FocusStyle.night : Color.white)
                    .padding(.horizontal, 12).frame(minHeight: 34)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            .tint(paused ? FocusStyle.sunlight : FocusStyle.filledSlate)
            .accessibilityLabel(paused ? "Resume" : "Pause")
            .sensoryFeedback(.selection, trigger: paused)
            .padding(.top, 28)
            pickupButton.padding(.top, 12)
        }
        .padding(.horizontal, 24).padding(.vertical, 24)
    }
}

/// The ridge carries progress, leaving a single, steady action at thumb height.
private struct HorizonAction: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var buttonWidth: CGFloat = 112
    let paused: Bool
    let overRidge: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .imageScale(.small).accessibilityHidden(true)
                Text(paused ? "Resume" : "Pause")
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(FocusStyle.night)
            .padding(.horizontal, 20)
            .frame(maxWidth: max(232, buttonWidth), minHeight: 64)
            .padding(.vertical, 6)
            .background {
                Capsule().fill(.regularMaterial)
                    .overlay {
                        Capsule().fill(paused ? FocusStyle.sunlight : FocusStyle.mist.opacity(0.93))
                    }
                    .shadow(color: .black.opacity(overRidge ? 0.28 : 0.13), radius: 14, y: 6)
            }
            .overlay {
                Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paused ? "Resume" : "Pause")
        .sensoryFeedback(.selection, trigger: paused)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: paused)
    }
}

struct SessionTiming: View {
    let focus: ActiveFocus
    let date: Date
    var simplified = false

    var body: some View {
        let percent = Int(focus.completedFraction(at: date) * 100)
        Group {
            if focus.endDate(at: date) != nil {
                Text("Ready to review")
            } else if simplified {
                if case let .running(until) = focus.clock {
                    Text("\(Image(systemName: "clock")) Ends \(until, style: .time)")
                        .accessibilityLabel(Text("Ends \(until, style: .time)"))
                } else {
                    Text("Paused")
                }
            } else if case let .running(until) = focus.clock {
                Text("\(percent)% · Ends \(until, style: .time)")
            } else {
                Text("\(percent)% · Paused")
            }
        }
        .font((simplified ? Font.footnote : Font.subheadline).weight(.medium).monospacedDigit())
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("session.timing")
        .accessibilityValue(simplified ? "\(percent)% complete" : "")
    }
}

/// The sun follows elapsed focus, including pauses, relaunches and extensions.
/// The session's existing timeline is the only clock.
private struct FocusHorizon: View {
    @Environment(\.colorScheme) private var scheme
    let progress: Double
    let paused: Bool
    let part: DayPart

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let dark = scheme == .dark
            ZStack(alignment: .bottom) {
                LinearGradient(stops: [
                    .init(color: Color(uiColor: .systemBackground), location: 0),
                    .init(color: dark ? Color(white: 0.17) : Color(white: 0.94), location: 0.25),
                    .init(color: paused ? Color(white: 0.56) : FocusStyle.mist, location: 0.54)
                ], startPoint: .top, endPoint: .bottom)
                RidgeLight(part: part, paused: paused)
                    .frame(width: size.width, height: size.height * 0.72)
                    .overlay(FocusStyle.night.opacity(dark ? 0.36 : 0))
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.19)
                    ], startPoint: .top, endPoint: .bottom))
                SunPath(progress: CGFloat(progress), paused: paused, dark: dark)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SunPath: View {
    let progress: CGFloat
    let paused: Bool
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            let track = dark ? Color.white : FocusStyle.night
            let ink = paused ? track : (dark ? FocusStyle.sunlight : FocusStyle.metal)
            let radius = min(15, size.height * 0.054)
            let start = CGPoint(x: size.width * 0.1, y: size.height * 0.35)
            let span = size.width * 0.8
            let rise = size.height * 0.21

            func point(_ t: CGFloat) -> CGPoint {
                CGPoint(x: start.x + span * t, y: start.y - 4 * rise * t * (1 - t))
            }
            func arc(to t: CGFloat) -> Path {
                var line = Path()
                line.move(to: start)
                let control = CGPoint(x: start.x + span * t / 2, y: start.y - 2 * rise * t)
                line.addQuadCurve(to: point(t), control: control)
                return line
            }
            func disc(at center: CGPoint, radius r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }

            context.stroke(arc(to: 1), with: .color(track.opacity(0.42)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
            context.stroke(arc(to: progress), with: .color(ink), lineWidth: 1.6)
            for mark in 0...4 {
                let t = CGFloat(mark) / 4
                context.fill(disc(at: point(t), radius: 2.8), with: .color(t <= progress ? ink : track.opacity(0.55)))
            }

            let center = point(progress)
            let glow = paused ? Color.white : Color.orange
            context.fill(disc(at: center, radius: radius * 4),
                         with: .radialGradient(Gradient(colors: [glow.opacity(0.62), glow.opacity(0)]),
                                               center: center, startRadius: 0, endRadius: radius * 4))
            let orb = disc(at: center, radius: radius)
            context.fill(orb, with: .linearGradient(Gradient(colors: paused ? [.white, .gray] : [.yellow, .orange]),
                                                    startPoint: CGPoint(x: center.x, y: center.y - radius),
                                                    endPoint: CGPoint(x: center.x, y: center.y + radius)))
            context.stroke(orb, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
        }
    }
}

private struct ClockFace: View {
    let remainingFraction: Double

    var body: some View {
        ZStack {
            Circle().strokeBorder(.quaternary, lineWidth: 2)
            Circle().inset(by: 1)
                .trim(from: 0, to: CGFloat(min(1, max(0, remainingFraction))))
                .stroke(FocusStyle.metal, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            ForEach(0..<4) { quarter in
                Capsule().fill(.tertiary).frame(width: 1.5, height: 5)
                    .padding(.top, 7)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .rotationEffect(.degrees(Double(quarter) * 90))
            }
        }
        .allowsHitTesting(false)
    }
}

struct TaskDetailsSheet: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    let taskID: String
    var openFocus: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            List {
                if let task = store.journal.tasks.first(where: { $0.id == taskID }) {
                    if let openFocus {
                        Section {
                            Text(task.title).font(.headline)
                            LabeledContent("Planned", value: task.day ?? "Later")
                            LabeledContent("Status", value: task.done ? "Complete" : "Open")
                            if store.journal.active != nil {
                                Button("Return to current session", action: openFocus)
                            } else if !task.done {
                                Button(task.day == Journal.dayKey(.now) ? "Start focus" : "Move to Today and start") {
                                    let saved = store.change { $0.startPlannedTask(task.id, at: .now) }
                                    if saved, store.journal.active?.taskID == task.id { openFocus() }
                                }
                            }
                        }
                    }
                    let savedSessions = store.journal.savedSessions(for: task)
                    let pickup = store.journal.pickup(for: task, from: savedSessions)
                    if pickup != task.title && pickup != task.note && !task.steps.contains(where: { !$0.done && $0.text == pickup }) {
                        Section("Where to pick up") { Text(pickup) }
                    }
                    if !task.steps.isEmpty {
                        Section("Checklist") {
                            ForEach(task.steps.indices, id: \.self) { index in
                                let step = task.steps[index]
                                Button { store.change { $0.toggleStep(taskID: task.id, index: index) } } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Image(systemName: step.done ? "checkmark.square.fill" : "square")
                                            .accessibilityHidden(true)
                                        Text(step.text).strikethrough(step.done)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .foregroundStyle(step.done ? Color.secondary : Color.primary)
                                    .frame(minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityValue(step.done ? "Complete" : "Open")
                            }
                        }
                    }
                    if let due = task.dueDay { LabeledContent("Due", value: due) }
                    if let note = task.note { Section("Note") { Text(note) } }
                    if let link = task.link, let url = URL(string: link), let scheme = url.scheme?.lowercased(),
                       ["https", "http"].contains(scheme), let host = url.host { Link(host, destination: url) }
                    if !savedSessions.isEmpty {
                        Section {
                            NavigationLink {
                                TaskSessionHistory(taskID: task.id, openFocus: {
                                    dismiss()
                                    openFocus?()
                                })
                            } label: {
                                MetadataRow(value: durationLabel(savedSessions.reduce(0) { $0 + $1.seconds })) {
                                    Text("Previous sessions")
                                }
                            }
                            .accessibilityIdentifier("task.previousSessions")
                        }
                    }
                }
            }
            .navigationTitle("Task details").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct TaskSessionHistory: View {
    @EnvironmentObject private var store: JournalStore
    let taskID: String
    let openFocus: () -> Void

    var body: some View {
        List {
            if let task = store.journal.tasks.first(where: { $0.id == taskID }) {
                let entries = store.journal.savedSessions(for: task).sorted {
                    $0.startedAt == $1.startedAt ? $0.id < $1.id : $0.startedAt > $1.startedAt
                }
                ForEach(entries) { entry in
                    SessionHistoryLink(entry: entry, showsNote: true, openFocus: openFocus)
                }
            }
        }
        .navigationTitle("Previous sessions")
    }
}

/// A pickup note belongs to the active block, including after its window is destroyed.
@propertyWrapper
struct SessionNoteDraft: DynamicProperty {
    @AppStorage private var saved: String?
    @SceneStorage private var previousSceneDraft: String

    init(sessionID: String) {
        _saved = AppStorage(Self.key(sessionID))
        _previousSceneDraft = SceneStorage(wrappedValue: "", "review-note-" + sessionID)
    }

    var wrappedValue: String {
        get { saved ?? previousSceneDraft }
        nonmutating set { saved = newValue }
    }

    var projectedValue: Binding<String> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }

    private static func key(_ id: String) -> String { "deep.reviewDraft." + id }

    func preservePreviousDraft() {
        guard !previousSceneDraft.isEmpty else { return }
        if saved == nil { saved = previousSceneDraft }
        previousSceneDraft = ""
    }

    static func discard(sessionID: String) {
        UserDefaults.standard.removeObject(forKey: key(sessionID))
    }
}

private struct SwitchTaskView: View {
    @EnvironmentObject private var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @SessionNoteDraft private var note: String

    init(sessionID: String) {
        _note = SessionNoteDraft(sessionID: sessionID)
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                Form {
                    Section("Where should I pick up?") {
                        TextField("Optional note", text: $note, axis: .vertical).lineLimit(2...5)
                    }
                    if let active = store.journal.active, active.endDate(at: timeline.date) != nil {
                        Button("Review completed session") { dismiss() }
                    } else {
                        Section("Switch to") {
                            ForEach(store.journal.openTasks(on: Journal.dayKey(timeline.date)).filter { $0.id != store.journal.active?.taskID }) { task in
                                Button {
                                    if store.change({ $0.switchTask(to: task.id, note: note, at: .now) }) { dismiss() }
                                } label: {
                                    MetadataRow(value: "\(task.minutes) min") { Text(task.title) }
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Switch task").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onAppear { _note.preservePreviousDraft() }
    }
}

private struct ReviewSession: View {
    @EnvironmentObject private var blocking: AppBlocking
    @EnvironmentObject private var store: JournalStore
    let focus: ActiveFocus
    @Binding var tab: AppTab
    @SessionNoteDraft private var note: String
    @FocusState private var writingNote: Bool
    @State private var mood: Int?
    @State private var wantsPickupReminder = false
    @State private var firstTomorrow = false
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pickupDate: Date = {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }()
    @State private var requestingReminder = false

    init(focus: ActiveFocus, tab: Binding<AppTab>) {
        self.focus = focus
        _tab = tab
        _note = SessionNoteDraft(sessionID: focus.id)
    }

    var body: some View {
        let task = store.journal.tasks.first { $0.id == focus.taskID }
        let remaining = task?.steps.filter { !$0.done }.count ?? 0
        Form {
            Section {
                achievement
                if let minutes = blocking.minutes(for: focus.id) {
                    LabeledContent("Off-task time", value: offTaskLabel(minutes))
                }
                if focus.canExtend {
                    Button("Keep going for 5 minutes") {
                        store.change { journal in
                            if journal.active == focus { journal.active?.extendFiveMinutes(at: .now) }
                        }
                    }
                }
            }
            Section {
                if remaining > 0 { Text(remaining == 1 ? "1 step remaining" : "\(remaining) steps remaining").foregroundStyle(FocusStyle.supportingText) }
                TextField("Where to pick up next", text: $note,
                          prompt: Text("Where to pick up next").foregroundColor(FocusStyle.supportingText), axis: .vertical)
                    .lineLimit(1...6)
                    .focused($writingNote)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { writingNote = true })
                    .accessibilityIdentifier("review.nextStep")
                MoodPicker(rating: $mood)
                Toggle("Make this first tomorrow", isOn: $firstTomorrow)
                    .accessibilityIdentifier("review.firstTomorrow")
                    .accessibilityHint("Save to move this task to the top of tomorrow’s plan")
                Toggle("Remind me to continue", isOn: $wantsPickupReminder)
                    .accessibilityIdentifier("review.pickupReminder")
                if wantsPickupReminder {
                    DatePicker("When", selection: $pickupDate, in: Date.now...,
                               displayedComponents: [.date, .hourAndMinute])
                        .accessibilityIdentifier("review.pickupDate")
                }
            }
            Section {
                if firstTomorrow {
                    Button("Save for tomorrow") { save(markDone: false) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .listRowBackground(Color.clear)
                } else {
                    Button("Finish task") { save(markDone: true) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .listRowBackground(Color.clear)
                        .accessibilityHint("Saves this session and marks the task complete")
                }
            }
        }
        .disabled(requestingReminder)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(markDone: false) }
                    .accessibilityLabel("Save for next time")
                    .accessibilityHint("Saves the session and keeps the task open")
                    .disabled(requestingReminder)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { writingNote = false }
                    .accessibilityLabel("Done editing note")
            }
        }
        .onAppear {
            _note.preservePreviousDraft()
            withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.24)) { arrived = true }
        }
        .sensoryFeedback(.success, trigger: arrived) { _, value in value }
    }

    private var achievement: some View {
        let entry = focus.entry(at: .now, note: "")
        let reached = entry.seconds >= focus.targetSeconds
        let sky: CGFloat = typeSize.isAccessibilitySize ? 24 : 58
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .scaleEffect(arrived || reduceMotion ? 1 : 0.4)
                    .accessibilityHidden(true)
                Text(reached ? "Target reached" : "Session complete")
            }.font(.subheadline.weight(.medium)).foregroundStyle(FocusStyle.sunlight)
            Text(durationLabel(entry.seconds))
                .font(.system(.largeTitle, design: .serif, weight: .medium)).monospacedDigit()
            Text(focus.title).font(.headline).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.top, sky).padding(.bottom, 16)
        .background { RidgeBackdrop(date: entry.endedAt, sky: sky) }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
    }

    private func save(markDone: Bool) {
        guard !requestingReminder else { return }
        func commit(pickupAt: Date? = nil) -> Bool {
            guard store.journal.active?.id == focus.id,
                  store.change({ $0.save(sessionID: focus.id, note: note, markDone: markDone, pickupAt: pickupAt, mood: mood, firstTomorrow: firstTomorrow, at: .now) }),
                  store.journal.active == nil else { return false }
            tab = .today
            return true
        }
        guard wantsPickupReminder && !markDone else { _ = commit(); return }
        guard pickupDate > Date() else {
            store.message = "Choose a future time, or turn off the pickup reminder to save without one."
            return
        }
        writingNote = false
        requestingReminder = true
        Task { @MainActor in
            defer { requestingReminder = false }
            do {
                let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                let future = pickupDate > Date()
                if commit(pickupAt: allowed && future ? pickupDate : nil) {
                    if !allowed { store.message = "Your session is saved. To receive pickup reminders, allow notifications for Deep in Settings." }
                    else if !future { store.message = "Your session is saved. The time you chose for its reminder has passed." }
                }
            } catch {
                if commit() { store.message = "Your session is saved. iOS couldn’t enable its pickup reminder." }
            }
        }
    }
}
