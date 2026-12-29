import XCTest

/// Walks the watch app on sample data: it has no iPhone to sign in with here.
final class WatchTests: XCTestCase {
    @MainActor
    func testStatusAndIncident() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-sample"]
        app.launch()

        let status = app.descendants(matching: .any)["status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 60))
        XCTAssertTrue(status.label.contains("1 down"), status.label)
        capture(app, "watch-status")

        app.buttons["incident-sample"].firstMatch.tap()
        let details = app.descendants(matching: .any)["incident-details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        XCTAssertTrue(details.label.contains("Website"), details.label)
        capture(app, "watch-incident")
    }

    @MainActor
    func testDutch() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample", "-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["status"].firstMatch.waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["Open incidenten"].firstMatch.waitForExistence(timeout: 10))
        capture(app, "watch-status-nl")
    }

    @MainActor
    func testAsksToSignInOnTheIPhone() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["signed-out"].firstMatch.waitForExistence(timeout: 60))
        capture(app, "watch-signed-out")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
