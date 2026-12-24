import SolidPingKit
import WatchConnectivity

/// Signs the watch in: tells it which account this iPhone uses, and hands it
/// the session when it asks.
final class WatchLink: NSObject, WCSessionDelegate {
    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    @MainActor
    func announceAccount() {
        guard WCSession.isSupported() else { return }
        let link = WCSession.default
        guard link.activationState == .activated, link.isPaired, link.isWatchAppInstalled else { return }
        try? link.updateApplicationContext(WatchSync.context(for: AppModel.shared.session))
    }

    func session(_ link: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in announceAccount() }
    }

    /// The watch app was just installed, or another watch was paired.
    func sessionWatchStateDidChange(_ link: WCSession) {
        Task { @MainActor in announceAccount() }
    }

    func sessionDidBecomeInactive(_ link: WCSession) {}

    func sessionDidDeactivate(_ link: WCSession) {
        link.activate()
    }

    func session(
        _ link: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void
    ) {
        Task { @MainActor in replyHandler(WatchSync.reply(with: AppModel.shared.session)) }
    }
}
