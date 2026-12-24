import SwiftUI
import UserNotifications
import WatchKit

@main
struct SolidPingWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate

    var body: some Scene {
        WindowGroup {
            StatusView().environment(WatchModel.shared)
        }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        WatchModel.shared.start()
    }

    /// The iPhone's alerts are mirrored here. Tapping one opens its incident.
    @MainActor
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        WatchModel.shared.open(alert: response.notification.request.content.userInfo["url"] as? String)
    }
}
