@testable import SolidPing
import SolidPingKit
import SwiftUI
import UserNotifications
import WidgetKit
import XCTest

final class AppTests: XCTestCase {
    /// The app group keychain is what the widgets and the alerts depend on.
    func testSharedKeychainRoundTrip() {
        let keys = PushKeys.generate()
        XCTAssertTrue(SecureStore.shared.save(keys, for: .pushKeys))
        XCTAssertEqual(SecureStore.shared.load(.pushKeys, as: PushKeys.self), keys)
        SecureStore.shared.delete(.pushKeys)
        XCTAssertNil(SecureStore.shared.load(.pushKeys, as: PushKeys.self))
    }

    /// The payload the relay sends to Apple, around the same body as in KitTests.
    func testNotificationExtensionShowsTheDecryptedAlert() async {
        SecureStore.shared.save(PushKeys(privateKey: Data(1 ... 32), auth: Data(100 ... 115)), for: .pushKeys)
        defer { SecureStore.shared.delete(.pushKeys) }
        let alert = await received("/22hCOiYVn8mrhU+R8Y5MwAAAUBBBKbJ9AIW5Lx+M8W+jnppv+vsDg7M22JfMYs9L1hsGxfxfqXODvk2N+N2rY+mTNOka4tKWtQbUE0zPPTD1YBE9gPU/+wvqjy5c4Mc4685oY+HolRHhMecEU+kZhgDLgpdd3Sv1R9ZiLKF6WxSukzGoUwyZ82429mLsonx2N3S5PoJCKEv2zC/h8XvxJoVNLDj9hM12H36Q8F3LC3EnrwoUQTShgWJzxOCN55/Zyw42dcYXq1bJNiOqrkrfQrha3ryFCXyzfJTSwvYDkclUYd7Hc7Dnby/KxzEAPRsyOP8xtMtd3Fz44gvkHz74N9AKBW4Cb/ksKc/ofVLW7tLBSRiyFOCX1eDItQ4/PSGnaAVFd9wIR8wmmNnc+REz+L+OfcyDsNqSWFTbK5ggzY=")
        XCTAssertEqual(alert.title, "[DOWN] Website")
        XCTAssertEqual(alert.body, "Website is down.")
        XCTAssertEqual(alert.userInfo["url"] as? String, "/d/orgs/acme/incidents/42")
        XCTAssertEqual(alert.threadIdentifier, "42")
        XCTAssertEqual(alert.interruptionLevel, .timeSensitive)

        let unreadable = await received("AAAA")
        XCTAssertEqual(unreadable.title, "SolidPing", "an alert that cannot be decrypted is still shown")
    }

    private func received(_ body: String) async -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "SolidPing"
        content.userInfo = ["wp": body]
        let request = UNNotificationRequest(identifier: "test", content: content, trigger: nil)
        let service = NotificationService()
        return await withCheckedContinuation { continuation in
            service.didReceive(request) { continuation.resume(returning: $0) }
        }
    }

    @MainActor
    func testDashboardMenuReachesTheApp() {
        let server = URL(string: "https://solidping.example")!
        let opened = expectation(description: "open-settings")
        var received: [WebController.MenuMessage] = []
        let controller = WebController(server: server, start: URL(string: "about:blank")!, onStorage: { _ in }, onMenu: {
            received.append($0)
            if $0 == .openSettings { opened.fulfill() }
        })
        let page = "<script>for (const m of ['menu-shown', 'unknown', 'open-settings']) solidpingApp.postMessage(m)</script>"
        controller.webView.loadHTMLString(page, baseURL: server)
        wait(for: [opened], timeout: 30)
        XCTAssertEqual(received.suffix(3), [.hidden, .shown, .openSettings], "a page load resets the menu")
    }

    @MainActor
    func testRenderWidgets() throws {
        var healthy = StatusSnapshot.sample
        healthy.stats.down = 0
        healthy.incidents = []
        let contents: [(String, StatusEntry.Content)] = [
            ("down", .status(.sample)), ("up", .status(healthy)), ("signed-out", .signedOut),
        ]
        for (name, content) in contents {
            for (family, size) in [(WidgetFamily.systemSmall, CGSize(width: 158, height: 158)),
                                   (.systemMedium, CGSize(width: 338, height: 158))] {
                let view = StatusWidgetView(entry: StatusEntry(date: Date(), content: content), family: family)
                    .padding(16)
                    .frame(width: size.width, height: size.height)
                    .background(.white)
                    .clipShape(.rect(cornerRadius: 22))
                    .environment(\.colorScheme, .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let attachment = try XCTAttachment(image: XCTUnwrap(renderer.uiImage))
                attachment.name = "widget-\(name)-\(family)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
