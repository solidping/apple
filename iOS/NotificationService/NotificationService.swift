import SolidPingKit
import UserNotifications
import WidgetKit

/// Decrypts an alert on the phone before iOS shows it. The relay only sends the
/// ciphertext, with a neutral text in case this extension cannot run.
final class NotificationService: UNNotificationServiceExtension {
    /// The decrypted alert, shown as it is when iOS runs out of patience.
    private var pending: (content: UNNotificationContent, handler: (UNNotificationContent) -> Void)?

    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler handler: @escaping (UNNotificationContent) -> Void
    ) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent,
              let body = (content.userInfo["wp"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let keys: PushKeys = SecureStore.shared.load(.pushKeys),
              let plain = try? keys.decrypt(body),
              let message = try? JSONDecoder().decode(PushMessage.self, from: plain)
        else {
            handler(request.content)
            return
        }
        content.title = message.title
        content.body = message.body
        content.userInfo = ["url": message.url ?? ""]
        content.threadIdentifier = message.incidentUid ?? ""
        if message.critical == true { content.interruptionLevel = .timeSensitive }
        pending = (content, handler)
        WidgetCenter.shared.reloadAllTimelines()

        guard message.critical == true else {
            handler(content)
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.criticalAlertSetting == .enabled {
                content.interruptionLevel = .critical
                content.sound = .defaultCriticalSound(withAudioVolume: 1)
            }
            handler(content)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let pending { pending.handler(pending.content) }
    }
}
