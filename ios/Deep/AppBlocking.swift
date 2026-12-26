import DeviceActivity
import FamilyControls
import ManagedSettings
import OSLog
import SwiftUI
import UIKit

@MainActor
final class AppBlocking: ObservableObject {
    static let shared = AppBlocking()

    @Published private(set) var selection: FamilyActivitySelection
    @Published private(set) var enabled: Bool
    @Published private(set) var tracking: Bool
    @Published private(set) var reading: OffTaskLedger.Reading?
    private static let trackingKey = "deep.trackInsteadOfBlock"
    private static let monitorKey = "deep.offTaskMonitoring"
    private static let selectionVersionKey = "deep.selectionVersion"
    @Published private(set) var problem: String?
    @Published private(set) var checkingAccess = false
    private var accessRecovery = FocusAccessRecovery()
    private let center = DeviceActivityCenter()
    private var scheduled: DeviceActivityName?
    @Published private(set) var armedFocus: ActiveFocus?
    private var needsCleanup: Bool
    private static let armedKey = "deep.shieldMayBeActive"
    private static let selectionKey = "deep.shieldSelection"
    private static let enabledKey = "deep.shieldEnabled"

    init() {
        needsCleanup = UserDefaults.standard.bool(forKey: Self.armedKey) || (try? FocusShieldStore.lease().hasOwner) == true
        let data = UserDefaults.standard.data(forKey: Self.selectionKey)
        selection = data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } ?? FamilyActivitySelection()
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        tracking = UserDefaults.standard.bool(forKey: Self.trackingKey)
        reading = try? FocusShieldStore.ledger().snapshot()
    }

    func save(_ value: FamilyActivitySelection) {
        do {
            let data = try JSONEncoder().encode(value)
            UserDefaults.standard.set(data, forKey: Self.selectionKey)
            if selection != value { UserDefaults.standard.set(UUID().uuidString, forKey: Self.selectionVersionKey) }
            selection = value
            setEnabled(!value.isEmptySelection)
        } catch { problem = "Deep couldn’t save the selection. Please choose the apps again." }
    }

    func forgetRevokedSelection() {
        guard UserDefaults.standard.object(forKey: Self.selectionKey) != nil else { return }
        UserDefaults.standard.removeObject(forKey: Self.selectionKey)
        selection = FamilyActivitySelection()
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.enabledKey)
        problem = nil
    }

    func refreshAccessIfNeeded(for focus: ActiveFocus?, status: AuthorizationStatus,
                               then reconcile: @escaping @MainActor () -> Void) -> Bool {
        let decision = accessRecovery.decision(enabled: enabled, hasSelection: !selection.isEmptySelection,
                                               running: FocusShieldWindow(focus, at: .now) != nil,
                                               undetermined: status == .notDetermined)
        switch decision {
        case .reconcile: return false
        case .wait: return true
        case .request:
            checkingAccess = true
            Task { @MainActor in
                do {
                    try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                } catch {
                    if case .authorizationCanceled? = error as? FamilyControlsError { forgetRevokedSelection() }
                }
                accessRecovery.finish()
                checkingAccess = false
                // The user may have paused, switched tasks or finished while the system was responding.
                reconcile()
            }
            return true
        }
    }

    func setTracking(_ value: Bool) {
        tracking = value
        UserDefaults.standard.set(value, forKey: Self.trackingKey)
        problem = nil
    }

    func minutes(for id: String) -> Int? {
        reading?.sessionID == id ? reading?.minutes : nil
    }

    private func stopTracking(keeping id: String?) {
        guard reading != nil || UserDefaults.standard.bool(forKey: Self.monitorKey) else { return }
        do {
            reading = try FocusShieldStore.ledger().stop(keeping: id)
        } catch {
            reading = nil
            Logger(subsystem: "Deep", category: "Screen Time").error("Could not close off-task recording.")
        }
        let ours = center.activities.filter { $0.rawValue.hasPrefix(OffTaskLedger.prefix) }
        if !ours.isEmpty { center.stopMonitoring(ours) }
        UserDefaults.standard.removeObject(forKey: Self.monitorKey)
    }

    @available(iOS 17.4, *)
    private func track(_ id: String, window: FocusShieldWindow) {
        do {
            let ledger = try FocusShieldStore.ledger()
            reading = try ledger.snapshot()
            let version = UserDefaults.standard.string(forKey: Self.selectionVersionKey) ?? "initial"
            // Returning from another app must not reset a partially reached threshold.
            if reading?.sessionID == id, let segment = reading?.segment,
               segment.selectionID == version, segment.deadline == window.deadline,
               center.activities.contains(DeviceActivityName(segment.owner)) {
                problem = nil
                return
            }
            stopTracking(keeping: id)
            let start = Date()
            let thresholds = OffTaskLedger.thresholds(seconds: window.deadline.timeIntervalSince(start))
            guard !thresholds.isEmpty else {
                problem = "Tracking needs at least a minute left on the timer."
                return
            }
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            for minute in thresholds {
                events[DeviceActivityEvent.Name(String(minute))] = DeviceActivityEvent(
                    applications: selection.applicationTokens, categories: selection.categoryTokens,
                    webDomains: selection.webDomainTokens, threshold: DateComponents(minute: minute),
                    includesPastActivity: false)
            }
            // Short schedules start in the past to satisfy the iOS minimum.
            // Only the actual running interval is eligible for these events.
            let schedule = DeviceActivitySchedule(intervalStart: window.start, intervalEnd: window.end, repeats: false)
            let name = DeviceActivityName(OffTaskLedger.prefix + UUID().uuidString)
            UserDefaults.standard.set(true, forKey: Self.monitorKey)
            try center.startMonitoring(name, during: schedule, events: events)
            let segment = OffTaskLedger.Reading.Segment(owner: name.rawValue, selectionID: version,
                                                       start: start, deadline: window.deadline)
            try ledger.start(sessionID: id, segment: segment)
            reading = try ledger.snapshot()
            problem = nil
        } catch {
            stopTracking(keeping: id)
            problem = "Off-task tracking couldn’t start. Your timer is still running."
        }
    }

    func sync(_ focus: ActiveFocus?, authorized: Bool) {
        if tracking, enabled, authorized, !selection.isEmptySelection, let focus,
           let window = FocusShieldWindow(focus, at: .now) {
            if needsCleanup { clear() }
            if #available(iOS 17.4, *) {
                track(focus.id, window: window)
            } else {
                problem = "Off-task tracking requires iOS 17.4 or later."
            }
            return
        }
        stopTracking(keeping: focus?.id)
        guard enabled, authorized, !selection.isEmptySelection, let window = FocusShieldWindow(focus, at: .now) else {
            if needsCleanup { clear() }
            if enabled && authorized && selection.isEmptySelection {
                problem = "Your saved app selection is unavailable. Choose apps again."
            } else if enabled, !authorized, FocusShieldWindow(focus, at: .now) != nil {
                problem = "Allow Screen Time access to use the selected apps."
            } else {
                problem = nil
            }
            return
        }
        if let scheduled, armedFocus == focus, center.activities.contains(scheduled),
           selection.isConfigured(in: FocusShieldStore.settings) { return }
        guard let plan = window.registration(at: .now) else {
            if needsCleanup { clear() }
            problem = "Screen Time couldn’t set an end time for app blocking. Your timer is still running."
            return
        }
        let prefix = plan.releasesAtStart ? FocusShieldStore.releaseAtStartPrefix : FocusShieldStore.activityPrefix
        let name = DeviceActivityName(prefix + UUID().uuidString)
        do {
            needsCleanup = true
            UserDefaults.standard.set(true, forKey: Self.armedKey)
            try center.startMonitoring(name, during: plan.schedule)
            scheduled = name
            try FocusShieldStore.lease().install(owner: name.rawValue) {
                guard window.deadline > Date() else { throw CancellationError() }
                selection.apply(to: FocusShieldStore.settings)
            }
            // Retire the old monitor after the replacement owns the store. A
            // five-minute extension never intentionally drops the existing shields.
            stopMonitoring(except: name)
            armedFocus = focus
            problem = nil
        } catch is CancellationError {
            clear()
            problem = nil
        } catch {
            clear()
            Logger(subsystem: "Deep", category: "Screen Time").error("Could not protect the running focus session: \(error.localizedDescription, privacy: .private)")
            problem = "App blocking couldn’t start. Your timer is still running."
        }
    }

    private func clear() {
        // Only the app installs shields. The extension only ever clears them.
        do {
            try FocusShieldStore.lease().release(owner: nil) { FocusShieldStore.settings.clearAllSettings() }
        } catch {
            // The host can release its store even with unavailable group storage.
            FocusShieldStore.settings.clearAllSettings()
        }
        stopMonitoring()
        scheduled = nil
        armedFocus = nil
        needsCleanup = false
        UserDefaults.standard.removeObject(forKey: Self.armedKey)
    }

    private func stopMonitoring(except current: DeviceActivityName? = nil) {
        let old = center.activities.filter { $0 != current && $0.rawValue.hasPrefix(FocusShieldStore.activityPrefix) }
        if !old.isEmpty { center.stopMonitoring(old) }
    }
}

