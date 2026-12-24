import XCTest

/// Takes the App Store screenshots on the public demo. Only runs for the `screenshots` workflow.
final class StoreScreenshots: XCTestCase {
    @MainActor
    func testScreenshots() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STORE_SCREENSHOTS"] != nil)
        continueAfterFailure = false
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()
        let demo = app.buttons["demo-button"]
        XCTAssertTrue(demo.waitForExistence(timeout: 60))
        demo.tap()
        let prompt = springboard.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 90))
        prompt.buttons.element(boundBy: prompt.buttons.count - 1).tap()

        let web = app.webViews.firstMatch
        sleep(5)
        // Past the banner of the demo.
        scroll(web, by: 0.2)
        capture(app, "1-dashboard")

        open("Checks", in: app)
        scroll(web, by: 0.2)
        // On an iPad the table is wider than the page.
        if UIDevice.current.userInterfaceIdiom == .phone { capture(app, "2-checks") }
        web.links["SolidPing API"].firstMatch.tap()
        sleep(8)
        scroll(web, by: 0.35)
        capture(app, "3-check")

        open("Incidents", in: app)
        scroll(web, by: 0.2)
        capture(app, "4-incidents")
    }

    /// Through the dashboard's menu, which is always open on an iPad.
    @MainActor
    private func open(_ page: String, in app: XCUIApplication) {
        let link = app.webViews.links[page].firstMatch
        if !link.exists || !link.isHittable {
            app.webViews.buttons["Toggle Sidebar"].firstMatch.tap()
            XCTAssertTrue(link.waitForExistence(timeout: 10))
        }
        link.tap()
        sleep(6)
        // On a phone the menu stays open over the page: a tap beside it closes it.
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            sleep(2)
        }
    }

    @MainActor
    private func scroll(_ web: XCUIElement, by distance: CGFloat) {
        let start = web.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.9))
        let end = web.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.9 - distance))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
