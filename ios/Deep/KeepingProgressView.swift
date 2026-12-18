import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

// Keeping a journal through Deep Personal's seven-day signing cycle
// (Core/KeepingProgress.swift): an automatic copy in a folder the user picks,
// the date this install stops opening, and a reminder before it does.

/// When this install stops opening. Nil for builds with no embedded profile
/// (App Store) and in the simulator.
enum AppSigning {
    static let expires: Date? = {
        #if DEEP_STORE
        // TestFlight and the App Store renew installs themselves; a profile in
        // a store build says nothing about when it stops opening.
        return nil
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return SigningProfile.expirationDate(in: data)
        #endif
    }()

    static func deadline(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).hour().minute())
    }
}

/// The local alert the day before signing runs out. It only goes out when
/// notifications are already allowed: Deep never asks just for this.
enum RenewalReminder {
    static let identifier = "deep.signingRenewal"

    static func schedule(now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let expires = AppSigning.expires,
              let when = RenewalNotice.reminderDate(expires: expires, now: now) else { return }
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional].contains(settings.authorizationStatus) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Renew Deep Personal"
        content.body = "It stops opening \(AppSigning.deadline(expires)). Refresh it in SideStore, or reinstall it over itself with Sideloadly and the same Apple Account. Your journal stays."
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }
}

@MainActor
final class AutoBackup: ObservableObject {
    @Published private(set) var folderName: String?
    @Published private(set) var lastSaved: Date?
    @Published private(set) var problem: String?

    private let defaults: UserDefaults
    private var pending: Journal?
    private var waiting: Task<Void, Never>?
    private static let bookmarkKey = "deep.autoBackup.bookmark"
    private static let folderKey = "deep.autoBackup.folder"
    private static let savedKey = "deep.autoBackup.saved"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folderName = defaults.string(forKey: Self.folderKey)
        lastSaved = defaults.object(forKey: Self.savedKey) as? Date
    }

    var isOn: Bool { defaults.data(forKey: Self.bookmarkKey) != nil }

    /// Keeps access to the folder the user picked, then saves a first copy.
    func choose(_ folder: URL, journal: Journal) {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: Self.bookmarkKey)
            defaults.set(folder.lastPathComponent, forKey: Self.folderKey)
            folderName = folder.lastPathComponent
            problem = nil
            saveNow(journal)
        } catch {
            problem = "Deep couldn’t keep access to that folder. Choose another one."
        }
    }

    /// Stops saving. Copies already in the folder stay there.
    func turnOff() {
        waiting?.cancel()
        pending = nil
        for key in [Self.bookmarkKey, Self.folderKey, Self.savedKey] { defaults.removeObject(forKey: key) }
        folderName = nil
        lastSaved = nil
        problem = nil
    }

    /// After a change, waits a moment for more, then saves once.
    func schedule(_ journal: Journal) {
        guard isOn else { return }
        pending = journal
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func saveNow(_ journal: Journal) {
        guard isOn else { return }
        pending = journal
        flush()
    }

    /// Saves a waiting change now: Deep is about to leave the screen. The
    /// file work runs off the main thread, since a Files provider (iCloud
    /// Drive above all) can be slow to hand over a folder; iOS is asked for a
    /// little time to finish it when Deep is leaving the screen. Writes run
    /// one after another, so an older copy never lands after a newer one.
    func flush() {
        waiting?.cancel()
        waiting = nil
        guard let journal = pending, let bookmark = defaults.data(forKey: Self.bookmarkKey) else { return }
        pending = nil
        guard AutoBackupPlan.worthSaving(journal) else { return }
        let now = Date()
        let data: Data
        do {
            data = try JournalExportFormat.journal.data(from: journal, at: now)
        } catch {
            problem = Self.failure
            return
        }
        let previous = writing
        let background = UIApplication.shared.beginBackgroundTask(withName: "Deep backup")
        writing = Task.detached(priority: .utility) { [weak self] in
            _ = await previous?.value
            let result = Result { try AutoBackupWriter.write(data, bookmark: bookmark, at: now) }
            await self?.finished(result, at: now)
            if background != .invalid {
                await MainActor.run { UIApplication.shared.endBackgroundTask(background) }
            }
        }
    }

    private var writing: Task<Void, Never>?
    private static let failure = "The last automatic backup couldn’t be saved. Check the folder in Files, or choose it again."

    private func finished(_ result: Result<Data?, Error>, at date: Date) {
        // Turned off while the copy was being written: leave the state off.
        guard isOn else { return }
        switch result {
        case .success(let refreshed):
            if let refreshed { defaults.set(refreshed, forKey: Self.bookmarkKey) }
            defaults.set(date, forKey: Self.savedKey)
            lastSaved = date
            problem = nil
        case .failure:
            problem = Self.failure
        }
    }
}

