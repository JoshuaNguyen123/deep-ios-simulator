import XCTest

final class LiveActivityTests: XCTestCase {
    func testPasteRepeatedly() {
        continueAfterFailure = true
        let app = XCUIApplication(), exporter = XCUIApplication(bundleIdentifier: "org.example.DeepFixtures")
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var missed = 0
        for round in 1...30 {
            app.launch()
            app.tabBars.buttons["History"].tap()
            exporter.launch()
            exporter.buttons["Copy both backups"].tap()
            _ = exporter.staticTexts["Copied 2 documents"].waitForExistence(timeout: 8)
            app.activate()
            let button = app.buttons["Paste backup"]
            for attempt in 1...4 where !button.exists {
                if attempt > 1 { print("MENU \(round) needed tap \(attempt)") }
                _ = app.buttons["Import Deep backup"].waitForExistence(timeout: 8)
                app.buttons["Import Deep backup"].tap()
                _ = button.waitForExistence(timeout: 4)
            }
            button.tap()
            let allow = system.alerts.buttons["Allow Paste"].firstMatch
            if allow.waitForExistence(timeout: 4) { allow.tap() }
            let shown = app.alerts["Deep"].waitForExistence(timeout: 10)
            if !shown { missed += 1 }
            print("ROUND \(round) \(shown ? "shown" : "MISSED")")
            app.terminate()
        }
        XCTAssertEqual(missed, 0)
    }
}
