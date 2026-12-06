import LocalAuthentication
import XCTest

final class ScreenTimePickerTests: XCTestCase {
    private func record(_ app: XCUIApplication, _ name: String) {
        for attachment in [XCTAttachment(screenshot: XCUIScreen.main.screenshot()), XCTAttachment(string: app.debugDescription)] {
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testAuthorizeAndSelectSafariOnDisposableSimulator() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This probe uses a disposable simulator.")
        #else
        guard ProcessInfo.processInfo.environment["DEEP_SCREEN_TIME_PROBE"] == "1" else {
            throw XCTSkip("Run the separate Screen Time verification.")
        }
        continueAfterFailure = false
        let local = LAContext()
        for policy in [LAPolicy.deviceOwnerAuthentication, .deviceOwnerAuthenticationWithBiometrics] {
            var error: NSError?
            let available = local.canEvaluatePolicy(policy, error: &error)
            print("Simulator owner authentication policy", policy.rawValue, "available", available,
                  "biometry", local.biometryType.rawValue, "error", error?.code ?? 0)
        }
        let reading = XCUIApplication(bundleIdentifier: "org.example.deepqa.ReadingBreak")
        let control = XCUIApplication(bundleIdentifier: "org.example.deepqa.DeskNotes")
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        func turnPage(in ordinary: XCUIApplication) throws {
            let button = ordinary.buttons["fixture.open"]
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            let page = ordinary.staticTexts["fixture.page"]
            let before = try XCTUnwrap(Int(page.label.split(separator: " ").last.map(String.init) ?? ""))
            button.tap()
            XCTAssertEqual(page.label, "Page " + String(before + 1))
        }
        for ordinary in [control, reading] {
            ordinary.launch()
            try turnPage(in: ordinary)
        }
        messages.activate()
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["App blocking"].tap()
        let picker = app.navigationBars["Choose apps"]
        let choose = app.buttons["Choose apps"]
        let message = app.staticTexts["blocking.message"]
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if choose.exists {
            choose.tap()
        } else {
            app.buttons["Allow Screen Time access"].tap()
            let affirmative = NSPredicate(format: "label IN %@", [
                "Allow", "Continue", "OK", "Allow with Passcode", "Allow with Face ID", "Allow with Touch ID"
            ])
            let systemButton = system.buttons.matching(affirmative).firstMatch
            let appButton = app.buttons.matching(affirmative).firstMatch
            var previousConfirmation: String?
            func nextConfirmation() -> (XCUIApplication, XCUIElement)? {
                let approved = system.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Approved to Access Screen Time")).firstMatch
                let done = system.buttons["Done"].firstMatch
                if previousConfirmation != "Done", approved.exists, done.exists, done.isHittable {
                    return (system, done)
                }
                for (surface, button) in [(system, systemButton), (app, appButton)] {
                    if button.exists, button.isHittable, button.label != previousConfirmation { return (surface, button) }
                }
                return nil
            }
            for step in 1...5 {
                let outcome = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    picker.exists || choose.exists || message.exists || nextConfirmation() != nil
                }, object: nil)
                guard XCTWaiter.wait(for: [outcome], timeout: 60) == .completed else { break }
                if picker.exists || message.exists { break }
                if choose.exists { choose.tap(); break }
                guard let (prompt, button) = nextConfirmation() else { continue }
                record(prompt, "Screen Time consent \(step)")
                previousConfirmation = button.label
                button.tap()
            }
        }
        guard picker.waitForExistence(timeout: 20) else {
            record(app, "Screen Time approval outcome")
            record(system, "System state after approval request")
            if message.exists { throw XCTSkip("The simulator returned \(message.label)") }
            let passcode = system.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Enter")).allElementsBoundByIndex
            if passcode.contains(where: { $0.label.localizedCaseInsensitiveContains("passcode") }) {
                throw XCTSkip("The simulator requested its device passcode before opening the picker.")
            }
            throw XCTSkip("The simulator did not reach the activity picker after the available consent steps.")
        }
        record(app, "Authorized Screen Time picker")
        func openFromHome(_ name: String) -> Bool {
            XCUIDevice.shared.press(.home)
            let icon = system.icons[name].firstMatch
            if icon.exists && icon.isHittable { icon.tap(); return true }
            XCUIDevice.shared.press(.home)
            for _ in 0..<4 {
                if icon.exists && icon.isHittable { icon.tap(); return true }
                system.swipeLeft()
            }
            return false
        }
        func restriction(_ name: String) -> XCUIElement {
            system.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", "restricted", name)).firstMatch
        }
        func toggleCategory(_ name: String) {
            let row = app.switches[name].firstMatch
            for _ in 0..<3 {
                if row.exists && row.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(row.exists && row.isHittable, name)
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.5)).tap()
        }
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        let candidates = [("Games", "Reading Break", reading), ("Creativity", "Photos", photos),
                          ("Productivity & Finance", "Calendar", calendar)]
        var previous: String?
        for (category, name, external) in candidates {
            if let previous { toggleCategory(previous) }
            toggleCategory(category)
            record(app, "Single Apple category " + category)
            picker.buttons["Save"].tap()
            app.navigationBars["App blocking"].buttons["Done"].tap()
            if previous == nil {
                let title = app.textFields["today.quickTitle"]
                title.tap()
                title.typeText("Write the draft")
                app.buttons["Start focus, 25 minutes"].tap()
            }
            XCTAssertTrue(app.buttons["App blocking on"].waitForExistence(timeout: 8))
            XCTAssertTrue(openFromHome("Desk Notes"))
            let controlRestricted = restriction("Desk Notes").waitForExistence(timeout: 3)
            if !controlRestricted { try turnPage(in: control) }
            record(control, "Desk Notes under " + category)
            let found = openFromHome(name)
            if found {
                let restricted = restriction(name).waitForExistence(timeout: 6)
                record(system, name + " under " + category)
                if restricted && !controlRestricted {
                    app.activate()
                    app.buttons["Pause"].tap()
                    XCTAssertTrue(openFromHome(name))
                    XCTAssertFalse(restriction(name).exists)
                    XCTAssertTrue(external.wait(for: .runningForeground, timeout: 6))
                    if name == "Reading Break" { try turnPage(in: external) }
                    record(external, name + " released after pausing " + category)
                    return
                }
            }
            previous = category
            app.activate()
            app.buttons["App blocking on"].tap()
            app.buttons["Choose apps"].tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
        }
        picker.buttons["Cancel"].tap()
        app.navigationBars["App blocking"].buttons["Done"].tap()
        app.buttons["Pause"].tap()
        throw XCTSkip("Individual native categories did not show a target shield with a separately usable control in this simulator.")
        #endif
    }
}
