import XCTest
@testable import DeepCore

final class FocusShieldLeaseTests: XCTestCase {
    private func withDirectory(_ run: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(directory)
    }

    func testOldAndDuplicateCallbacksLeaveNewBlockIntact() throws {
        try withDirectory { directory in
            let host = FocusShieldLease(directory: directory)
            let monitor = FocusShieldLease(directory: directory)
            var shields: String?
            try host.install(owner: "first") { shields = "first selection" }
            try host.install(owner: "second") { shields = "new selection" }
            try monitor.release(owner: "first") { XCTFail("Old callback cleared current block") }
            XCTAssertEqual(shields, "new selection")
            try monitor.release(owner: "second") { shields = nil }
            XCTAssertNil(shields)
            try monitor.release(owner: "second") { XCTFail("Duplicate callback cleared the store") }
        }
    }

    func testPauseClearsAndInvalidatesBeforeResume() throws {
        try withDirectory { directory in
            let lease = FocusShieldLease(directory: directory)
            var count = 0
            try lease.install(owner: "running") {}
            try lease.release(owner: nil) { count += 1 }
            try lease.release(owner: "running") { XCTFail("Already released on pause") }
            try lease.install(owner: "resumed") {}
            try lease.release(owner: "running") { XCTFail("Delayed callback crossed resume") }
            try lease.release(owner: "resumed") { count += 1 }
            XCTAssertEqual(count, 2)
        }
    }

    func testSharedContainerFailureNeverAppliesShield() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try FocusShieldLease(directory: missing).install(owner: "block") {
            XCTFail("Cannot safely apply without background release ownership")
        })
    }

    func testColdLaunchCanDiscoverOwnershipLeftByAnotherProcess() throws {
        try withDirectory { directory in
            let firstHost = FocusShieldLease(directory: directory)
            XCTAssertFalse(firstHost.hasOwner)
            try firstHost.install(owner: "active") {}
            let relaunchedHost = FocusShieldLease(directory: directory)
            XCTAssertTrue(relaunchedHost.hasOwner)
            try relaunchedHost.release(owner: nil) {}
            XCTAssertFalse(firstHost.hasOwner)
        }
    }
}
