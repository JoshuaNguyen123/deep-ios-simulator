import SwiftUI

extension DayPart {
    var greeting: String {
        switch self {
        case .morning: return "Good morning"
        case .afternoon: return "Good afternoon"
        case .evening: return "Good evening"
        case .night: return "Welcome back"
        }
    }
}

struct DailyReadingLabel: View {
    @Environment(\.deepTheme) private var theme
    let reading: DailyFocus.Reading

    private var summary: String {
        switch reading {
        case let .pauses(part):
            return "\(part.title) had the fewest pauses per hour over the last 30 days."
        case let .length(band):
            return "Your steadiest sessions in the last 30 days lasted \(band.title.lowercased())."
        case let .yesterday(seconds, subject):
            return "Yesterday you spent " + durationLabel(seconds) + (subject.map { " on \($0)." } ?? " in focus.")
        case let .week(seconds, days):
            let count = days == 1 ? "1 day" : "\(days) days"
            return "\(durationLabel(seconds)) of focus across \(count) in the last week."
        case let .last(seconds, subject):
            return "Last session · " + durationLabel(seconds) + (subject.map { " on \($0)" } ?? "")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("My growth", systemImage: "leaf.fill").font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.ink)
            Text(summary).font(.body).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 5)
    }
}

struct FocusGrowthView: View {
    @EnvironmentObject private var store: JournalStore
    @State private var report: FocusGrowth?

    private struct Key: Equatable {
        let entries: [FocusEntry]
        let day: Date
        let calendar: Calendar
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let calendar = Calendar.current
            let key = Key(entries: store.journal.sessions, day: calendar.startOfDay(for: timeline.date), calendar: calendar)
            Group {
                if let report {
                    GrowthRecord(report: report)
                } else {
                    ProgressView("Loading growth")
                }
            }
            .task(id: key) {
                let now = timeline.date
                let next = await Task.detached(priority: .userInitiated) {
                    FocusGrowth(entries: key.entries, now: now, calendar: key.calendar)
                }.value
                if !Task.isCancelled { report = next }
            }
        }
        .navigationTitle("My growth")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct GrowthRecord: View {
    @Environment(\.deepTheme) private var theme
    let report: FocusGrowth
    @State private var selectedID: String?
    @State private var page: Int?
    private let capacity = 48

    private var last: Int { max(0, report.petals.count - 1) / capacity }
    private var current: Int { min(page ?? last, last) }
    private var visible: ArraySlice<FocusGrowth.Petal> {
        report.petals.dropFirst(current * capacity).prefix(capacity)
    }

    var body: some View {
        List {
            Section {
                artwork
            } footer: {
                Text("Each saved session adds a petal. Four petals make a flower.")
            }
            Section("Character stats") {
                CharacterStats(traits: report.traits)
            }
            Section {
                if report.subjects.isEmpty {
                    Text("Try “Practice scales #Guitar 15m” to start tracking time on Guitar.")
                }
                ForEach(report.subjects) { subject in
                    Button {
                        if selectedID == subject.id {
                            selectedID = nil
                            page = nil
                        } else {
                            selectedID = subject.id
                            if let index = report.petals.lastIndex(where: { $0.subjectID == subject.id }) {
                                page = index / capacity
                            }
                        }
                    } label: {
                        SubjectProgress(subject: subject, selected: selectedID == subject.id)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedID == subject.id ? .isSelected : [])
                    .accessibilityHint("Fills only this subject’s petals. Activate again to show all.")
                    .accessibilityIdentifier("growth.subject." + subject.id)
                }
            } header: {
                Text("Subject levels")
            } footer: {
                Text("Five hours of focus adds a level. Use #Study or your own subject when adding a task.")
            }
            Section {
                ForEach(report.badges) { badge in
                    ChallengeRow(badge: badge)
                }
            } header: {
                let earned = report.badges.filter(\.earned).count
                Text("Challenges · \(earned) of \(report.badges.count) earned")
            }
        }
        .listStyle(.insetGrouped)
    }

    private var pageSummary: String {
        report.breakdown(for: visible).map { row in
            let count = row.count == 1 ? "1 session" : "\(row.count) sessions"
            return "\(row.name), \(count)"
        }.joined(separator: ". ")
    }

    private var artwork: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(durationLabel(report.seconds)).font(.system(.largeTitle, design: .serif, weight: .medium))
                .accessibilityIdentifier("growth.total")
            let days = report.activeDays == 1 ? "1 focus day" : "\(report.activeDays) focus days"
            Text("All time · \(days)").font(.subheadline).foregroundStyle(FocusStyle.mist)
            FocusFlowers(petals: visible, selected: selectedID)
            if !visible.isEmpty {
                Text(pageSummary)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("growth.breakdown")
            }
            if last > 0 {
                HStack {
                    Button { page = current - 1 } label: {
                        Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                    }.disabled(current == 0).accessibilityLabel("Earlier sessions")
                    Spacer()
                    Text("\(visible.startIndex + 1)–\(visible.endIndex) of \(report.petals.count)")
                        .font(.subheadline.monospacedDigit()).multilineTextAlignment(.center)
                    Spacer()
                    Button { page = current + 1 } label: {
                        Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                    }.disabled(current == last).accessibilityLabel("Later sessions")
                }
                .buttonStyle(.borderless).tint(theme.highlight)
            } else {
                Text(report.petals.count == 1 ? "1 session" : "\(report.petals.count) sessions")
                    .font(.subheadline).foregroundStyle(FocusStyle.mist)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 10)
        .listRowBackground(FocusStyle.night)
    }
}

