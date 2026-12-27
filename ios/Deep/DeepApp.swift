import EventKit
#if !DEEP_NO_SCREEN_TIME
import FamilyControls
#endif
import SwiftUI
import UserNotifications
#if !DEEP_PERSONAL
import WidgetKit
#endif

@MainActor
final class JournalStore: ObservableObject {
    /// Intents can run before, or without, any window.
    static let shared = JournalStore()

    @Published private(set) var journal = Journal()
    @Published private(set) var loadFailed = false
    @Published private(set) var damagedFile: Data?
    @Published private(set) var needsUpdate = false
    @Published private(set) var importing = false
    @Published var message: String?
    /// Siri, Shortcuts or a control started or finished a session.
    @Published var sessionRequested = false
    /// Chosen by holding Deep's icon on the Home Screen.
    @Published var quickAction: QuickAction?
    private var pendingBackups: [DesktopBackupInput] = []
    private let file: JournalFile
    /// A copy of the journal in a folder the user picked, kept after changes.
    let backups = AutoBackup()

    init() {
        var directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["DEEP_UI_TEST_JOURNAL"], let id = UUID(uuidString: value) {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
        }
        #endif
        file = JournalFile(url: directory.appendingPathComponent("Deep/journal.json"))
        DraftRecovery.migrate()
        reload()
        #if DEBUG
        // Seed only a fresh, isolated UI-test journal through the real backup importer.
        let environment = ProcessInfo.processInfo.environment
        if environment["DEEP_UI_TEST_JOURNAL"].flatMap(UUID.init(uuidString:)) != nil,
           !FileManager.default.fileExists(atPath: file.url.path),
           let backup = environment["DEEP_UI_TEST_BACKUP"] {
            change { _ = try $0.importDesktop(Data(backup.utf8)) }
        }
        #endif
    }

    func reload() {
        do {
            journal = try file.load()
            damagedFile = nil
            needsUpdate = false
            loadFailed = false
        } catch {
            loadFailed = true
            if case JournalFile.ReadIssue.damaged(let data) = error {
                damagedFile = data
            } else { damagedFile = nil }
            if case JournalFile.ReadIssue.newerVersion = error { needsUpdate = true }
            else { needsUpdate = false }
        }
        publishWidget()
    }

