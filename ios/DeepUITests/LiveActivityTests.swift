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
