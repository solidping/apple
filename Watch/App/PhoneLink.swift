import SolidPingKit
import WatchConnectivity

/// Gets the session from the iPhone app.
final class PhoneLink: NSObject, WCSessionDelegate {
    enum NotReady: Error {
        case activating
    }

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Wakes the iPhone app if needed. Nil when it is signed out.
    func requestSession() async throws -> Session? {
        guard WCSession.default.activationState == .activated else { throw NotReady.activating }
        return try await withCheckedThrowingContinuation { continuation in
            WCSession.default.sendMessage(WatchSync.sessionRequest) { reply in
                continuation.resume(returning: WatchSync.session(in: reply))
            } errorHandler: { error in
                continuation.resume(throwing: error)
            }
        }
    }

    func session(_ link: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        received(link.receivedApplicationContext)
        Task { await WatchModel.shared.refresh() }
    }

    func session(_ link: WCSession, didReceiveApplicationContext context: [String: Any]) {
        received(context)
    }

    func sessionReachabilityDidChange(_ link: WCSession) {
        guard link.isReachable else { return }
        Task { @MainActor in
            if WatchModel.shared.session == nil { await WatchModel.shared.refresh() }
        }
    }

    private func received(_ context: [String: Any]) {
        guard let account = WatchSync.account(in: context) else { return }
        Task { await WatchModel.shared.phoneAccountChanged(account) }
    }
}
