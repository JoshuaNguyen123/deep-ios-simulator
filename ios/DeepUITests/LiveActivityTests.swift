import UIKit
import XCTest

/// Uses the real Live Activity, so it also covers how an intent reaches the
/// journal while Deep is in the background.
final class LiveActivityTests: XCTestCase {
    func testLockScreenButtonsControlTheSession() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test pulls down Notification Center on a disposable simulator.")
        #else
        continueAfterFailure = false
        if XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let start = app.buttons["Free focus, 25 minutes"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home)
        openNotificationCenter(system)
        let pause = system.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 15), system.debugDescription)
        photograph("Live Activity running")
        pause.tap()
        XCTAssertTrue(system.buttons["Resume"].waitForExistence(timeout: 20), system.debugDescription)
        // A tap while the card is still animating to its paused layout is lost.
        Thread.sleep(forTimeInterval: 3)
        photograph("Live Activity paused")
        system.buttons["Add 5 minutes"].tap()
        // Wait for the card itself. Opening Deep right after the tap can cancel it.
        let longer = system.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "(?s).*\\b2[6-9]:[0-5][0-9].*")).firstMatch
        XCTAssertTrue(longer.waitForExistence(timeout: 20), system.debugDescription)
        photograph("Live Activity extended")

        app.activate()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), app.debugDescription)
        // More than the original 25 minutes can only come from the added five.
        let timer = app.descendants(matching: .any)["session.countdown"]
        let extended = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let words = (timer.value as? String ?? "").split(separator: " ")
            return words.count > 1 && words[1].hasPrefix("minute") && (Int(words[0]) ?? 0) >= 26
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [extended], timeout: 10), .completed, app.debugDescription)
        photograph("Timer after the Live Activity buttons")
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        XCTAssertTrue(app.buttons["Save for next time"].waitForExistence(timeout: 10))
        photograph("Review after the Live Activity")
        #endif
    }

    func testHomeScreenActionsAndStartWidgetLink() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test uses the Home Screen of a disposable simulator.")
        #else
        continueAfterFailure = false
        if XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Free focus, 25 minutes"].waitForExistence(timeout: 15))

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func choose(_ action: String) {
            XCUIDevice.shared.press(.home)
            let icon = system.icons["Deep"].firstMatch
            XCTAssertTrue(icon.waitForExistence(timeout: 10), system.debugDescription)
            for _ in 0..<3 where !icon.isHittable { system.swipeLeft() }
            icon.press(forDuration: 1.3)
            let button = system.buttons[action].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), system.debugDescription)
            photograph("Home Screen actions")
            button.tap()
        }
        choose("History")
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 15), app.debugDescription)
        choose("Start Focus")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10))
        // The widget must return to an open session, not start another one.
        app.buttons["Back to Today"].tap()
        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 10))
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        try followStartLink(in: app, to: app.descendants(matching: .any)["session.countdown"])
        XCTAssertTrue(app.buttons["Resume"].exists)

        // With nothing open, the widget's link starts a session.
        app.terminate()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.buttons["Free focus, 25 minutes"].waitForExistence(timeout: 15))
        try followStartLink(in: app, to: app.buttons["Pause"])
        app.terminate()

        // A cold launch from the icon carries the action with the new scene.
        choose("History")
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 20), app.debugDescription)
        app.terminate()
        #endif
    }

    /// Opens the link from another app, as the widget does. On iOS 18
    /// XCUIApplication.open restarts Deep and drops the link.
    private func followStartLink(in app: XCUIApplication, to destination: XCUIElement) throws {
        XCUIApplication(bundleIdentifier: try XCTUnwrap(Bundle.main.bundleIdentifier)).activate()
        Thread.sleep(forTimeInterval: 2)
        UIApplication.shared.open(try XCTUnwrap(URL(string: "deepfocus://start")), options: [:], completionHandler: nil)
        waitForDeepLink(in: app, destination: destination)
    }

    private func openNotificationCenter(_ system: XCUIApplication) {
        let top = system.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.005))
        let bottom = system.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.85))
        top.press(forDuration: 0.1, thenDragTo: bottom)
    }

    private func photograph(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
