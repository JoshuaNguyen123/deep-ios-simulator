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