    func restore(_ review: JournalRecovery, damaged: Data?) -> Bool {
        guard let damaged else {
            return change(hideWidgetTitles: review.replaces) { try review.apply(to: &$0) }
        }
        guard loadFailed, damagedFile == damaged, !importing else { return false }
        do {
            try file.replaceDamaged(damaged, with: review)
            #if !DEEP_PERSONAL
            UserDefaults.standard.set(false, forKey: "deep.widgetTitles")
            #endif
            journal = review.result
            damagedFile = nil
            loadFailed = false
            publishWidget()
            backups.schedule(review.result)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func change(hideWidgetTitles: Bool = false, _ edit: (inout Journal) throws -> Void) -> Bool {
        guard !loadFailed else { return false }
        var next = journal
        do {
            try edit(&next)
            #if !DEEP_NO_SCREEN_TIME
            // Finalize alongside the note on both Save and Switch task, before
            // the next session can take ownership of the shared monitor.
            if let id = journal.active?.id, id != next.active?.id {
                next.attachOffTaskTime(try? FocusShieldStore.ledger().snapshot(), to: id)
            }
            #endif
            guard next != journal || hideWidgetTitles else { return true }
            try commit(next, hideWidgetTitles: hideWidgetTitles)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func commit(_ next: Journal, encoded: Data? = nil, hideWidgetTitles: Bool = false) throws {
        if let encoded { try file.store(encoded: encoded) } else { try file.store(next) }
        if let previous = journal.active?.id, previous != next.active?.id {
            SessionNoteDraft.discard(sessionID: previous)
        }
        #if !DEEP_PERSONAL
        // Reset before publishing the first snapshot from a different journal.
        if hideWidgetTitles { UserDefaults.standard.set(false, forKey: "deep.widgetTitles") }
        #endif
        journal = next
        publishWidget()
        backups.schedule(next)
    }

    private var widgetWriteFailed = false

    func retryWidgetIfNeeded() {
        if widgetWriteFailed { publishWidget() }
    }

    func publishWidget() {
        #if !DEEP_PERSONAL
        let showTitles = UserDefaults.standard.bool(forKey: "deep.widgetTitles")
        let state: PickupWidgetState = loadFailed ? .empty : journal.pickupWidgetState(showTitles: showTitles)
        guard let shared = PickupWidgetFile.store else { return }
        do {
            let changed = try shared.writeIfChanged(state)
            guard changed || widgetWriteFailed else { return }
            widgetWriteFailed = false
        } catch {
            widgetWriteFailed = true
        }
        WidgetCenter.shared.reloadTimelines(ofKind: PickupWidgetState.kind)
        WidgetCenter.shared.reloadTimelines(ofKind: PickupWidgetState.timerKind)
        #endif
    }

    func importBackups(_ inputs: [DesktopBackupInput]) async {
        guard !loadFailed, !inputs.isEmpty else { return }
        pendingBackups.append(contentsOf: inputs)
        guard !importing else { return }
        importing = true
        defer { importing = false }

        var merged = DesktopImportResult()
        var succeeded = 0
        var failures: [(name: String, reason: String)] = []
        while !pendingBackups.isEmpty {
            let input = pendingBackups.removeFirst()
            do {
                let result = try await mergeBackup(input)
                merged.include(result)
                succeeded += 1
            } catch {
                let reason = error is DecodingError ? "Choose a JSON backup exported from Deep on your computer." : error.localizedDescription
                failures.append((input.name, reason))
            }
        }
        if succeeded + failures.count == 1 {
            message = failures.first?.reason ?? merged.message
        } else {
            let summary = succeeded > 1 && !merged.hasChanges ? "Your journal is up to date with these backups." : merged.message
            var lines = succeeded == 0 ? [] : [summary]
            lines.append(contentsOf: failures.map { $0.name + " — " + $0.reason })
            message = lines.joined(separator: "\n")
        }
    }

    private func mergeBackup(_ input: DesktopBackupInput) async throws -> DesktopImportResult {
        let data = try await Task.detached(priority: .userInitiated) { try input.read() }.value
        while !loadFailed {
            let original = journal
            let prepared = try await Task.detached(priority: .userInitiated) { try original.preparingDesktopImport(data) }.value
            guard !loadFailed else { break }
            // Retain any note, timer or plan changed while a desktop journal was being prepared.
            guard journal == original else { continue }
            if let encoded = prepared.encoded { try commit(prepared.journal, encoded: encoded) }
            return prepared.result
        }
        throw CocoaError(.fileReadUnknown)
    }
}

// Keep access to each provider URL until its queued read finishes. Files may
// also hand off a local copy, including through Open In from another app.
private final class BackupAccess: Sendable {
    let url: URL

    init?(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { return nil }
        self.url = url
    }

    deinit { url.stopAccessingSecurityScopedResource() }

    func read() throws -> Data {
        var error: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { file in
            result = Result {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= DesktopBackupInput.byteLimit else { throw BackupError.tooLarge }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                return try DesktopBackupInput.readLimited(handle)
            }
        }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}

extension DesktopBackupInput {
    static func document(_ url: URL) -> Self {
        guard let access = BackupAccess(url) else { return pickedCopy(url) }
        return Self(name: url.lastPathComponent) { try access.read() }
    }
}

enum AppTab: Hashable { case today, focus, history }

/// The Home Screen actions listed under UIApplicationShortcutItems in Info.plist.
enum QuickAction: String { case start = "deep.start", history = "deep.history" }

/// SwiftUI still owns the window. UIKit hands Home Screen actions only to a
/// scene delegate: on connection for a cold launch, and here while Deep runs.
@MainActor
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { JournalStore.shared.quickAction = QuickAction(rawValue: item.type) }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let action = QuickAction(rawValue: shortcutItem.type)
        JournalStore.shared.quickAction = action
        completionHandler(action != nil)
    }
}

@MainActor
final class FocusNotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var openedSessionID: String?
    @Published var openedPickupID: String?
    private var privacyCover: UIView?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Cover presented editors as well as the root view before iOS takes
        // an app-switcher snapshot. No journal text is used for the cover.
        NotificationCenter.default.addObserver(self, selector: #selector(coverWindow(_:)),
            name: UIScene.willDeactivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(revealWindow(_:)),
            name: UIScene.didActivateNotification, object: nil)
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }

    @objc private func coverWindow(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene, let window = scene.keyWindow,
              window.windowLevel == .normal, privacyCover == nil else { return }
        let cover = UIView(frame: window.bounds)
        cover.backgroundColor = .systemBackground
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        let emblem = UIImageView(image: UIImage(systemName: "leaf"))
        emblem.contentMode = .scaleAspectFit
        emblem.tintColor = .secondaryLabel
        emblem.frame = CGRect(x: cover.bounds.midX - 20, y: cover.bounds.midY - 20, width: 40, height: 40)
        emblem.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        cover.addSubview(emblem)
        window.addSubview(cover)
        privacyCover = cover
    }

    @objc private func revealWindow(_ notification: Notification) {
        privacyCover?.removeFromSuperview()
        privacyCover = nil
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let request = response.notification.request
        let open = request.identifier == FocusCompletionAlert.identifier &&
            response.actionIdentifier == UNNotificationDefaultActionIdentifier
        // Alerts scheduled by older versions carry no session ID.
        let id = request.content.userInfo[FocusCompletionAlert.sessionKey] as? String ?? ""
        let pickupID = response.actionIdentifier == UNNotificationDefaultActionIdentifier ? PickupAlert.entryID(for: request.identifier) : nil
        Task { @MainActor in
            if open { openedSessionID = id }
            if let pickupID { openedPickupID = pickupID }
            // UIKit snapshots the scene when this callback completes.
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        let id = notification.request.identifier
        let show = id == FocusCompletionAlert.identifier || id == FocusCompletionAlert.testIdentifier ||
            id == RenewalReminder.identifier || PickupAlert.entryID(for: id) != nil
        completionHandler(show ? [.banner, .list, .sound] : [])
    }
}

@main
@MainActor
struct DeepApp: App {
    @UIApplicationDelegateAdaptor(FocusNotificationDelegate.self) private var notifications
    @StateObject private var store = JournalStore.shared
    @State private var incomingURL: URL?

    init() { FocusUpkeep.connectIntents() }

    var body: some Scene {
        WindowGroup {
            RootView(incomingURL: $incomingURL)
                .environmentObject(store)
                .environmentObject(notifications)
                .onReceive(NotificationCenter.default.publisher(for: .deepDraftUnavailable)) { _ in
                    store.message = "The draft couldn’t be saved for recovery. Save your changes before leaving Deep."
                }
                .onOpenURL { incomingURL = $0 }
        }
    }
}

@MainActor
struct RootView: View {
    @EnvironmentObject private var store: JournalStore
    @EnvironmentObject private var notifications: FocusNotificationDelegate
    @Environment(\.scenePhase) private var scenePhase
    @Binding var incomingURL: URL?
    @AppStorage(FocusCompletionAlert.enabledKey) private var alertsEnabled = false
    #if !DEEP_PERSONAL
    @AppStorage("deep.widgetTitles") private var widgetTitles = false
    #endif
    @State private var tab: AppTab = .today
    #if !DEEP_NO_SCREEN_TIME
    @ObservedObject private var screenTime = AuthorizationCenter.shared
    @StateObject private var blocking = AppBlocking.shared
    #endif
    @StateObject private var appearance = AppearanceStore()
    @StateObject private var planning = ApplePlanning()
    @State private var opened = false
    @State private var linkedTask: FocusTask?
    @State private var historyPath: [String] = []

    private var pickupEntries: [FocusEntry] { store.journal.sessions.filter { $0.pickupAt != nil } }

    private var appScreens: some View {
        Group {
            if store.loadFailed {
                NavigationStack {
                    ContentUnavailableView {
                        Label("Journal unavailable", systemImage: "book.closed")
                    } description: {
                        if store.needsUpdate {
                            Text("This journal uses a different format. Check for a Deep update before trying again.")
                        } else if store.damagedFile != nil {
                            Text("Deep couldn’t read the saved journal. Keep Deep installed. You can save a copy and restore a full Deep journal backup.")
                        } else {
                            Text("Unlock your iPhone and try again. If the problem continues, keep Deep installed to preserve your journal.")
                        }
                    } actions: {
                        Button("Try again", action: store.reload)
                        if let damaged = store.damagedFile {
                            NavigationLink("Recovery options") { JournalRestoreView(damaged: damaged) }
                        }
                    }
                }
            } else {
                TabView(selection: $tab) {
                    TodayView(tab: $tab)
                        .tabItem { Label("Today", systemImage: "sun.max") }.tag(AppTab.today)
                    FocusView(tab: $tab, alertsEnabled: $alertsEnabled)
                        .tabItem { Label("Focus", systemImage: "timer") }.tag(AppTab.focus)
                    HistoryView(path: $historyPath, isVisible: tab == .history, openFocus: { tab = .focus })
                        .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }.tag(AppTab.history)
                }
            }
        }
    }

    private var navigation: some View {
        appScreens
            .tint(appearance.current.tint)
            .environment(\.deepTheme, appearance.current)
            .environmentObject(appearance)
            .environmentObject(planning)
            #if !DEEP_NO_SCREEN_TIME
            .environmentObject(blocking)
            #endif
            .onChange(of: notifications.openedSessionID) { _, _ in openPendingSession() }
            .onChange(of: store.sessionRequested) { _, _ in openPendingSession() }
            .onChange(of: store.quickAction) { _, _ in openPendingQuickAction() }
            #if !DEEP_NO_SCREEN_TIME
            .onChange(of: screenTime.authorizationStatus) { previous, current in
                if previous == .approved && current != .approved { blocking.forgetRevokedSelection() }
                FocusUpkeep.syncBlocking()
            }
            .onChange(of: blocking.selection) { _, _ in FocusUpkeep.syncBlocking() }
            .onChange(of: blocking.tracking) { _, _ in FocusUpkeep.syncBlocking() }
            .onChange(of: blocking.enabled) { _, _ in FocusUpkeep.syncBlocking() }
            #endif
            .onChange(of: incomingURL) { _, _ in openPendingURL() }
            .onChange(of: notifications.openedPickupID) { _, _ in openPendingPickup() }
            .onChange(of: pickupEntries) { _, _ in syncPickups() }
            .onChange(of: store.loadFailed) { _, failed in
                if !failed {
                    if store.journal.active != nil { tab = .focus }
                    syncPickups()
                    openPendingSession()
                    openPendingPickup()
                    openPendingURL()
                    openPendingQuickAction()
                }
            }
            .sheet(item: $linkedTask) { task in
                TaskDetailsSheet(taskID: task.id, openFocus: {
                    linkedTask = nil
                    tab = .focus
                })
            }
    }

    var body: some View {
        navigation
            .onAppear {
                if !opened {
                    if store.journal.active != nil {
                        tab = .focus
                    } else if let id = InterruptedHistoryEdit.entry(in: store.journal) {
                        tab = .history
                        historyPath = [id]
                    }
                    opened = true
                }
                reconcile()
                planning.refresh(store)
                openPendingURL()
                openPendingSession()
                openPendingPickup()
                openPendingQuickAction()
                syncPickups()
            }
            #if !DEEP_NO_SCREEN_TIME
            .task(id: store.journal.active) {
                // Foreground expiry does not mutate the persisted clock. Release
                // shields here as well as from the independent background monitor.
                guard case let .running(deadline) = store.journal.active?.clock else { return }
                let remaining = deadline.timeIntervalSinceNow
                if remaining > 0 {
                    do { try await Task.sleep(for: .seconds(remaining)) }
                    catch { return }
                }
                FocusUpkeep.syncBlocking()
            }
            #endif
            .onChange(of: store.journal.active) { _, _ in reconcile() }
            .onChange(of: store.journal.tasks) { _, _ in planning.refresh(store) }
            .onChange(of: store.journal.active?.taskID) { _, _ in planning.refresh(store) }
            .onChange(of: store.journal.reminders?.listID) { _, _ in planning.refresh(store) }
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
                if scenePhase == .active { planning.refresh(store) }
            }
            .onChange(of: alertsEnabled) { _, _ in
                reconcile()
                Task { await RenewalReminder.schedule() }
            }
            #if !DEEP_PERSONAL
            .onChange(of: widgetTitles) { _, _ in store.publishWidget() }
            #endif
            .onChange(of: scenePhase) { _, phase in
                // Leaving the screen: a change still waiting is backed up now.
                if phase != .active { store.backups.flush() }
            }
            .task { await RenewalReminder.schedule() }
            .onChange(of: scenePhase) { _, phase in if phase == .active {
                Task { await RenewalReminder.schedule() }
                if store.loadFailed && store.damagedFile == nil { store.reload() }
                store.retryWidgetIfNeeded()
                reconcile()
                planning.refresh(store)
                openPendingURL()
                openPendingSession()
                openPendingPickup()
                openPendingQuickAction()
                syncPickups()
            } }
            .alert("Deep", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK") { store.message = nil }
            } message: { Text(store.message ?? "") }
    }

