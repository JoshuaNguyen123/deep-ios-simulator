import DeviceActivity
import FamilyControls
import ManagedSettings
import SwiftUI

@MainActor
final class AppBlocking: ObservableObject {
    @Published private(set) var selection: FamilyActivitySelection
    @Published private(set) var enabled: Bool
    @Published private(set) var problem: String?
    private let center = DeviceActivityCenter()
    private var scheduled: DeviceActivityName?
    private var armedFocus: ActiveFocus?
    private var appliedSelection: FamilyActivitySelection?
    private var needsCleanup: Bool
    private static let armedKey = "deep.shieldMayBeActive"
    private static let selectionKey = "deep.shieldSelection"
    private static let enabledKey = "deep.shieldEnabled"

    init() {
        needsCleanup = UserDefaults.standard.bool(forKey: Self.armedKey)
        let data = UserDefaults.standard.data(forKey: Self.selectionKey)
        selection = data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } ?? FamilyActivitySelection()
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    func save(_ value: FamilyActivitySelection) {
        do {
            let data = try JSONEncoder().encode(value)
            UserDefaults.standard.set(data, forKey: Self.selectionKey)
            selection = value
            setEnabled(!value.isEmptySelection)
        } catch { problem = "Deep couldn’t save the selection. Please choose the apps again." }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.enabledKey)
        problem = nil
    }

    func sync(_ focus: ActiveFocus?, authorized: Bool) {
        guard enabled, authorized, !selection.isEmptySelection, let focus,
              case let .running(deadline) = focus.clock, deadline > Date() else {
            if needsCleanup { clear() }
            if focus == nil || focus?.endDate(at: .now) != nil { problem = nil }
            return
        }
        if let scheduled, armedFocus == focus, appliedSelection == selection,
           center.activities.contains(scheduled) { return }
        if needsCleanup { clear() }
        let now = Date()
        let name = DeviceActivityName(FocusShieldStore.activityPrefix + UUID().uuidString)
        // DeviceActivity requires a 15-minute interval. Its start can be in
        // the past; the end always follows the actual focus deadline.
        let end = Date(timeIntervalSince1970: ceil(deadline.timeIntervalSince1970))
        let start = min(now, end.addingTimeInterval(-16 * 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components: Set<Calendar.Component> = [.timeZone, .year, .month, .day, .hour, .minute, .second]
        let schedule = DeviceActivitySchedule(intervalStart: calendar.dateComponents(components, from: start),
                                              intervalEnd: calendar.dateComponents(components, from: end), repeats: false)
        do {
            needsCleanup = true
            UserDefaults.standard.set(true, forKey: Self.armedKey)
            try center.startMonitoring(name, during: schedule)
            scheduled = name
            try FocusShieldStore.withOwner { url in
                guard deadline > Date() else { return }
                try name.rawValue.write(to: url, atomically: true, encoding: .utf8)
                let store = FocusShieldStore.settings
                store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
                store.shield.applicationCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
                store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
            }
            armedFocus = focus
            appliedSelection = selection
            problem = nil
        } catch {
            clear()
            problem = "App blocking couldn’t start. Your timer is running. Open App blocking to retry."
        }
    }

    private func clear() {
        // Only the app installs shields. The extension only ever clears them.
        FocusShieldStore.settings.clearAllSettings()
        let old = center.activities.filter { $0.rawValue.hasPrefix(FocusShieldStore.activityPrefix) }
        if !old.isEmpty { center.stopMonitoring(old) }
        scheduled = nil
        armedFocus = nil
        appliedSelection = nil
        needsCleanup = false
        UserDefaults.standard.removeObject(forKey: Self.armedKey)
    }
}

private extension FamilyActivitySelection {
    var exceedsShieldLimits: Bool {
        applicationTokens.count > 50 || categoryTokens.count > 50 || webDomainTokens.count > 50
    }

    var isEmptySelection: Bool {
        applicationTokens.isEmpty && categoryTokens.isEmpty && webDomainTokens.isEmpty
    }
}

struct BlockingSettings: View {
    @EnvironmentObject private var blocking: AppBlocking
    @EnvironmentObject private var journal: JournalStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var access = AuthorizationCenter.shared
    @State private var draft = FamilyActivitySelection()
    @State private var picking = false
    @State private var asking = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if access.authorizationStatus == .approved {
                        if !blocking.selection.isEmptySelection {
                            Toggle("Block during focus", isOn: Binding(get: { blocking.enabled }, set: blocking.setEnabled))
                        }
                        if !blocking.selection.isEmptySelection {
                            LabeledContent("Apps", value: blocking.selection.applicationTokens.count.formatted())
                            if !blocking.selection.categoryTokens.isEmpty {
                                LabeledContent("Categories", value: blocking.selection.categoryTokens.count.formatted())
                            }
                            if !blocking.selection.webDomainTokens.isEmpty {
                                LabeledContent("Websites", value: blocking.selection.webDomainTokens.count.formatted())
                            }
                        }
                        Button("Choose apps") {
                            draft = blocking.selection
                            picking = true
                        }
                    } else {
                        Button("Allow Screen Time access") {
                            Task { await requestAccess() }
                        }.disabled(asking)
                    }
                } footer: {
                    Text("Choose the apps to shield while a focus timer runs. Pausing or finishing the session releases them.")
                }
                if let text = message ?? blocking.problem {
                    Section {
                        Text(text)
                        if blocking.problem != nil {
                            Button("Retry blocking") { blocking.sync(journal.journal.active, authorized: access.authorizationStatus == .approved) }
                        }
                    }
                }
            }
            .navigationTitle("App blocking")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $picking) {
                NavigationStack {
                    FamilyActivityPicker(selection: $draft)
                        .safeAreaInset(edge: .bottom) {
                            if draft.exceedsShieldLimits {
                                Text("Screen Time supports up to 50 apps, 50 categories and 50 websites per selection.")
                                    .font(.footnote).padding().background(.regularMaterial)
                            }
                        }
                        .navigationTitle("Choose apps")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = false } }
                            ToolbarItem(placement: .confirmationAction) { Button("Save") { blocking.save(draft); picking = false }.disabled(draft.exceedsShieldLimits) }
                        }
                }
            }
        }
    }

    @MainActor private func requestAccess() async {
        asking = true
        defer { asking = false }
        do {
            try await access.requestAuthorization(for: .individual)
            message = nil
            draft = blocking.selection
            picking = access.authorizationStatus == .approved
        } catch {
            message = "Screen Time access is unavailable. Check Screen Time access for Deep in Settings, or continue with the timer alone."
        }
    }
}
