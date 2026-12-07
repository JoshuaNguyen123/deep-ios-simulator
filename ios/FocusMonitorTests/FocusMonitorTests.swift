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
#if DEBUG && targetEnvironment(simulator)
import Accessibility

final class FocusAudioGraphTests: XCTestCase {
    @MainActor
    func testAudioGraphUsesActualCalendarDatesWholeDurationsAndQuietDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        calendar.locale = Locale(identifier: "en_US")
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-03T05:00:00Z"))
        let earlier = now.addingTimeInterval(-6 * 86400)
        func entry(_ id: String, _ at: Date, _ seconds: Int) -> FocusEntry {
            FocusEntry(id: id, taskID: nil, title: "Private manuscript", startedAt: at, endedAt: at.addingTimeInterval(Double(seconds)),
                       seconds: seconds, note: "Private editorial instructions")
        }
        let entries = [entry("two", now.addingTimeInterval(-3600), 900), entry("one", earlier, 600)]
        let before = FocusInsights(entries: entries, period: .week, now: now, calendar: calendar)
        let descriptor = FocusTimeChartDescriptor(report: before, calendar: calendar).makeChartDescriptor()
        let axis = try XCTUnwrap(descriptor.xAxis as? AXCategoricalDataAxisDescriptor)
        XCTAssertEqual(axis.categoryOrder.count, 7)
        XCTAssertEqual(Set(axis.categoryOrder).count, 7)
        XCTAssertTrue(axis.categoryOrder.first?.contains("December 27, 2025") == true, axis.categoryOrder.description)
        XCTAssertTrue(axis.categoryOrder.last?.contains("January 2, 2026") == true)
        let y = try XCTUnwrap(descriptor.yAxis)
        XCTAssertEqual(y.valueDescriptionProvider(900), "15 minutes")
        let series = try XCTUnwrap(descriptor.series.first)
        XCTAssertEqual(series.dataPoints.compactMap(\.label), ["1 session", "0 sessions", "0 sessions", "0 sessions", "0 sessions", "0 sessions", "1 session"])
        XCTAssertTrue(descriptor.summary?.contains("25 minutes") == true)
        XCTAssertTrue(descriptor.summary?.contains("2 active days") == true)
        XCTAssertFalse(descriptor.summary?.contains("Private") == true)
        print("SYSTEM_AUDIO_GRAPH", axis.categoryOrder, series.dataPoints.compactMap(\.label), descriptor.summary ?? "")
        let next = FocusInsights(entries: entries, period: .week, now: now.addingTimeInterval(86400), calendar: calendar)
        FocusTimeChartDescriptor(report: next, calendar: calendar).updateChartDescriptor(descriptor)
        let nextDates = try XCTUnwrap(descriptor.xAxis as? AXCategoricalDataAxisDescriptor)
        XCTAssertTrue(nextDates.categoryOrder.last?.contains("January 3, 2026") == true)
        XCTAssertTrue(descriptor.summary?.contains("15 minutes") == true)
        XCTAssertTrue(descriptor.summary?.contains("1 active day") == true)
        XCTAssertEqual(descriptor.series[0].dataPoints.compactMap(\.label).filter { $0 == "1 session" }.count, 1)
    }
}
#endif
