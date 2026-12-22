import SolidPingKit
import SwiftUI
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