    private func openPendingSession() {
        guard opened, scenePhase == .active, !store.loadFailed else { return }
        if store.sessionRequested {
            store.sessionRequested = false
            if store.journal.active != nil {
                linkedTask = nil
                tab = .focus
            }
        }
        guard let id = notifications.openedSessionID else { return }
        notifications.openedSessionID = nil
        guard let focus = store.journal.active, id.isEmpty || id == focus.id else { return }
        linkedTask = nil
        tab = .focus
    }

    private func openPendingPickup() {
        guard opened, scenePhase == .active, !store.loadFailed, let id = notifications.openedPickupID else { return }
        notifications.openedPickupID = nil
        linkedTask = nil
        tab = .history
        guard store.journal.sessions.contains(where: { $0.id == id }) else {
            store.message = "The session for this reminder is no longer in History."
            return
        }
        historyPath = [id]
    }

    private func openPendingQuickAction() {
        guard opened, scenePhase == .active, !store.loadFailed, let action = store.quickAction else { return }
        store.quickAction = nil
        switch action {
        case .start: startFocus()
        case .history:
            linkedTask = nil
            tab = .history
        }
    }

    /// Starts what Siri's Start Focus would. An open session, running or ready
    /// to save, is shown as it is.
    private func startFocus() {
        linkedTask = nil
        store.change { _ = try? $0.perform(.start(title: nil, minutes: nil), at: .now) }
        tab = store.journal.active == nil ? .today : .focus
    }

