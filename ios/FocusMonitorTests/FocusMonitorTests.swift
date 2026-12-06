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
    func testTheRealPickerSelectionTracksPauseResumeAndSystemExpiry() async throws {
        let blocking = Deep.AppBlocking()
        let selected = blocking.selection
        guard blocking.enabled, !selected.categoryTokens.isEmpty else {
            throw XCTSkip("No Apple category selection was saved by the preceding consent test.")
        }
        let grant = AuthorizationCenter.shared
        if grant.authorizationStatus != .approved { try await grant.requestAuthorization(for: .individual) }
        XCTAssertEqual(grant.authorizationStatus, .approved)
        let store = FocusShieldStore.settings
        let other = ManagedSettingsStore(named: .init("deep.real-selection-control"))
        let control = ShieldSettings.ActivityCategoryPolicy<WebDomain>.all(except: [])
        let apps = ShieldSettings.ActivityCategoryPolicy<ManagedSettings.Application>.specific(selected.categoryTokens)
        let sites = ShieldSettings.ActivityCategoryPolicy<WebDomain>.specific(selected.categoryTokens)
        let lease = try FocusShieldStore.lease()
        let task = Deep.FocusTask(id: "writing", title: "Write", day: nil, minutes: 1, steps: [], done: false)
        var journal = Deep.Journal()
        journal.active = Deep.ActiveFocus(task: task, now: Date())
        defer {
            blocking.sync(nil, authorized: true)
            other.clearAllSettings()
        }
        other.shield.webDomainCategories = control
        blocking.sync(journal.active, authorized: true)
        XCTAssertNil(blocking.problem)
        XCTAssertTrue(lease.hasOwner)
        XCTAssertEqual(store.shield.applicationCategories, apps)
        XCTAssertEqual(store.shield.webDomainCategories, sites)
        journal.pauseOrResume(at: .now)
        blocking.sync(journal.active, authorized: true)
        XCTAssertNil(store.shield.applicationCategories)
        XCTAssertNil(store.shield.webDomainCategories)
        XCTAssertFalse(lease.hasOwner)
        XCTAssertEqual(other.shield.webDomainCategories, control)
        journal.pauseOrResume(at: .now)
        blocking.sync(journal.active, authorized: true)
        XCTAssertEqual(store.shield.applicationCategories, apps)
        XCTAssertEqual(store.shield.webDomainCategories, sites)
        XCTAssertTrue(lease.hasOwner)
        let active = try XCTUnwrap(journal.active)
        let deadline = Date().addingTimeInterval(active.remaining(at: Date()))
        while lease.hasOwner && Date() < deadline.addingTimeInterval(40) {
            try await Task.sleep(for: .seconds(1))
        }
        XCTAssertFalse(lease.hasOwner)
        XCTAssertGreaterThanOrEqual(Date(), deadline.addingTimeInterval(-2))
        XCTAssertNil(store.shield.applicationCategories)
        XCTAssertNil(store.shield.webDomainCategories)
        XCTAssertEqual(other.shield.webDomainCategories, control)
    }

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
