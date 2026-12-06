import DeviceActivity
import FamilyControls
import ManagedSettings
import XCTest

final class FocusMonitorTests: XCTestCase {
    func testMonitorRecognizesOnlyTheCurrentOwnerInTheHostAppGroup() throws {
        let lease = try FocusShieldStore.lease()
        let owner = FocusShieldStore.activityPrefix + UUID().uuidString
        try lease.install(owner: owner) {}
        defer { try? lease.release(owner: owner) {} }

        let monitor = FocusMonitor()
        monitor.intervalDidEnd(for: DeviceActivityName("other.activity"))
        XCTAssertTrue(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName(FocusShieldStore.activityPrefix + "stale"))
        XCTAssertTrue(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName(owner))
        XCTAssertFalse(lease.hasOwner)
        monitor.intervalDidEnd(for: DeviceActivityName(owner))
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

    @MainActor
    func testSystemDeliveryOfShortIntervalWhenTheSimulatorSupportsIt() async throws {
        let lease = try FocusShieldStore.lease()
        let center = DeviceActivityCenter()
        let owner = FocusShieldStore.activityPrefix + UUID().uuidString
        let activity = DeviceActivityName(owner)
        let now = Date()
        let window = try XCTUnwrap(FocusShieldWindow(deadline: now.addingTimeInterval(60), at: now))
        let authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        do {
            try center.startMonitoring(activity, during: window.schedule)
        } catch {
            if !authorized {
                let nativeError = error as NSError
                throw XCTSkip("Simulator declined an unauthorized Device Activity registration (\(nativeError.domain), \(nativeError.code)).")
            }
            throw error
        }
        defer {
            center.stopMonitoring([activity])
            try? lease.release(owner: owner) {}
        }
        // Only the owner marker is installed. The installed extension receives
        // the OS callback independently. This probe applies no app restrictions.
        try lease.install(owner: owner) {}
        let timeout = window.deadline.addingTimeInterval(40)
        while lease.hasOwner && Date() < timeout {
            try await Task.sleep(for: .seconds(1))
        }
        if lease.hasOwner && !authorized {
            throw XCTSkip("Simulator accepted the schedule without Screen Time authorization and delivered no end callback within the observation window.")
        }
        XCTAssertFalse(lease.hasOwner, "The installed monitor did not release the owner at the focus deadline.")
        XCTAssertGreaterThanOrEqual(Date(), window.deadline.addingTimeInterval(-1))
    }
}