    private func syncPickups() {
        guard !store.loadFailed else { return }
        SessionSignals.shared.syncPickups(pickupEntries) { store.message = $0 }
    }

    private func openPendingURL() {
        // Cold launches may deliver a link before the window can present a sheet.
        guard opened, scenePhase == .active, !store.loadFailed, let url = incomingURL else { return }
        incomingURL = nil
        if url.isFileURL {
            linkedTask = nil
            tab = .history
            let input = DesktopBackupInput.document(url)
            Task { await store.importBackups([input]) }
            return
        }
        if url == FocusActivity.openFocus {
            linkedTask = nil
            tab = store.journal.active == nil ? .today : .focus
            return
        }
        if url == FocusActivity.startFocus {
            startFocus()
            return
        }
        #if !DEEP_PERSONAL
        if let id = PickupWidgetState.entryID(in: url) {
            linkedTask = nil
            store.change { $0.continueFromWidget(entryID: id, at: .now) }
            if store.journal.active != nil { tab = .focus }
            else if store.journal.sessions.contains(where: { $0.id == id }) {
                tab = .history
                historyPath = [id]
            } else { tab = .today }
            return
        }
        #endif
        guard let id = ReminderTaskURL.taskID(url) else { return }
        if let task = store.journal.tasks.first(where: { $0.id == id }) { linkedTask = task }
        else { store.message = "This task isn’t in this iPhone’s journal." }
    }

    private func reconcile() { FocusUpkeep.reconcile(foreground: scenePhase == .active) }
}

func durationLabel(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
}

func clockDigits(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
    return String(format: "%02d:%02d", s / 60, s % 60)
}
