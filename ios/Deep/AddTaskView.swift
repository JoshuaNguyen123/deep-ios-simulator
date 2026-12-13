import CoreGraphics
import SwiftUI

struct AddTaskView: View {
    @Environment(\.deepTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: JournalStore
    @State private var title: String
    let onAdd: () -> Void
    let openFocus: (() -> Void)?
    @State private var chosenMinutes: Int?
    @State private var steps = ""
    @State private var destination: TaskDestination
    let isJot: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var appearance
    @State private var subject = ""
    @State private var hasSubjects = false
    @State private var choosingSubject = false
    @State private var checklistOpen = false
    @State private var customDuration = false
    @FocusState private var field: Field?
    private enum Field { case name, subject, steps }

    init(initialTitle: String = "", destination: TaskDestination = .today, isJot: Bool = false,
         openFocus: (() -> Void)? = nil, onAdd: @escaping () -> Void = {}) {
        _title = State(initialValue: initialTitle)
        _destination = State(initialValue: destination)
        self.isJot = isJot
        self.openFocus = openFocus
        self.onAdd = onAdd
    }

    private var draft: TaskDraft { TaskDraft(title) }
    private var minutes: Int { chosenMinutes ?? draft.minutes ?? 25 }
    private var canAdd: Bool { draft.title(in: subject) != nil && (1...720).contains(minutes) }
    private var canBegin: Bool {
        !isJot && destination == .today && openFocus != nil && store.journal.active == nil
    }
    private var focusName: String? {
        (draft.title.isEmpty ? TaskDraft("Free focus") : draft).title(in: subject)
    }
    private var paper: Color {
        appearance == .dark ? FocusStyle.night : Color(red: 0.984, green: 0.98, blue: 0.965)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                // Reserve the keyboard and start action first. Use additional height
                // for the wheel and spacing, keeping each control at least 44 pt.
                let room = min(96, max(0, viewport.size.height - 315))
                editor(room: room)
            }
            .background(paper.ignoresSafeArea())
            .tint(theme.ink)
            .navigationTitle(isJot ? "Jot a task" : "New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
                if field == .steps {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { field = nil }
                    }
                }
            }
            .sheet(isPresented: $customDuration) {
                SessionLengthSheet(currentMinutes: minutes, apply: chooseDuration)
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $choosingSubject, onDismiss: { if title.isEmpty { field = .name } }) {
                SubjectChooser(selection: $subject, journal: store.journal)
                    .presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
            }
            .onAppear {
                hasSubjects = store.journal.tasks.reversed().contains { FocusEntry.subject(in: $0.title) != nil }
                    || store.journal.sessions.reversed().contains { $0.insightSubject != nil }
                field = .name
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(410), .large])
    }

    private func editor(room: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4 + room * 0.13) {
                TextField("What will you work on?", text: $title,
                          prompt: Text("What’s your focus?").foregroundColor(theme.tint.opacity(0.8)))
                    .font(.system(.title, design: .serif, weight: .medium))
                    .accessibilityLabel("What will you work on?")
                    .focused($field, equals: .name)
                    .frame(minHeight: 44)
                    .submitLabel(canBegin ? .go : .done)
                    .onSubmit { add(start: canBegin) }
                    .onChange(of: draft.minutes) { _, typed in
                        if typed != nil { chosenMinutes = nil }
                    }
                    .accessibilityHint("You can also type a subject and length, like Read #Study 25m.")
                tools
                if draft.title(in: subject) == nil && !subject.isEmpty && !draft.title.isEmpty {
                    Text("Use a subject of up to 48 characters without a spaced dash.")
                        .font(.footnote).foregroundStyle(theme.detail)
                }
                if checklistOpen {
                    TextField("One step per line", text: $steps, axis: .vertical)
                        .lineLimit(2...8)
                        .focused($field, equals: .steps)
                        .padding(14)
                        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("task.steps")
                }
                TaskDurationDial(minutes: minutes, extraHeight: room * 0.56, select: chooseDuration) {
                    field = nil
                    customDuration = true
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 4 + room * 0.14)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                if !canBegin || !draft.title.isEmpty {
                    Button { add() } label: {
                        Text("Add")
                            .font(.headline)
                            .frame(minWidth: 64, maxWidth: canBegin && !typeSize.isAccessibilitySize ? 76 : .infinity,
                                   minHeight: 44)
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .disabled(!canAdd)
                    .accessibilityIdentifier("task.add")
                    .accessibilityHint("Save the task without starting a timer")
                }
                if canBegin {
                    Button { add(start: true) } label: {
                        Label(draft.title.isEmpty ? "Free focus" : "Add & begin", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .tint(theme.highlight).foregroundStyle(FocusStyle.night)
                    .disabled(focusName == nil)
                    .accessibilityIdentifier("task.addAndBegin")
                    .accessibilityHint("Start a \(minutes) minute focus session")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(paper)
        }
    }

    private var tools: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            Menu {
                Picker("Schedule", selection: $destination) {
                    ForEach(TaskDestination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                    Text(destination.rawValue)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(theme.ink.opacity(0.11), in: Capsule())
                .frame(minHeight: 44)
            }
            .fixedSize().accessibilityIdentifier("task.schedule")
            if FocusEntry.subject(in: draft.title) == nil {
                subjectControl
            } else if !typeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            Button {
                checklistOpen.toggle()
                field = checklistOpen ? .steps : nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checklist").font(.title3)
                    if typeSize.isAccessibilitySize { Text("Checklist") }
                    if !steps.isEmpty { Text("\(steps.split(separator: "\n").count)") }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(checklistOpen ? "Hide checklist" : "Show checklist")
            .accessibilityIdentifier("task.checklist")
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(theme.ink)
    }

    @ViewBuilder private var subjectControl: some View {
        if !hasSubjects {
            HStack(spacing: 5) {
                Image(systemName: "number").accessibilityHidden(true)
                TextField("Subject", text: $subject, prompt: Text("Subject").foregroundColor(FocusStyle.supportingText))
                    .focused($field, equals: .subject)
                    .submitLabel(.done).autocorrectionDisabled()
                    .accessibilityIdentifier("task.subject")
                    .onSubmit { field = .name }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
            .onTapGesture { field = .subject }
        } else {
            Button {
                field = nil
                choosingSubject = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "number").accessibilityHidden(true)
                    Text(subject.isEmpty ? "Subject" : subject).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("task.chooseSubject")
            .accessibilityHint("Choose a saved subject or create a new one.")
        }
    }

    private func chooseDuration(_ value: Int) {
        // Move the shortcuts out of the editable line once the wheel takes over.
        // Don't leave a conflicting typed time next to the new reading.
        let typed = draft
        if typed.minutes != nil || typed.typedSubject != nil {
            if let tag = typed.typedSubject { subject = tag }
            title = typed.editableTitle
        }
        chosenMinutes = value
    }

    private func add(start: Bool = false) {
        guard start ? canBegin : canAdd, let name = start ? focusName : draft.title(in: subject) else { return }
        if store.change({ $0.addTask(title: name, minutes: minutes, steps: steps.components(separatedBy: .newlines),
                                     destination: destination, selectForFocus: !isJot, startImmediately: start, now: .now) }) {
            title = ""
            onAdd()
            dismiss()
            if start, store.journal.active != nil { openFocus?() }
        }
    }
}

private struct TaskDurationDial: View {
    @Environment(\.deepTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let minutes: Int
    let extraHeight: CGFloat
    let select: (Int) -> Void
    let customize: () -> Void
    @GestureState private var rotation: Double = 0

    private var value: Double { TaskDial.position(Double(minutes) + rotation) }
    private var displayed: Int { Int(value.rounded()) }

    var body: some View {
        GeometryReader { box in
            let radius = max(box.size.width * 0.54, box.size.height + 24)
            let wheelOffset = (box.size.height - 126) * 0.46
            let center = CGPoint(x: box.size.width / 2, y: radius + 24 + wheelOffset)
            let part = DayPart(hour: Calendar.current.component(.hour, from: .now))
            ZStack(alignment: .bottom) {
                RidgeLight(part: part, panorama: true)
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.42), .black.opacity(0.38), FocusStyle.night],
                                       startPoint: .top, endPoint: .bottom)
                    }
                MinuteScale(value: value, radius: radius).offset(y: wheelOffset)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(displayed)")
                        .font(.system(.largeTitle, design: .rounded, weight: .medium).monospacedDigit())
                    Text("min").font(.body.weight(.medium))
                    Image(systemName: "pencil").font(.caption.weight(.semibold))
                        .foregroundStyle(theme.highlight)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(.white)
                .padding(.bottom, 12 + extraHeight * 0.21)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 5)
                .updating($rotation) { drag, offset, _ in
                    offset = TaskDial.offset(from: drag.startLocation, to: drag.location,
                                             center: center)
                }
                .onEnded { drag in
                    let offset = TaskDial.offset(from: drag.startLocation, to: drag.location,
                                                 center: center)
                    select(Int(TaskDial.position(Double(minutes) + offset).rounded()))
                })
            .onTapGesture(perform: customize)
        }
        .frame(height: typeSize.isAccessibilitySize ? 192 : 126 + extraHeight)
        .sensoryFeedback(.selection, trigger: displayed) { _, _ in rotation != 0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus time")
        .accessibilityIdentifier("task.dial")
        .accessibilityValue(spokenMinutes(displayed))
        .accessibilityHint("Swipe up or down by one minute, or double-tap to type a duration.")
        .accessibilityAdjustableAction { adjustment in
            switch adjustment {
            case .increment: select(min(minutes + 1, TaskDial.limits.upperBound))
            case .decrement: select(max(minutes - 1, TaskDial.limits.lowerBound))
            @unknown default: break
            }
        }
        .accessibilityAction { customize() }
    }
}

private struct MinuteScale: View {
    @Environment(\.deepTheme) private var theme
    let value: Double
    let radius: CGFloat

    var body: some View {
        Canvas { context, size in
            let pivot = CGPoint(x: size.width / 2, y: 24 + radius)
            let gold = theme.highlight
            let nearest = Int(value.rounded())
            for minute in (nearest - 26)...(nearest + 26) where TaskDial.limits.contains(minute) {
                let angle = CGFloat((Double(minute) - value) * TaskDial.radiansPerMinute)
                func point(_ inset: CGFloat) -> CGPoint {
                    CGPoint(x: pivot.x + CoreGraphics.sin(angle) * (radius - inset),
                            y: pivot.y - CoreGraphics.cos(angle) * (radius - inset))
                }
                let major = minute.isMultiple(of: 5)
                let alpha = Double(min(1, max(0, (size.height - point(0).y - 14) / 28)))
                var tick = Path()
                tick.move(to: point(0))
                tick.addLine(to: point(major ? 13 : 6))
                context.stroke(tick, with: .color(.white.opacity(alpha * (major ? 1 : 0.62))),
                               style: StrokeStyle(lineWidth: major ? 2 : 1.3, lineCap: .round))
                if major && point(27).y < size.height - 16 {
                    let label = Text("\(minute)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundColor(.white.opacity(alpha))
                    context.draw(label, at: point(27))
                }
            }
            let anchor = CGPoint(x: pivot.x, y: 15)
            context.fill(Path(ellipseIn: CGRect(x: pivot.x - 18, y: -3, width: 36, height: 36)),
                         with: .radialGradient(Gradient(colors: [.orange.opacity(0.78), .clear]),
                                               center: anchor, startRadius: 3, endRadius: 18))
            context.fill(Path(ellipseIn: CGRect(x: pivot.x - 5, y: 10, width: 10, height: 10)), with: .color(gold))
            context.fill(Path(roundedRect: CGRect(x: pivot.x - 1.5, y: 23, width: 3, height: 16),
                              cornerRadius: 1.5), with: .color(gold))
        }
    }
}

struct SessionLengthSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @FocusState private var editing: Bool
    let currentMinutes: Int
    let apply: (Int) -> Void

    var body: some View {
        let minutes = Int(input)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("Minutes", text: $input, prompt: Text("\(currentMinutes)"))
                            .font(.system(.largeTitle, design: .serif, weight: .medium))
                            .multilineTextAlignment(.trailing).keyboardType(.numberPad)
                            .focused($editing).frame(minHeight: 50)
                            .accessibilityIdentifier("custom.minutes")
                        Text("min").font(.title2).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("Choose 1–720 minutes.")
                        .font(.subheadline).foregroundStyle(FocusStyle.supportingText)
                }
                .padding(.top, 24).padding(.horizontal)
            }
            .navigationTitle("Session length").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") {
                        if let minutes, (1...720).contains(minutes) { apply(minutes); dismiss() }
                    }.disabled(!(1...720).contains(minutes ?? 0))
                }
            }
            .onAppear { editing = true }
        }
    }
}

