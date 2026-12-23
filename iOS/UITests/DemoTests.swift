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
        XCTAssertTrue(demo.waitForExistence(timeout: 30))
        capture(app, "welcome")
        demo.tap()

        // The alert permission prompt proves that the dashboard signed in and
        // that its session reached the native side.
        let prompt = springboard.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 90))
        capture(springboard, "permission")
        prompt.buttons.element(boundBy: prompt.buttons.count - 1).tap()

        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        sleep(5)
        capture(app, "dashboard")

        // From the dashboard's menu, or from the app's own button on a server without that entry.
        let button = app.buttons["settings-button"]
        if button.waitForExistence(timeout: 5) {
            button.tap()
        } else {
            app.webViews.buttons["Toggle Sidebar"].firstMatch.tap()
            sleep(2)
            capture(app, "menu")
            app.webViews.buttons["App settings"].firstMatch.tap()
        }
        let organization = app.descendants(matching: .any)["organization"].firstMatch
        XCTAssertTrue(organization.waitForExistence(timeout: 10))
        XCTAssertTrue(organization.label.contains("demo"), organization.label)
        sleep(3)
        capture(app, "settings")
    }

    @MainActor
    func testLocalMenu() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        if app.buttons["settings-button"].waitForExistence(timeout: 8) {
            app.buttons["settings-button"].tap()
            app.buttons["change-server-button"].tap()
            sleep(2)
            capture(app, "local-change-server")
            app.buttons.matching(NSPredicate(format: "label == 'Change server'")).allElementsBoundByIndex.last!.tap()
            XCTAssertTrue(app.buttons["self-hosted-button"].waitForExistence(timeout: 20))
        }
        app.buttons["self-hosted-button"].tap()
        let field = app.textFields["server-address"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("http://localhost:4177")
        app.buttons["connect-button"].tap()
        let email = app.webViews.textFields.firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 60))
        sleep(4)
        capture(app, "local-login")
        email.tap(); email.typeText("test@test.com")
        let password = app.webViews.secureTextFields.firstMatch
        password.tap(); password.typeText("test\n")
        let organization = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Organization'")).firstMatch
        XCTAssertTrue(organization.waitForExistence(timeout: 30))
        organization.tap()
        sleep(12)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.alerts.firstMatch.exists { springboard.alerts.firstMatch.buttons.element(boundBy: 1).tap() }
        capture(app, "local-dashboard")
        XCTAssertFalse(app.buttons["settings-button"].exists)
        let link = app.webViews.buttons["App settings"].firstMatch
        if !link.exists || !link.isHittable { app.webViews.buttons["Toggle Sidebar"].firstMatch.tap(); sleep(2) }
        capture(app, "local-menu")
        XCUIDevice.shared.appearance = .dark
        sleep(5)
        capture(app, "local-menu-dark")
        link.tap()
        sleep(2)
        capture(app, "local-settings")
        XCTAssertTrue(app.buttons["settings-done-button"].exists)
        app.buttons["settings-done-button"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        capture(app, "local-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        // An iPad: shrink the window, its buttons then sit on it.
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.992, dy: 0.994))
            .press(forDuration: 0.3, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7)))
        sleep(4)
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "local-window"
        screen.lifetime = .keepAlways
        add(screen)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
