import CryptoKit
import Foundation

/// URL rules of a SolidPing server, as pure functions.
public enum Server {
    public static let hosted = URL(string: "https://solidping.io")!
    /// The redirect registered on the server for this app's sign-in.
    public static let signInScheme = "io.solidping.app"

    /// Normalizes what the user typed. HTTPS unless they wrote `http://`, which
    /// iOS only lets through on the local network.
    public static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let parts = URLComponents(string: withScheme),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty else { return nil }
        var origin = URLComponents()
        origin.scheme = scheme
        origin.host = host.lowercased()
        origin.port = parts.port
        return origin.url
    }

    public static func isSameOrigin(_ url: URL, _ server: URL) -> Bool {
        url.scheme?.lowercased() == server.scheme && url.host()?.lowercased() == server.host()
            && port(url) == port(server)
    }

    private static func port(_ url: URL) -> Int {
        url.port ?? (url.scheme?.lowercased() == "http" ? 80 : 443)
    }

    public static func dashboard(_ server: URL) -> URL {
        server.appending(path: "d/")
    }

    /// Resolves the path carried by an alert. Anything that would leave the
    /// server falls back to the dashboard.
    public static func page(_ path: String?, on server: URL) -> URL {
        guard let path, !path.isEmpty, let url = URL(string: path, relativeTo: server)?.absoluteURL,
              isSameOrigin(url, server) else { return dashboard(server) }
        return url
    }

    /// The incident an alert is about, from the path it carries.
    public static func incident(_ path: String?) -> (org: String, uid: String)? {
        path?.wholeMatch(of: /\/d\/orgs\/([A-Za-z0-9_-]+)\/incidents\/([A-Za-z0-9-]+)/)
            .map { (String($0.output.1), String($0.output.2)) }
    }

    /// The provider name when `url` starts a federated sign-in.
    public static func signInProvider(_ url: URL, on server: URL) -> String? {
        guard isSameOrigin(url, server) else { return nil }
        return url.path().wholeMatch(of: /\/api\/v1\/auth\/([a-z0-9-]+)\/login/).map { String($0.output.1) }
    }

    /// Rewrites a provider sign-in so it can run in the system browser (Google
    /// refuses embedded web views) and come back to the app.
    public static func systemSignIn(_ url: URL, challenge: String, on server: URL) -> URL? {
        guard let provider = signInProvider(url, on: server),
              let query = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems else { return nil }
        var target = URLComponents(
            url: server.appending(path: "api/v1/auth/\(provider)/login"), resolvingAgainstBaseURL: true
        )!
        target.queryItems = query.filter { $0.name != "redirect_uri" }
            + [URLQueryItem(name: "redirect_uri", value: "/d/auth/app?client=ios&challenge=\(challenge)")]
        return target.url
    }

    /// The dashboard page that redeems the code the system browser returned.
    public static func completeSignIn(callback: URL, verifier: String, on server: URL) -> URL? {
        guard callback.scheme == signInScheme,
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems,
              items.contains(where: { $0.name == "code" && $0.value?.isEmpty == false }) else { return nil }
        var target = URLComponents(url: server.appending(path: "d/auth/complete"), resolvingAgainstBaseURL: true)!
        target.queryItems = items
        target.fragment = "verifier=\(verifier)"
        return target.url
    }

    /// A PKCE pair (RFC 7636, S256).
    public static func pkce() -> (verifier: String, challenge: String) {
        let verifier = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64URL
        return (verifier, challenge(for: verifier))
    }

    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
    }
}