// A stable color per subject in order of first practice. Untagged sessions
// get a neutral petal and never compete with named subjects for a level.
private func petalColor(_ index: Int?) -> Color {
    let palette = [Color(red: 0.60, green: 0.79, blue: 0.67), FocusStyle.sunlight,
                   Color(red: 0.67, green: 0.74, blue: 0.91), Color(red: 0.91, green: 0.55, blue: 0.43),
                   Color(red: 0.74, green: 0.65, blue: 0.83), Color(red: 0.50, green: 0.76, blue: 0.77)]
    return index.map { palette[$0 % palette.count] } ?? FocusStyle.mist
}

private struct FocusFlowers: View {
    let petals: ArraySlice<FocusGrowth.Petal>
    let selected: String?

    var body: some View {
        Canvas { context, size in
            let side = size.width / 6
            for index in 0..<48 {
                let flower = index / 4
                let center = CGPoint(x: (CGFloat(flower % 6) + 0.5) * side,
                                     y: (CGFloat(flower / 6) + 0.5) * side)
                var tile = context
                tile.translateBy(x: center.x, y: center.y)
                tile.rotate(by: .degrees(90 * Double(index % 4)))
                let edge = side * 0.46
                let gap = side * 0.025
                var path = Path()
                path.move(to: CGPoint(x: gap, y: gap))
                path.addQuadCurve(to: CGPoint(x: edge, y: edge), control: CGPoint(x: edge, y: gap))
                path.addQuadCurve(to: CGPoint(x: gap, y: gap), control: CGPoint(x: gap, y: edge))
                if index < petals.count {
                    let petal = petals[petals.startIndex + index]
                    let active = selected == nil || selected == petal.subjectID
                    if active {
                        tile.fill(path, with: .color(petalColor(petal.colorIndex)))
                    } else {
                        tile.stroke(path, with: .color(.white.opacity(0.6)), lineWidth: 1)
                    }
                } else {
                    tile.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 1)
                }
            }
        }
        .aspectRatio(3, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct SubjectProgress: View {
    @Environment(\.deepTheme) private var theme
    let subject: FocusGrowth.Subject
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            MetadataRow(value: "Level \(subject.level)") {
                HStack(spacing: 8) {
                    Circle().fill(petalColor(subject.colorIndex))
                        .overlay(Circle().stroke(Color.primary.opacity(0.24))).frame(width: 12, height: 12)
                    Text(subject.name).font(.headline)
                    if selected { Image(systemName: "checkmark").foregroundStyle(theme.ink) }
                }
            }
            ProgressView(value: subject.progress).tint(theme.ink).accessibilityHidden(true)
            Text("\(durationLabel(subject.seconds)) · \(durationLabel(subject.secondsToNext)) to next level")
                .font(.footnote).foregroundStyle(FocusStyle.supportingText)
        }
        .padding(.vertical, 5).frame(minHeight: 44)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

private struct ChallengeRow: View {
    @Environment(\.deepTheme) private var theme
    let badge: FocusGrowth.Badge

    private var detail: (name: String, goal: String, icon: String, progress: String) {
        switch badge.id {
        case .showingUp: return ("Showing up", "Focus on 7 different days", "sunrise.fill", "\(badge.value) of 7 days")
        case .steady: return ("Steady", "Save 5 sessions of 5+ minutes without a pause or interruption",
                              "water.waves", "\(badge.value) of 5 sessions")
        case .dedicated: return ("Dedicated", "Spend 10 hours on one subject", "book.fill",
                                 durationLabel(badge.value) + " of 10 hours")
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: detail.icon).font(.title3)
                .foregroundStyle(badge.earned ? theme.highlight : FocusStyle.supportingText)
                .frame(width: 44, height: 44)
                .background(badge.earned ? FocusStyle.night : Color.secondary.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(detail.name).font(.headline)
                Text(detail.goal).font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                if badge.earned {
                    Label("Earned", systemImage: "checkmark.seal.fill")
                        .font(.footnote.weight(.medium)).foregroundStyle(theme.ink)
                } else {
                    Text(detail.progress).font(.footnote.monospacedDigit()).foregroundStyle(theme.detail)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4).accessibilityElement(children: .combine)
        .accessibilityIdentifier("growth.badge.\(badge.id)")
    }
}

private struct CharacterStats: View {
    let traits: [FocusGrowth.Trait]
    @State private var selected: FocusGrowth.Trait.Kind?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.deepTheme) private var theme

    var body: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                ForEach(traits) { trait in
                    Button {
                        selected = selected == trait.id ? nil : trait.id
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(trait.name).font(.footnote.weight(.medium))
                                .foregroundStyle(selected == trait.id ? theme.ink : Color.secondary)
                            Text("Level \(trait.level)").font(.headline.monospacedDigit())
                            ProgressView(value: trait.progress).tint(theme.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(trait.name)
                    .accessibilityValue("Level \(trait.level). \(trait.explanation)")
                    .accessibilityHint("Show or hide how this level is earned")
                    .accessibilityAddTraits(selected == trait.id ? .isSelected : [])
                    .accessibilityIdentifier("growth.trait." + trait.id.rawValue)
                }
            }
            if let stat = traits.first(where: { $0.id == selected }) {
                Divider()
                Text(stat.explanation).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("growth.explanation")
            }
        }
        .padding(.vertical, 6)
    }
}

private extension FocusGrowth.Trait {
    var name: String {
        switch id {
        case .consistency: return "Consistency"
        case .depth: return "Depth"
        case .curiosity: return "Curiosity"
        }
    }

    var explanation: String {
        switch id {
        case .consistency:
            let more = remaining == 1 ? "1 more day" : "\(remaining) more days"
            return "You’ve focused on \(count) \(count == 1 ? "day" : "days"). Focus on \(more) to level up. Days don’t have to be consecutive."
        case .depth:
            return "\(count) \(count == 1 ? "session" : "sessions") of 30 minutes or more. Complete \(remaining) more to level up."
        case .curiosity:
            return "\(count) \(count == 1 ? "subject has" : "subjects have") reached an hour of focus. Reach an hour in another subject to level up."
        }
    }
}