/// The file work, away from any view. Returns a fresh bookmark when the old
/// one has gone stale (the folder moved or was renamed).
enum AutoBackupWriter {
    static func write(_ data: Data, bookmark: Data, at date: Date) throws -> Data? {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard folder.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
        defer { folder.stopAccessingSecurityScopedResource() }

        // Files in iCloud Drive and other providers are written through a
        // coordinator, so the provider sees a whole file, never half of one.
        let target = folder.appendingPathComponent(AutoBackupPlan.fileName(on: date))
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }

        if let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            for name in AutoBackupPlan.expired(names) {
                NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(name),
                                               options: .forDeleting, error: nil) { url in
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        return stale ? try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) : nil
    }
}

/// Today's row in the last two days before signing runs out.
struct RenewalRow: View {
    let expires: Date

    var body: some View {
        NavigationLink {
            KeepingProgressView()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label("Renew Deep by \(AppSigning.deadline(expires))", systemImage: "arrow.clockwise.circle")
                    .font(.headline)
                Text("Refresh it in SideStore, or reinstall it with Sideloadly. Your journal stays.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("today.renew")
    }
}

/// Today's invitation to turn on automatic backups, once there is
/// something worth keeping. Swipe to hide it for good.
struct BackupInvitationRow: View {
    let hide: () -> Void

    var body: some View {
        NavigationLink {
            KeepingProgressView()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label("Keep your progress safe", systemImage: "externaldrive.badge.icloud")
                    .font(.headline)
                Text("Save a copy of your journal to iCloud Drive automatically.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("today.backupInvitation")
        .keepsOwnSwipe()
        .swipeActions { Button("Hide") { hide() } }
        .accessibilityAction(named: "Hide") { hide() }
    }
}

struct KeepingProgressView: View {
    @EnvironmentObject private var store: JournalStore
    @State private var choosing = false

    var body: some View {
        BackupSettings(backups: store.backups, choosing: $choosing)
            .navigationTitle("Keep your progress")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $choosing) {
                FolderPicker { folder in
                    choosing = false
                    if let folder { store.backups.choose(folder, journal: store.journal) }
                }
                .ignoresSafeArea()
            }
    }
}

private struct BackupSettings: View {
    @EnvironmentObject private var store: JournalStore
    @ObservedObject var backups: AutoBackup
    @Binding var choosing: Bool

    var body: some View {
        List {
            Section {
                if let folder = backups.folderName {
                    LabeledContent("Folder", value: folder)
                    LabeledContent("Last copy") {
                        if let saved = backups.lastSaved {
                            Text(saved, format: .relative(presentation: .named))
                        } else {
                            Text("Not yet")
                        }
                    }
                    Button { backups.saveNow(store.journal) } label: {
                        InsightActionLabel("Back up now", symbol: "arrow.up.doc")
                    }
                    .accessibilityIdentifier("backup.now")
                    Button { choosing = true } label: {
                        InsightActionLabel("Choose another folder", symbol: "folder")
                    }
                    Button("Turn off automatic backup", role: .destructive) { backups.turnOff() }
                } else {
                    Button { choosing = true } label: {
                        InsightActionLabel("Choose a folder", symbol: "folder.badge.plus")
                    }
                    .accessibilityIdentifier("backup.choose")
                }
                if let problem = backups.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            } header: {
                Text("Automatic backup")
            } footer: {
                Text("Pick a folder in iCloud Drive and Deep saves a copy of your journal there after each change: one file a day, the last 14 days kept. The copy stays even if Deep is deleted. Bring it back with History → Data & privacy → Restore from file. The file contains readable private text, like an export.")
            }

            if let expires = AppSigning.expires {
                Section {
                    LabeledContent("Opens until", value: expires.formatted(date: .abbreviated, time: .shortened))
                } header: {
                    Text("This install")
                } footer: {
                    Text("Before then, refresh Deep in SideStore, or connect your iPhone to your PC and reinstall Deep-Personal.ipa with Sideloadly, using the same Apple Account. A newer build from Updates renews it just the same. Don’t delete Deep first: installing over it keeps your journal. With notifications on, Deep reminds you the day before.")
                }
            }

            #if DEEP_PERSONAL && !DEEP_STORE
            UpdateSection()
            #endif
        }
    }
}

#if DEEP_PERSONAL && !DEEP_STORE
/// Asks GitHub for the newest Deep Personal build, and only when the user
/// taps Check for updates. Nothing is downloaded or installed here: iOS
/// doesn't let a sideloaded app replace itself, so the new build goes in
/// from SideStore, or from the PC with Sideloadly, over this one, like a
/// renewal.
@MainActor
final class PersonalUpdates: ObservableObject {
    enum State: Equatable {
        case idle, checking, current, failed
        case available(PersonalRelease)
    }

    @Published private(set) var state: State = .idle
    let installed = PersonalRelease.installedBuild(
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)

    func check() async {
        state = .checking
        var request = URLRequest(url: PersonalRelease.latestURL,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let release = PersonalRelease(json: data) else {
                state = .failed
                return
            }
            state = release.isNewer(than: installed) ? .available(release) : .current
        } catch {
            state = .failed
        }
    }
}

private struct UpdateSection: View {
    @StateObject private var updates = PersonalUpdates()
    @State private var copiedSource = false

    var body: some View {
        Section {
            LabeledContent("This build", value: updates.installed.map { "Build \($0)" } ?? "Built locally")
            switch updates.state {
            case .idle:
                checkButton("Check for updates")
            case .checking:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Checking…").foregroundStyle(.secondary)
                }
            case .current:
                Label("This is the newest build", systemImage: "checkmark.circle")
                checkButton("Check again")
            case .available(let release):
                Label("Build \(release.build) is ready", systemImage: "sparkles")
                    .accessibilityIdentifier("updates.available")
                Link(destination: release.page) {
                    InsightActionLabel("Open the download page", symbol: "safari")
                }
                ShareLink(item: release.page) {
                    InsightActionLabel("Send the link to your PC", symbol: "square.and.arrow.up")
                }
            case .failed:
                Label("GitHub couldn’t be reached.", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.secondary)
                checkButton("Try again")
                Link(destination: PersonalRelease.pageURL) {
                    InsightActionLabel("Open the download page", symbol: "safari")
                }
            }
            Button {
                UIPasteboard.general.url = PersonalRelease.sourceURL
                copiedSource = true
            } label: {
                InsightActionLabel(LocalizedStringKey(copiedSource ? "SideStore link copied" : "Copy the SideStore source link"),
                                   symbol: copiedSource ? "checkmark" : "doc.on.doc")
            }
            .accessibilityIdentifier("updates.copySource")
            .accessibilityHint("Add it in SideStore under Sources to install and update Deep on this iPhone")
        } header: {
            Text("Updates")
        } footer: {
            Text("Deep asks GitHub only when you tap Check. Installed with SideStore? Update Deep there. Otherwise, on your PC, download Deep-Personal.ipa from the page and install it over Deep with Sideloadly and the same Apple Account, as when renewing. Your journal stays, and the seven days start again.")
        }
    }

    private func checkButton(_ title: LocalizedStringKey) -> some View {
        Button { Task { await updates.check() } } label: {
            InsightActionLabel(title, symbol: "arrow.triangle.2.circlepath")
        }
        .accessibilityIdentifier("updates.check")
    }
}
#endif

/// The Files folder browser. Opening a folder, not a copy of it, is what lets
/// Deep write there again later.
private struct FolderPicker: UIViewControllerRepresentable {
    let completion: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    @MainActor final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: (URL?) -> Void

        init(_ completion: @escaping (URL?) -> Void) { self.completion = completion }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            completion(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            completion(nil)
        }
    }
}

/// Today's renewal row, in the last two days before signing runs out.
/// Builds without an embedded profile never show it.
struct TodayRenewalSection: View {
    let now: Date

    var body: some View {
        if let expires = AppSigning.expires, RenewalNotice.showsWarning(expires: expires, now: now) {
            Section { RenewalRow(expires: expires) }
        }
    }
}

/// Today's invitation to turn on automatic backup, once there's a saved
/// session, until it's taken up or hidden.
struct TodayBackupInvitation: View {
    @ObservedObject var backups: AutoBackup
    let hasProgress: Bool
    @AppStorage("deep.backupInvitationHidden") private var invitationHidden = false

    var body: some View {
        if backups.folderName == nil, hasProgress, !invitationHidden {
            Section { BackupInvitationRow { invitationHidden = true } }
        }
    }
}