private extension FamilyActivitySelection {
    var appCategories: ShieldSettings.ActivityCategoryPolicy<ManagedSettings.Application>? {
        categoryTokens.isEmpty ? nil : .specific(categoryTokens)
    }

    var siteCategories: ShieldSettings.ActivityCategoryPolicy<WebDomain>? {
        categoryTokens.isEmpty ? nil : .specific(categoryTokens)
    }

    func apply(to store: ManagedSettingsStore) {
        store.shield.applications = applicationTokens.isEmpty ? nil : applicationTokens
        store.shield.webDomains = webDomainTokens.isEmpty ? nil : webDomainTokens
        store.shield.applicationCategories = appCategories
        store.shield.webDomainCategories = siteCategories
    }

    func isConfigured(in store: ManagedSettingsStore) -> Bool {
        let shield = store.shield
        return (shield.applications ?? []) == applicationTokens &&
            (shield.webDomains ?? []) == webDomainTokens &&
            shield.applicationCategories == appCategories &&
            shield.webDomainCategories == siteCategories
    }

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
                if #available(iOS 17.4, *) {
                    Section {
                        Picker("During focus", selection: Binding(get: { blocking.tracking }, set: blocking.setTracking)) {
                            Text("Block apps").tag(false)
                            Text("Track time").tag(true)
                        }.pickerStyle(.segmented)
                    } header: { Text("During focus") } footer: {
                        if blocking.tracking {
                            Text("Keep selected apps available. Screen Time reports usage in steps of a minute or more while the timer runs. Brief visits can go unreported.")
                        } else {
                            Text("Prevent access to selected apps until you pause or finish.")
                        }
                    }
                }
                Section {
                    if blocking.enabled || (access.authorizationStatus == .approved && !blocking.selection.isEmptySelection) {
                        Toggle(blocking.tracking ? "Track during focus" : "Block during focus", isOn: Binding(get: { blocking.enabled }, set: blocking.setEnabled))
                    }
                    if access.authorizationStatus == .approved {
                        selectedItems("Apps", blocking.selection.applicationTokens) { Label($0) }
                        selectedItems("Categories", blocking.selection.categoryTokens) { Label($0) }
                        selectedItems("Websites", blocking.selection.webDomainTokens) { Label($0) }
                        Button("Choose apps") {
                            draft = blocking.selection
                            picking = true
                        }
                    } else if blocking.checkingAccess {
                        ProgressView("Checking Screen Time access")
                    } else {
                        Button("Allow Screen Time access") {
                            Task { await requestAccess() }
                        }.disabled(asking)
                        if access.authorizationStatus == .denied, let settings = URL(string: UIApplication.openSettingsURLString) {
                            Link("Open Deep in Settings", destination: settings)
                        }
                    }
                } footer: {
                    if blocking.tracking {
                        Text("Choose apps, categories or sites you consider off task. Apple may group related apps and sites. Deep keeps only the reported minutes in your local session history.")
                    } else {
                        Text("Choose apps, categories or websites to block during focus.")
                    }
                }
                if let text = message ?? blocking.problem {
                    Section {
                        Text(text).accessibilityIdentifier("blocking.message")
                        if blocking.problem != nil, access.authorizationStatus == .approved,
                           !blocking.selection.isEmptySelection, FocusShieldWindow(journal.journal.active, at: .now) != nil {
                            Button("Retry") { blocking.sync(journal.journal.active, authorized: access.authorizationStatus == .approved) }
                        }
                    }
                }
            }
            .navigationTitle("App blocking")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: access.authorizationStatus) { _, status in
                if status == .approved { message = nil }
            }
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

    @ViewBuilder
    private func selectedItems<Token: Hashable, ItemLabel: View>(_ title: LocalizedStringKey, _ tokens: Set<Token>,
                                                                 @ViewBuilder label: @escaping (Token) -> ItemLabel) -> some View {
        if !tokens.isEmpty {
            DisclosureGroup {
                ForEach(Array(tokens), id: \.self) { token in label(token) }
            } label: {
                LabeledContent(title, value: tokens.count.formatted())
            }
        }
    }

    @MainActor private func requestAccess() async {
        guard !asking else { return }
        asking = true
        defer { asking = false }
        do {
            if access.authorizationStatus == .denied { blocking.forgetRevokedSelection() }
            try await access.requestAuthorization(for: .individual)
            message = nil
            if access.authorizationStatus == .approved {
                draft = blocking.selection
                picking = true
            } else if access.authorizationStatus == .denied {
                message = "Screen Time access is off. Check Screen Time Restrictions in Deep’s iPhone settings. You can keep using the timer."
            }
        } catch {
            switch error as? FamilyControlsError {
            case .authorizationCanceled?:
                blocking.forgetRevokedSelection()
                message = "Screen Time access wasn’t granted. Your timer still works, and you can allow access here later."
            case .authenticationMethodUnavailable?:
                message = "Screen Time needs an iPhone passcode to allow access. Set a passcode in Settings, then try again."
            case .restricted?:
                message = "This iPhone restricts Screen Time access for Deep. You can continue using the timer."
            case .networkError?:
                message = "Screen Time couldn’t connect. Try again when you have internet access."
            default:
                message = "Screen Time access is unavailable. Check Screen Time in Settings, or continue using the timer."
            }
        }
    }
}
