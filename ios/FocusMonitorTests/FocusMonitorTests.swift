import DeviceActivity
import FamilyControls
import ManagedSettings
import XCTest
#if DEBUG
@testable import Deep
#endif

final class FocusMonitorTests: XCTestCase {
    func testMonitorRecognizesOnlyTheCurrentOwnerInTheHostAppGroup() throws {
        let lease = try FocusShieldStore.lease()
        let owner = FocusShieldStore.activityPrefix + UUID().uuidString
        try lease.install(owner: owner) {}
        defer { try? lease.release(owner: owner) {} }

        let monitor = FocusMonitor()
        monitor.intervalDidStart(for: DeviceActivityName(owner))
        XCTAssertTrue(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName("other.activity"))
        XCTAssertTrue(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName(FocusShieldStore.activityPrefix + "stale"))
        XCTAssertTrue(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName(owner))
        XCTAssertFalse(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName(owner))
        XCTAssertFalse(lease.hasOwner)
    }

    func testFutureReleaseStartsOnlyForItsOwnRegistration() throws {
        let lease = try FocusShieldStore.lease()
        let owner = FocusShieldStore.releaseAtStartPrefix + UUID().uuidString
        try lease.install(owner: owner) {}
        defer { try? lease.release(owner: owner) {} }
        let monitor = FocusMonitor()
        monitor.intervalDidStart(for: DeviceActivityName(FocusShieldStore.releaseAtStartPrefix + "old"))
        XCTAssertTrue(lease.hasOwner)
        monitor.intervalDidStart(for: DeviceActivityName(owner))
        XCTAssertFalse(lease.hasOwner)
    }

    func testMonitorClearsOnlyDeepSettingsWhenTheSimulatorAcceptsShieldWrites() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test sets a temporary web restriction on a disposable simulator.")
        #else
        let lease = try FocusShieldStore.lease()
        let owner = FocusShieldStore.activityPrefix + UUID().uuidString
        let deep = FocusShieldStore.settings
        let other = ManagedSettingsStore(named: .init("deep.monitor-test"))
        let shield = ShieldSettings.ActivityCategoryPolicy<WebDomain>.all(except: [])
        defer {
            deep.clearAllSettings()
            other.clearAllSettings()
            try? lease.release(owner: owner) {}
        }
        try lease.install(owner: owner) { deep.shield.webDomainCategories = shield }
        other.shield.webDomainCategories = shield
        guard deep.shield.webDomainCategories == shield, other.shield.webDomainCategories == shield else {
            throw XCTSkip("The simulator did not retain the temporary Managed Settings shield.")
        }

        let monitor = FocusMonitor()
        monitor.intervalDidEnd(for: DeviceActivityName(FocusShieldStore.activityPrefix + "stale"))
        XCTAssertEqual(deep.shield.webDomainCategories, shield)
        monitor.intervalDidEnd(for: DeviceActivityName(owner))
        XCTAssertNil(deep.shield.webDomainCategories)
        XCTAssertEqual(other.shield.webDomainCategories, shield)
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    func testHostReleasesAnInterruptedBlockWhenScreenTimeAccessIsGone() throws {
        let lease = try FocusShieldStore.lease()
        let owner = FocusShieldStore.activityPrefix + UUID().uuidString
        let deep = FocusShieldStore.settings
        let other = ManagedSettingsStore(named: .init("deep.other-host-test"))
        let shield = ShieldSettings.ActivityCategoryPolicy<WebDomain>.all(except: [])
        let defaults = UserDefaults.standard
        let previousOptIn = defaults.object(forKey: "deep.shieldEnabled")
        let previousMarker = defaults.object(forKey: "deep.shieldMayBeActive")
        defer {
            deep.clearAllSettings()
            other.clearAllSettings()
            defaults.set(previousOptIn, forKey: "deep.shieldEnabled")
            defaults.set(previousMarker, forKey: "deep.shieldMayBeActive")
            try? lease.release(owner: owner) {}
        }
        try lease.install(owner: owner) { deep.shield.webDomainCategories = shield }
        other.shield.webDomainCategories = shield
        guard deep.shield.webDomainCategories == shield, other.shield.webDomainCategories == shield else {
            throw XCTSkip("The simulator did not retain the temporary settings.")
        }
        let task = Deep.FocusTask(id: "read", title: "Read", day: nil, minutes: 25, steps: [], done: false)
        let focus = Deep.ActiveFocus(task: task, now: Date())
        let blocking = Deep.AppBlocking()
        blocking.setEnabled(true)
        blocking.sync(focus, authorized: false)

        XCTAssertFalse(lease.hasOwner)
        XCTAssertNil(deep.shield.webDomainCategories)
        XCTAssertEqual(other.shield.webDomainCategories, shield)
        XCTAssertNil(blocking.armedFocus)
        XCTAssertTrue(blocking.problem?.contains("Screen Time access") == true)
    }
    #endif

