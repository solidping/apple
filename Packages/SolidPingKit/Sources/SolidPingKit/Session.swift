import Foundation

/// The signed-in session, taken from the dashboard running in the web view and
/// shared with the widgets through the keychain.
public struct Session: Codable, Equatable, Sendable {
    public var server: URL
    public var org: String
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date?

    public init(server: URL, org: String, accessToken: String, refreshToken: String?, expiresAt: Date?) {
        self.server = server
        self.org = org
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// True when the access token is expired or about to be.
    public func needsRefresh(now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) < 60
    }

    /// Reads the dashboard's `localStorage` keys. Nil when nobody is signed in,
    /// or when the session is not in an organization yet.
    public init?(server: URL, dashboardStorage storage: [String: String]) {
        guard let accessToken = storage["solidping_session_token"], !accessToken.isEmpty,
              let org = storage["solidping_org"], !org.isEmpty
        else { return nil }
        let expiresAt = storage["solidping_expires_at"].flatMap(Double.init).map {
            Date(timeIntervalSince1970: $0 / 1000)
        }
        self.init(
            server: server, org: org, accessToken: accessToken,
            refreshToken: storage["solidping_refresh_token"], expiresAt: expiresAt
        )
    }
}
