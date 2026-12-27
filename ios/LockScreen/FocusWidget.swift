import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private struct ActivityTime: View {
    let state: FocusActivity.ContentState
    let stale: Bool

    var body: some View {
        if stale {
            Text("Done")
        } else if let end = state.deadline {
            // A system-rendered countdown continues while the app is suspended.
            let start = end.addingTimeInterval(-Double(max(1, state.seconds)))
            Text(timerInterval: start...end, countsDown: true)
        } else {
            let format: Duration.TimeFormatStyle.Pattern = state.seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
            Text(Duration.seconds(state.seconds).formatted(.time(pattern: format)))
        }
    }
}

@main
struct DeepWidgets: WidgetBundle {
    var body: some Widget {
        // The first two read a snapshot from an App Group, which Deep Personal doesn't have.
        #if !DEEP_PERSONAL
        PickupHomeWidget()
        FocusTimerWidget()
        #endif
        StartFocusWidget()
        FocusWidget()
        #if compiler(>=6.0)
        if #available(iOS 18.0, *) { StartFocusControl() }
        #endif
    }
}

#if compiler(>=6.0)
/// Control Center, the Lock Screen's corner buttons and the Action button.
@available(iOS 18.0, *)
struct StartFocusControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "deep.start-focus") {
            ControlWidgetButton(action: StartFocusIntent()) {
                Label("Start Focus", systemImage: "sun.horizon.fill")
            }
        }
        .displayName("Start Focus")
        .description("Start your next task in Deep.")
    }
}
#endif

/// Pause, resume and extend without opening Deep. iOS unlocks the iPhone first.
private struct ActivityActions: View {
    let session: String
    let state: FocusActivity.ContentState

    // Matches ActiveFocus.canExtend: a session can last up to 12 hours.
    private var canExtend: Bool { (state.targetSeconds ?? state.seconds) <= 12 * 3600 - 300 }

    var body: some View {
        HStack(spacing: 10) {
            if state.deadline == nil {
                Button(intent: ActivityButtonIntent(.resume, session: session)) { label("Resume", symbol: "play.fill") }
                    .foregroundStyle(FocusDisplay.sky)
                    .background(FocusDisplay.sun, in: Capsule())
            } else {
                Button(intent: ActivityButtonIntent(.pause, session: session)) { label("Pause", symbol: "pause.fill") }
                    .background(.white.opacity(0.18), in: Capsule())
            }
            if canExtend {
                Button(intent: ActivityButtonIntent(.extend, session: session)) { label("5 min", symbol: "plus") }
                    .background(.white.opacity(0.18), in: Capsule())
                    .accessibilityLabel("Add 5 minutes")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func label(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Capsule())
    }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        #if compiler(>=6.0)
        if #available(iOS 18.0, *) {
            return activity.supplementalActivityFamilies([.small, .medium])
        }
        #endif
        return activity
    }

    private var activity: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivity.self) { context in
            let state = displayState(context)
            // At the bell the next step is Review, which opens Deep.
            let actions = context.isStale ? nil : AnyView(ActivityActions(session: context.attributes.sessionID, state: context.state))
            Group {
                #if compiler(>=6.0)
                if #available(iOS 18.0, *) {
                    AdaptiveActivity(state: state, actions: actions)
                } else {
                    PhoneActivity(state: state, actions: actions)
                }
                #else
                PhoneActivity(state: state, actions: actions)
                #endif
            }
            .widgetURL(FocusActivity.openFocus)
        } dynamicIsland: { context in
            let paused = context.state.deadline == nil
            let icon = context.isStale ? "checkmark.circle.fill" : (paused ? "pause.fill" : "timer")
            let status: LocalizedStringKey = context.isStale ? "Ready to save" : (paused ? "Paused" : "In focus")
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(status, systemImage: icon).lineLimit(1).minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityTime(state: context.state, stale: context.isStale)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale { ActivityActions(session: context.attributes.sessionID, state: context.state).padding(.top, 6) }
                }
            } compactLeading: {
                Image(systemName: icon).accessibilityLabel(Text(status))
            } compactTrailing: {
                ActivityTime(state: context.state, stale: context.isStale)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth: 60)
            } minimal: {
                Image(systemName: icon).accessibilityLabel(Text(status))
            }
            .widgetURL(FocusActivity.openFocus)
        }
    }

    private func displayState(_ context: ActivityViewContext<FocusActivity>) -> PickupWidgetState {
        // Ignore titles carried by activities created before the privacy update.
        let title = ""
        let state = context.state
        if context.isStale { return .review(title: title) }
        if let end = state.deadline {
            return .running(title: title, until: end, targetSeconds: state.targetSeconds ?? state.seconds)
        }
        return .paused(title: title, seconds: state.seconds, targetSeconds: state.targetSeconds)
    }
}

#if compiler(>=6.0)
@available(iOS 18.0, *)
private struct AdaptiveActivity: View {
    @Environment(\.activityFamily) private var family
    let state: PickupWidgetState
    let actions: AnyView?

    var body: some View {
        if family == .small {
            // Displayed by watchOS in the paired Apple Watch's Smart Stack.
            FocusDisplay(state: state, layout: .compact)
        } else {
            PhoneActivity(state: state, actions: actions)
        }
    }
}

#endif

private struct PhoneActivity: View {
    @Environment(\.isActivityFullscreen) private var fullScreen
    @Environment(\.dynamicTypeSize) private var typeSize
    let state: PickupWidgetState
    let actions: AnyView?

