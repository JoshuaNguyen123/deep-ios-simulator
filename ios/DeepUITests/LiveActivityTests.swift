import XCTest

final class LiveActivityTests: XCTestCase {
    func testPasteRepeatedly() {
        continueAfterFailure = true
        let app = XCUIApplication(), exporter = XCUIApplication(bundleIdentifier: "org.example.DeepFixtures")
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var missed = 0
        for round in 1...24 {
            app.launch()
            app.tabBars.buttons["History"].tap()
            exporter.launch()
            exporter.buttons["Copy both backups"].tap()
            _ = exporter.staticTexts["Copied 2 documents"].waitForExistence(timeout: 8)
            app.activate()
            app.buttons["Import Deep backup"].tap()
            let button = app.buttons["Paste backup"]
            _ = button.waitForExistence(timeout: 8)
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
