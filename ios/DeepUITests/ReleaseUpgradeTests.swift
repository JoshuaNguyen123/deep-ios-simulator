import XCTest

final class ReleaseUpgradeTests: XCTestCase {
    func testResumeAndSavePreviousVersionJournal() throws {
        guard let bundle = ProcessInfo.processInfo.environment["DEEP_RELEASE_ID"] else {
            throw XCTSkip("Run with the separately installed Release app and its previous-version journal.")
        }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: bundle)
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10))
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))

        let requestID = try XCTUnwrap(ProcessInfo.processInfo.environment["DEEP_RELEASE_REQUEST"].flatMap(UUID.init(uuidString:)))
        let request = FileManager.default.temporaryDirectory.appendingPathComponent(requestID.uuidString)
        defer { try? FileManager.default.removeItem(at: request) }
        try Data("deepfocus://task?id=A495218E-84A0-4386-8FFE-366A9693ADA5".utf8).write(to: request, options: .atomic)
        confirmOpeningDeepIfRequested()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.navigationBars["Task details"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Revise the methods section"].exists)
        app.buttons["Return to current session"].tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let timer = app.descendants(matching: .any)["session.countdown"]
        let expected = Duration.seconds(1_200).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        XCTAssertEqual(timer.value as? String, expected)

        resume.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        app.buttons["Save for next time"].tap()
        app.terminate()
        app.launch()
        app.tabBars.buttons["History"].tap()
        let entries = app.descendants(matching: .any).matching(identifier: "history.entry")
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.matching(NSPredicate(format: "label CONTAINS %@", "Compare the two measures")).count, 1)
    }
}