    // StandBy is for glancing. The largest text sizes need the whole height,
    // which iOS caps at 160 points.
    private var showsActions: Bool { !fullScreen && !typeSize.isAccessibilitySize }

    var body: some View {
        FocusDisplay(state: state, layout: fullScreen ? .fullScreen : .lockScreen,
                     actions: showsActions ? actions : nil)
            .activityBackgroundTint(FocusDisplay.sky)
            .activitySystemActionForegroundColor(.white)
    }
}

private struct StartFocusProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }

    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

private struct StartFocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "deep.start-focus.widget", provider: StartFocusProvider()) { _ in
            StartFocusWidgetView().widgetURL(FocusActivity.startFocus)
        }
        .configurationDisplayName("Start Focus")
        .description("Start your next task, or return to the session you have open.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct StartFocusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "sun.horizon.fill").font(.title2).widgetAccentable()
            }
            .accessibilityElement()
            .accessibilityLabel("Start Focus")
            .containerBackground(.clear, for: .widget)
        } else {
            StartFocusTile()
                .foregroundStyle(showsBackground ? Color.white : Color.primary)
                .containerBackground(for: .widget) { DisplayRidge() }
        }
    }
}

private struct PickupEntry: TimelineEntry {
    let date: Date
    let state: PickupWidgetState
}

private struct PickupProvider: TimelineProvider {
    var timerOnly = false

    func placeholder(in context: Context) -> PickupEntry {
        if timerOnly {
            let now = Date()
            return PickupEntry(date: now, state: .running(title: "Review field notes",
                                                         until: now.addingTimeInterval(1065), targetSeconds: 1500))
        }
        return PickupEntry(date: .now, state: .ready(entryID: "", title: "", note: nil))
    }

    func getSnapshot(in context: Context, completion: @escaping (PickupEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries(reading: reading(in: context)).first!)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PickupEntry>) -> Void) {
        let snapshot = reading(in: context)
        let policy: TimelineReloadPolicy = snapshot?.awaitingUnlock == true
            ? .after(Date().addingTimeInterval(900)) : .never
        completion(Timeline(entries: entries(reading: snapshot), policy: policy))
    }

    private func reading(in context: Context) -> WidgetSnapshotStore.Reading? {
        PickupWidgetFile.store?.read(includeDetails: context.family != .accessoryRectangular)
    }

    private func entries(reading: WidgetSnapshotStore.Reading?) -> [PickupEntry] {
        let now = Date()
        let state = reading?.state ?? .empty
        // Keep the pickup note and its resume link out of the timer timeline.
        if timerOnly, case .ready = state { return [PickupEntry(date: now, state: .empty)] }
        return state.timeline(at: now).map { PickupEntry(date: $0.0, state: $0.1) }
    }
}

private struct FocusTimerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PickupWidgetState.timerKind, provider: PickupProvider(timerOnly: true)) { entry in
            TimerWidgetContent(state: entry.state)
                // Opening an old or locked timer must never start another task.
                .widgetURL(FocusActivity.openFocus)
        }
        .configurationDisplayName("Focus timer")
        .description("Follow your session on the Lock Screen, Home Screen or in StandBy.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

private struct TimerWidgetContent: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let state: PickupWidgetState

    var body: some View {
        if family == .accessoryRectangular {
            FocusDisplay(state: state, layout: .compact)
                .containerBackground(.clear, for: .widget)
        } else {
            FocusDisplay(state: state, layout: .tile, allowsHomeTitle: showsBackground)
                .foregroundStyle(showsBackground ? Color.white : Color.primary)
                .containerBackground(for: .widget) { DisplayRidge() }
        }
    }
}

private struct PickupHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PickupWidgetState.kind, provider: PickupProvider()) { entry in
            PickupWidgetView(state: entry.state)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.state.url)
        }
        .configurationDisplayName("Pick up where you left off")
        .description("Continue your last unfinished task or return to your current session.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PickupWidgetView: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.redactionReasons) private var redaction
    let state: PickupWidgetState

    var body: some View {
        switch state {
        case .empty:
            content("Deep", fallback: Text("Ready to focus"), action: "Open Deep", icon: "arrow.up.right")
        case let .ready(_, title, _):
            content("Pick up next", title: title, fallback: Text("Last unfinished task"),
                    action: "Continue", icon: "play.fill")
        case let .running(title, deadline, _):
            content("In focus", title: title, fallback: Text("Ends \(deadline, style: .time)"),
                    action: "Return to timer", icon: "timer")
        case let .paused(title, _, _):
            content("Paused", title: title, fallback: Text("Focus session"),
                    action: "Return to timer", icon: "pause.fill")
        case let .review(title):
            content("Session complete", title: title, fallback: Text("Ready to save"),
                    action: "Review session", icon: "checkmark")
        }
    }

    private func content(_ status: LocalizedStringKey, title: String = "", fallback: Text,
                         action: LocalizedStringKey, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            Group {
                if !title.isEmpty, showsBackground, !redaction.contains(.privacy) {
                    Text(title).privacySensitive()
                } else {
                    fallback
                }
            }.font(.headline).lineLimit(2).minimumScaleFactor(0.75)
            Spacer(minLength: 2)
            Label(action, systemImage: icon).font(.caption.weight(.semibold))
                .foregroundStyle(.tint).widgetAccentable().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