    @MainActor
    func testSystemDeliveryOfShortIntervalWhenTheSimulatorSupportsIt() async throws {
        let lease = try FocusShieldStore.lease()
        let center = DeviceActivityCenter()
        let now = Date()
        let window = try XCTUnwrap(FocusShieldWindow(deadline: now.addingTimeInterval(60), at: now))
        let plan = try XCTUnwrap(window.registration(at: now))
        let prefix = plan.releasesAtStart ? FocusShieldStore.releaseAtStartPrefix : FocusShieldStore.activityPrefix
        let owner = prefix + UUID().uuidString
        let activity = DeviceActivityName(owner)
        let authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        do {
            try center.startMonitoring(activity, during: plan.schedule)
        } catch {
            if !authorized {
                let nativeError = error as NSError
                throw XCTSkip("Simulator declined an unauthorized Device Activity registration (\(nativeError.domain), \(nativeError.code)).")
            }
            throw error
        }
        let deep = FocusShieldStore.settings
        let control = ManagedSettingsStore(named: .init("deep.system-callback-test"))
        let shield = ShieldSettings.ActivityCategoryPolicy<WebDomain>.all(except: [])
        defer {
            center.stopMonitoring([activity])
            deep.clearAllSettings()
            control.clearAllSettings()
            try? lease.release(owner: owner) {}
        }
        // The installed extension receives this callback from iOS independently.
        // Use two named web settings to observe what it actually releases.
        try lease.install(owner: owner) { deep.shield.webDomainCategories = shield }
        control.shield.webDomainCategories = shield
        let settingsRetained = deep.shield.webDomainCategories == shield && control.shield.webDomainCategories == shield
        let timeout = window.deadline.addingTimeInterval(40)
        while lease.hasOwner && Date() < timeout {
            try await Task.sleep(for: .seconds(1))
        }
        if lease.hasOwner && !authorized {
            throw XCTSkip("Simulator accepted the schedule without Screen Time authorization and delivered no end callback within the observation window.")
        }
        XCTAssertFalse(lease.hasOwner, "The installed monitor did not release the owner at the focus deadline.")
        XCTAssertGreaterThanOrEqual(Date(), window.deadline.addingTimeInterval(-1))
        if settingsRetained {
            XCTAssertNil(deep.shield.webDomainCategories)
            XCTAssertEqual(control.shield.webDomainCategories, shield)
            print("System callback cleared Deep’s test web restriction and preserved the independent store.")
        }
    }
}

#if targetEnvironment(simulator) && DEBUG
final class DesktopJournalImportTests: XCTestCase {
    @MainActor
    func testLargeImportPreservesLiveEditsAndTheRunningTimer() async throws {
        let key = UUID().uuidString
        let previous = ProcessInfo.processInfo.environment["DEEP_UI_TEST_JOURNAL"]
        setenv("DEEP_UI_TEST_JOURNAL", key, 1)
        defer {
            if let previous { setenv("DEEP_UI_TEST_JOURNAL", previous, 1) } else { unsetenv("DEEP_UI_TEST_JOURNAL") }
            try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(key))
        }
        let store = JournalStore()
        let now = Date()
        XCTAssertTrue(store.change { journal in
            journal.addTask(title: "Draft the introduction", minutes: 25, steps: [], startImmediately: true, now: now)
            journal.sessions.append(FocusEntry(id:"desktop-0",taskID:nil,title:"Source note",startedAt:now.addingTimeInterval(-3600),
                                              endedAt:now.addingTimeInterval(-3000),seconds:600,note:"Initial local wording"))
        })
        let activeID = try XCTUnwrap(store.journal.active?.id)
        let records = (0..<40000).map { i in
            #"{"id":"desktop-\#(i)","task":"Writing — Field study","startedAt":\#(1700000000000+i*3600000),"durationSeconds":600,"subject":"Writing","mood":7,"interruptions":1}"#
        }
        let data = Data(("{\"version\":3,\"dailyItems\":[],\"sessions\":[" + records.joined(separator:",") + "]}").utf8)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(key).appendingPathComponent("desktop.json")
        try data.write(to:file)
        let started = ProcessInfo.processInfo.systemUptime
        let importer = Task { await store.importBackup(file) }
        let due = Date().addingTimeInterval(5)
        while !store.importing && Date() < due { await Task.yield() }
        XCTAssertTrue(store.importing)
        var edits = 0
        for i in 1...5 {
            try await Task.sleep(nanoseconds:35_000_000)
            guard store.importing else { break }
            XCTAssertTrue(store.change { $0.updateSessionNote(id:"desktop-0",note:"Local revision \(i)") })
            edits += 1
        }
        await importer.value
        print("LIVE_IMPORT:",data.count,"file bytes;",edits,"saved edits during preparation;",ProcessInfo.processInfo.systemUptime-started,"seconds")
        XCTAssertGreaterThan(edits,0)
        XCTAssertEqual(store.journal.sessions.count,40000)
        XCTAssertEqual(store.journal.active?.id,activeID)
        XCTAssertTrue(store.message?.contains("Updated desktop details for 1 saved session") == true)
        store.reload()
        let old = try XCTUnwrap(store.journal.sessions.first { $0.id=="desktop-0" })
        XCTAssertEqual(old.note,"Local revision \(edits)")
        XCTAssertEqual(old.desktopContext?.mood,7)
        XCTAssertEqual(old.desktopContext?.interruptions,1)
        await store.importBackup(file)
        XCTAssertEqual(store.journal.sessions.count,40000)
        XCTAssertEqual(store.message,"Your journal is up to date with this backup.")
    }
}
#endif
