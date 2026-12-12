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
            Text(Duration.seconds(state.seconds).formatted(.time(pattern: .minuteSecond)))
        }
    }
}

@main
struct DeepWidgets: WidgetBundle {
    var body: some Widget {
        PickupHomeWidget()
        FocusWidget()
    }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivity.self) { context in
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    activityLabel(context)
                    Spacer(minLength: 8)
                    activityClock(context).fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    activityLabel(context)
                    activityClock(context)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 14)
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

    private func activityLabel(_ context: ActivityViewContext<FocusActivity>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(context.isStale ? "Ready to save" : (context.state.deadline == nil ? "Paused" : "Focus"))
                .font(.caption).foregroundStyle(.secondary)
            Text(context.attributes.title).font(.headline).lineLimit(2).privacySensitive()
        }
    }

    private func activityClock(_ context: ActivityViewContext<FocusActivity>) -> some View {
        let pattern: Duration.TimeFormatStyle.Pattern = context.state.seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Text(Duration.seconds(context.state.seconds).formatted(.time(pattern: pattern)))
            .hidden()
            .overlay(alignment: .trailing) {
                ActivityTime(state: context.state, stale: context.isStale).multilineTextAlignment(.trailing)
            }
            .font(.title2.weight(.medium)).monospacedDigit()
    }
}

private struct PickupEntry: TimelineEntry {
    let date: Date
    let state: PickupWidgetState
}

private struct PickupProvider: TimelineProvider {
    func placeholder(in context: Context) -> PickupEntry {
        PickupEntry(date: .now, state: .ready(entryID: "", title: "Revise the introduction", note: "Compare the two sources."))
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
        if case let .running(title, deadline) = state {
            let review = PickupEntry(date: max(now, deadline), state: .review(title: title))
            if deadline <= now { return [review] }
            return [PickupEntry(date: now, state: state), review]
        }
        return [PickupEntry(date: now, state: state)]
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
        case let .running(title, _):
            content("In focus", title: title, note: nil, action: "Return to timer", icon: "timer")
        case let .paused(title):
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
