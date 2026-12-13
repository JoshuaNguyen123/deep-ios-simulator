import SwiftUI

struct AddTaskView: View {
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
    private var paper: Color {
        appearance == .dark ? FocusStyle.night : Color(red: 0.984, green: 0.98, blue: 0.965)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    TextField("What will you work on?", text: $title,
                              prompt: Text("What will you work on?").foregroundColor(FocusStyle.slate.opacity(0.8)))
                        .font(.system(.title, design: .serif, weight: .medium))
                        .focused($field, equals: .name)
                        .frame(minHeight: 48)
                        .submitLabel(.done)
                        .onSubmit { if isJot { add() } else { field = nil } }
                        .accessibilityHint("You can also type a subject and length, like Read #Study 25m.")
                    tools
                    if draft.title(in: subject) == nil && !subject.isEmpty && !draft.title.isEmpty {
                        Text("Use a subject of up to 48 characters without a spaced dash.")
                            .font(.footnote).foregroundStyle(FocusStyle.metal)
                    }
                    if checklistOpen {
                        TextField("One step per line", text: $steps, axis: .vertical)
                            .lineLimit(2...8)
                            .focused($field, equals: .steps)
                            .padding(14)
                            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityIdentifier("task.steps")
                    }
                    TaskDurationPicker(minutes: minutes, select: { chosenMinutes = $0 }) {
                        field = nil
                        customDuration = true
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, typeSize.isAccessibilitySize ? 4 : 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canBegin {
                    Button { add(start: true) } label: {
                        Label("Add & begin", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .tint(FocusStyle.sunlight).foregroundStyle(FocusStyle.night)
                    .disabled(!canAdd)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(paper)
                    .accessibilityIdentifier("task.addAndBegin")
                }
            }
            .background(paper.ignoresSafeArea())
            .tint(FocusStyle.sage)
            .navigationTitle(isJot ? "Jot a task" : "New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(!canAdd)
                }
                if field == .steps {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { field = nil }
                    }
                }
            }
            .sheet(isPresented: $customDuration) {
                SessionLengthSheet(currentMinutes: minutes) { chosenMinutes = $0 }
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .onAppear { field = .name }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(410), .large])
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
                .background(FocusStyle.sage.opacity(0.11), in: Capsule())
                .frame(minHeight: 44)
            }
            .fixedSize().accessibilityIdentifier("task.schedule")
            if FocusEntry.subject(in: draft.title) == nil {
                HStack(spacing: 5) {
                    Image(systemName: "number").accessibilityHidden(true)
                    TextField("Subject", text: $subject, prompt: Text("Subject").foregroundColor(FocusStyle.supportingText))
                        .focused($field, equals: .subject)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("task.subject")
                }
                .frame(minHeight: 44).contentShape(Rectangle())
                .onTapGesture { field = .subject }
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
        .font(.subheadline.weight(.medium)).foregroundStyle(FocusStyle.sage)
    }

    private func add(start: Bool = false) {
        guard canAdd, let name = draft.title(in: subject), !start || canBegin else { return }
        if store.change({ $0.addTask(title: name, minutes: minutes, steps: steps.components(separatedBy: .newlines),
                                     destination: destination, selectForFocus: !isJot, startImmediately: start, now: .now) }) {
            title = ""
            onAdd()
            dismiss()
            if start, store.journal.active != nil { openFocus?() }
        }
    }
}

private struct TaskDurationPicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    let minutes: Int
    let select: (Int) -> Void
    let customize: () -> Void

    private let choices = (TaskDraft.presets + [25]).sorted()
    private var selection: Int { choices.firstIndex(of: minutes) ?? choices.count }

    var body: some View {
        let presets = ForEach(choices, id: \.self) { value in
            Button { select(value) } label: {
                Text("\(value)m")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(spokenMinutes(value))
            .accessibilityIdentifier("task.duration.\(value)")
            .accessibilityAddTraits(value == minutes ? .isSelected : [])
        }
        let custom = Button(action: customize) {
            Group {
                if typeSize >= .xxLarge {
                    Label("Custom duration…", systemImage: "timer")
                } else if selection == choices.count {
                    Text("\(minutes)m").minimumScaleFactor(0.6)
                } else {
                    Image(systemName: "ellipsis").font(.body.bold())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Custom duration")
        .accessibilityValue(selection == choices.count ? spokenMinutes(minutes) : "")
        .accessibilityIdentifier("task.duration.custom")
        if typeSize >= .xxLarge {
            Menu {
                presets
                custom
            } label: {
                Label(spokenMinutes(minutes), systemImage: "timer")
                    .font(.headline).padding().frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(.white)
                    .background { RidgeLight(part: .morning, panorama: true).overlay(.black.opacity(0.6)) }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .accessibilityHint("Choose focus time")
        } else {
            HStack(spacing: 0) { presets; custom }
                .font(.subheadline.monospacedDigit().weight(.semibold)).lineLimit(1)
                .buttonStyle(.plain).foregroundStyle(.white)
                .background {
                    GeometryReader { box in
                        let width = box.size.width / CGFloat(choices.count + 1)
                        Capsule().fill(.white.opacity(0.2))
                            .frame(width: width, height: 36)
                            .position(x: width * (CGFloat(selection) + 0.5), y: box.size.height / 2)
                            .flipsForRightToLeftLayoutDirection(true)
                    }
                }
                .padding(.top, 68).padding(.bottom, 6)
                .background {
                    let part = DayPart(hour: Calendar.current.component(.hour, from: .now))
                    RidgeLight(part: part, panorama: true)
                        .overlay {
                            LinearGradient(colors: [.black.opacity(0.22), .black.opacity(0.3), FocusStyle.night],
                                           startPoint: .top, endPoint: .bottom)
                        }
                        .overlay {
                            SunPath(progress: CGFloat(selection) / CGFloat(choices.count),
                                    paused: false, dark: true, stops: choices.count + 1)
                                .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
                                .offset(y: 9)
                        }
                        .accessibilityHidden(true).allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .animation(reduceMotion ? nil : .snappy, value: selection)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Focus time")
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
