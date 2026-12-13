import ActivityKit
import SwiftUI
import WidgetKit

private struct ActivityTime: View {
    let state: FocusActivity.ContentState
    let stale: Bool

    var body: some View {
        if stale {
            Text("0:00")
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
        PickupHomeWidget()
        FocusTimerWidget()
        FocusWidget()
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
            Group {
                #if compiler(>=6.0)
                if #available(iOS 18.0, *) {
                    AdaptiveActivity(state: state)
                } else {
                    PhoneActivity(state: state)
                }
                #else
                PhoneActivity(state: state)
                #endif
            }
            .widgetURL(FocusActivity.openFocus)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "timer") }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityTime(state: context.state, stale: context.isStale).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) { Text(context.attributes.title).lineLimit(2).privacySensitive() }
            } compactLeading: {
                Image(systemName: context.state.deadline == nil ? "pause.fill" : "timer")
            } compactTrailing: {
                ActivityTime(state: context.state, stale: context.isStale)
                    .monospacedDigit().frame(maxWidth: 60)
            } minimal: {
                Image(systemName: "timer")
            }
            .widgetURL(FocusActivity.openFocus)
        }
    }

    private func displayState(_ context: ActivityViewContext<FocusActivity>) -> PickupWidgetState {
        let title = context.attributes.title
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

    var body: some View {
        if family == .small {
            // Displayed by watchOS in the paired Apple Watch's Smart Stack.
            FocusDisplay(state: state, layout: .compact)
        } else {
            PhoneActivity(state: state)
        }
    }
}

#endif

private struct PhoneActivity: View {
    @Environment(\.isActivityFullscreen) private var fullScreen
    let state: PickupWidgetState

    var body: some View {
        FocusDisplay(state: state, layout: fullScreen ? .fullScreen : .lockScreen)
            .activityBackgroundTint(FocusDisplay.sky)
            .activitySystemActionForegroundColor(.white)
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
        return PickupEntry(date: .now, state: .ready(entryID: "", title: "Revise the introduction", note: "Compare the two sources."))
    }

    func getSnapshot(in context: Context, completion: @escaping (PickupEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries().first!)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PickupEntry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .never))
    }

    private func entries() -> [PickupEntry] {
        let now = Date()
        let state = PickupWidgetFile.read() ?? .empty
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
            FocusDisplay(state: state, layout: .tile)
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
    @Environment(\.widgetFamily) private var family
    let state: PickupWidgetState

    var body: some View {
        switch state {
        case .empty:
            content("Deep", title: "Ready to focus", note: nil, action: "Open Deep", icon: "arrow.up.right")
        case let .ready(_, title, note):
            content("Pick up next", title: title, note: note, action: "Continue", icon: "play.fill")
        case let .running(title, _, _):
            content("In focus", title: title, note: nil, action: "Return to timer", icon: "timer")
        case let .paused(title, _, _):
            content("Paused", title: title, note: nil, action: "Return to timer", icon: "pause.fill")
        case let .review(title):
            content("Session complete", title: title, note: nil, action: "Review session", icon: "checkmark")
        }
    }

    private func content(_ status: LocalizedStringKey, title: String, note: String?, action: LocalizedStringKey,
                         icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(status).font(.caption).foregroundStyle(.secondary)
            Text(title).font(.headline).lineLimit(2).privacySensitive()
            if let note, !note.isEmpty {
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(family == .systemSmall ? 2 : 3).privacySensitive()
            }
            Spacer(minLength: 2)
            Label(action, systemImage: icon).font(.caption.weight(.semibold))
                .foregroundStyle(.tint).widgetAccentable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
