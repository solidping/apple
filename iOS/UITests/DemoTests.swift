import XCTest

/// Walks the app against the public demo organization of solidping.io.
final class DemoTests: XCTestCase {
    @MainActor
    func testDemo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()

        let demo = app.buttons["demo-button"]
        let web = app.webViews.firstMatch
        let prompt = springboard.alerts.firstMatch
        if demo.waitForExistence(timeout: 30) {
            capture(app, "welcome")
            demo.tap()
            // The alert permission prompt proves that the dashboard signed in and
            // that its session reached the native side.
            XCTAssertTrue(prompt.waitForExistence(timeout: 90))
        } else {
            // CI tries a failed test again: the app may already be on the demo.
            XCTAssertTrue(web.waitForExistence(timeout: 10))
            _ = prompt.waitForExistence(timeout: 10)
        }
        if prompt.exists {
            capture(springboard, "permission")
            prompt.buttons.element(boundBy: prompt.buttons.count - 1).tap()
        }

        XCTAssertTrue(web.waitForExistence(timeout: 10))
        sleep(5)
        capture(app, "dashboard")

        // From the dashboard's menu, or from the app's own button on a server without that entry.
        let button = app.buttons["settings-button"]
        if button.waitForExistence(timeout: 5) {
            button.tap()
        } else {
            // The menu is already open on an iPad: the toggle would close it.
            let entry = app.webViews.buttons["App settings"].firstMatch
            if !entry.exists || !entry.isHittable {
                app.webViews.buttons["Toggle Sidebar"].firstMatch.tap()
                XCTAssertTrue(entry.waitForExistence(timeout: 10))
                sleep(2)
            }
            capture(app, "menu")
            entry.tap()
        }
        // Only inside the native form: over the whole app, the query reads the attributes of every element of the web
        // page behind the sheet, one by one, and took minutes on a CI runner.
        let organization = app.collectionViews.descendants(matching: .any)["organization"].firstMatch
        XCTAssertTrue(organization.waitForExistence(timeout: 10))
        XCTAssertTrue(organization.label.contains("demo"), organization.label)
        sleep(3)
        capture(app, "settings")
    }

    /// The app's own texts follow the language of the phone.
    @MainActor
    func testAppSpeaksDutch() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"]
        app.launch()
        let own = app.buttons["self-hosted-button"]
        // Runs before testDemo (alphabetical order), which leaves the app connected.
        XCTAssertTrue(own.waitForExistence(timeout: 30))
        XCTAssertEqual(own.label, "Gebruik mijn eigen server")
        capture(app, "welcome-nl")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
