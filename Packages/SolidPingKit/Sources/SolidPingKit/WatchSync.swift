import Foundation

/// What the iPhone and the watch tell each other over WatchConnectivity.
///
/// The iPhone only announces which account it is signed in to: the system keeps
/// that context on disk. The session itself goes in the reply to a message from
/// the watch, which is never stored on the way.
public enum WatchSync {
    private static let accountKey = "account"
    private static let sessionKey = "session"

    public static var sessionRequest: [String: Any] { ["request": "session"] }

    public static func context(for session: Session?) -> [String: Any] {
        [accountKey: session?.account ?? ""]
    }

    /// Nil while the iPhone has not said anything, empty when it is signed out.
    public static func account(in context: [String: Any]) -> String? {
        context[accountKey] as? String
    }

    public static func reply(with session: Session?) -> [String: Any] {
        guard let session, let data = try? JSONEncoder().encode(session) else { return [:] }
        return [sessionKey: data]
    }

    public static func session(in reply: [String: Any]) -> Session? {
        (reply[sessionKey] as? Data).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    }
}

public extension Session {
    var account: String { "\(server.absoluteString) \(org)" }
}
