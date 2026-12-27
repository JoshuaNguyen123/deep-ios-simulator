import SwiftUI
import WidgetKit

/// The system owns the countdown. Both the Live Activity and the pinned timer
/// render the same deadline and keep a paused interval fixed across launches.
struct FocusDisplay: View {
    enum Layout { case lockScreen, fullScreen, tile, compact }

    let state: PickupWidgetState
    let layout: Layout
    // A still preview freezes both the timer and the progress track at one instant.
    var snapshotDate: Date? = nil
    // Only a Home Screen tile can ask for a title. A redacted, backgroundless
    // or compact presentation must not reuse a Home Screen title.
    var allowsHomeTitle = false
    // Buttons for the Lock Screen. This file is also compiled into the test
    // bundle, which has no intents, so the widget extension passes them in.
    var actions: AnyView? = nil
    @Environment(\.redactionReasons) private var redaction

    static let sky = Color(red: 0.105, green: 0.108, blue: 0.10)
    static let sun = Color(red: 1, green: 0.79, blue: 0.53)

    private var task: String? {
        guard layout == .tile, allowsHomeTitle, !redaction.contains(.privacy) else { return nil }
        switch state {
        case let .running(title, _, _), let .paused(title, _, _), let .review(title): return title.isEmpty ? nil : title
        case .ready, .empty: return nil
        }
    }

    private var symbol: String {
        switch state {
        case .running: return "sun.horizon.fill"
        case .paused: return "pause.fill"
        case .review: return "checkmark.circle.fill"
        case .ready, .empty: return "mountain.2.fill"
        }
    }

    private var status: LocalizedStringKey {
        switch state {
        case .running: return "In focus"
        case .paused: return "Paused"
        case .review: return "Ready to save"
        case .ready, .empty: return "Deep"
        }
    }

    private var interval: ClosedRange<Date>? {
        guard case let .running(_, deadline, target) = state else { return nil }
        return deadline.addingTimeInterval(-Double(max(1, target ?? 43200)))...deadline
    }

    @ViewBuilder private var readout: some View {
        if let interval {
            Text(timerInterval: interval, pauseTime: snapshotDate, countsDown: true)
        } else if case let .paused(_, seconds, _) = state, let seconds {
            let format: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
            Text(Duration.seconds(seconds).formatted(.time(pattern: format)))
        } else if case .paused = state {
            Text("Paused")
        } else if case .review = state {
            Text("Done")
        } else {
            Text("Ready")
        }
    }

    private func fixedProgress(_ fraction: Double) -> some View {
        GeometryReader { track in
            Capsule().fill(.primary.opacity(0.18))
                .overlay(alignment: .leading) {
                    Capsule().fill(Self.sun)
                        .frame(width: track.size.width * CGFloat(min(1, max(0, fraction))))
                }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var progress: some View {
        if case let .running(_, end, target?) = state, let interval {
            if let snapshotDate {
                fixedProgress(1 - end.timeIntervalSince(snapshotDate) / Double(max(1, target)))
            } else {
                ProgressView(timerInterval: interval, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear).tint(Self.sun).accessibilityHidden(true)
            }
        } else if case let .paused(_, seconds?, target?) = state, target > 0 {
            fixedProgress(1 - Double(seconds) / Double(target))
        } else if case .review = state {
            fixedProgress(1)
        }
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(status).lineLimit(1).minimumScaleFactor(0.75)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(Self.sun).widgetAccentable()
    }

    @ViewBuilder private var title: some View {
        if let task {
            Text(task).privacySensitive()
        } else {
            switch state {
            case let .running(_, deadline, _): Text("Ends \(deadline, style: .time)")
            case .paused: Text(actions == nil ? "Open Deep to resume" : "Ready when you are")
            case .review: Text("Session complete")
            case .ready, .empty: Text("Open Deep to focus")
            }
        }
    }

    var body: some View {
        switch layout {
        case .compact:
            // Smart Stack and rectangular Lock Screen accessories have very little height.
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.caption.weight(.bold))
                        .foregroundStyle(Self.sun).widgetAccentable().accessibilityLabel(Text(status))
                    readout.font(.system(.title3, design: .rounded, weight: .semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                }
                title.font(.caption).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        case .tile:
            VStack(alignment: .leading, spacing: 5) {
                heading
                readout.font(.system(size: 44, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
                title.font(.subheadline.weight(.medium)).lineLimit(2).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                progress
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        case .lockScreen, .fullScreen:
            let full = layout == .fullScreen
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            heading
                            title.font(.headline)
                                .lineLimit(actions == nil ? 2 : 1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        readout.font(.system(size: full ? 46 : 38, weight: .medium, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.42)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: full ? 160 : 135, alignment: .trailing)
                    }
                    progress
                }
                .accessibilityElement(children: .combine)
                actions
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, actions == nil ? 16 : 13)
            .background { DisplayRidge() }
        }
    }
}

/// The Start Focus widget. It shows nothing from the journal, so it needs no
/// App Group and works in every build of Deep.
struct StartFocusTile: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: "sun.horizon.fill").font(.title2.weight(.semibold))
                .foregroundStyle(FocusDisplay.sun).widgetAccentable().accessibilityHidden(true)
            Spacer(minLength: 4)
            Text("Start Focus").font(.headline).lineLimit(1).minimumScaleFactor(0.75)
            Text("Your next task").font(.caption).opacity(0.8).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A small vector landscape avoids decoding the full photo in the extension.
/// WidgetKit removes it from the small widget when displayed in StandBy.
struct DisplayRidge: View {
    var body: some View {
        ZStack {
            FocusDisplay.sky
            Canvas { context, size in
                func ridge(_ points: [CGPoint], _ color: Color) {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for point in points {
                        path.addLine(to: CGPoint(x: size.width * point.x, y: size.height * point.y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(color))
                }
                ridge([.init(x: 0, y: 0.80), .init(x: 0.27, y: 0.59), .init(x: 0.46, y: 0.72),
                       .init(x: 0.72, y: 0.42), .init(x: 0.75, y: 0.46), .init(x: 0.79, y: 0.43),
                       .init(x: 1, y: 0.64)], Color(red: 0.83, green: 0.80, blue: 0.72).opacity(0.16))
                ridge([.init(x: 0, y: 0.44), .init(x: 0.13, y: 0.62), .init(x: 0.19, y: 0.59),
                       .init(x: 0.44, y: 0.82), .init(x: 0.53, y: 0.78), .init(x: 0.69, y: 0.85),
                       .init(x: 1, y: 0.55)], Color.black.opacity(0.33))
            }
        }
        .accessibilityHidden(true)
    }
}