private struct SubjectChooser: View {
    @Environment(\.deepTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    let journal: Journal
    @State private var choices: [SavedSubject]?
    @State private var search = ""

    private var query: String { SavedSubject.clean(search) }

    var body: some View {
        NavigationStack {
            List {
                if let choices {
                    let match = choices.first { $0.id == SavedSubject.key(query) }
                    if !query.isEmpty && match == nil {
                        if TaskDraft("Task").title(in: query) != nil {
                            Button("Create “\(query)”", systemImage: "plus") { choose(query) }
                                .accessibilityIdentifier("subject.create")
                        } else {
                            Text("Use up to 48 characters without a spaced dash.")
                                .foregroundStyle(FocusStyle.supportingText)
                        }
                    }
                    let visible = choices.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
                    if !visible.isEmpty {
                        Section {
                            ForEach(visible) { item in
                                Button {
                                    choose(item.name)
                                } label: {
                                    MetadataRow(value: item.seconds == 0 ? "No time yet" : durationLabel(item.seconds)) {
                                        HStack(spacing: 10) {
                                            Image(systemName: item.id == SavedSubject.key(selection) ? "checkmark.circle.fill" : "number")
                                                .foregroundStyle(theme.ink).accessibilityHidden(true)
                                            Text(item.name).fontWeight(.medium)
                                        }
                                    }
                                    .frame(minHeight: 36).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("subject.choice." + item.id)
                            }
                        } header: {
                            Text("All-time focus")
                        }
                    }
                    if !selection.isEmpty {
                        Button("Clear subject", systemImage: "xmark") { choose("") }
                    }
                } else {
                    ProgressView("Loading subjects")
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Find or create a subject")
            .navigationTitle("Subjects").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
            }
            .task {
                let source = journal
                let result = await Task.detached(priority: .userInitiated) {
                    SavedSubject.choices(tasks: source.tasks, entries: source.sessions, now: .now)
                }.value
                if !Task.isCancelled { choices = result }
            }
        }
    }

    private func choose(_ name: String) {
        selection = name
        dismiss()
    }
}
