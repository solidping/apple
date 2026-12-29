import Foundation

public struct CheckStats: Codable, Equatable, Sendable {
    public var total: Int
    public var enabled: Int
    public var down: Int

    public init(total: Int, enabled: Int, down: Int) {
        self.total = total
        self.enabled = enabled
        self.down = down
    }
}

public struct Incident: Codable, Equatable, Identifiable, Sendable {
    public var uid: String
    public var number: Int?
    public var checkName: String?
    public var checkSlug: String?
    public var title: String?
    public var kind: String?
    public var startedAt: Date
    public var acknowledgedAt: Date?
    public var resolvedAt: Date?

    public var id: String { uid }
    public var name: String { checkName ?? title ?? checkSlug ?? "Incident" }

    public init(
        uid: String, number: Int? = nil, checkName: String? = nil, checkSlug: String? = nil,
        title: String? = nil, kind: String? = nil, startedAt: Date, acknowledgedAt: Date? = nil,
        resolvedAt: Date? = nil
    ) {
        self.uid = uid
        self.number = number
        self.checkName = checkName
        self.checkSlug = checkSlug
        self.title = title
        self.kind = kind
        self.startedAt = startedAt
        self.acknowledgedAt = acknowledgedAt
        self.resolvedAt = resolvedAt
    }
}

public struct NotificationRoute: Codable, Equatable, Sendable {
    public struct Contact: Codable, Equatable, Sendable {
        public var uid: String
        public var type: String
        public var value: String
    }

    public var uid: String
    public var enabled: Bool
    public var contact: Contact
}

public enum APIError: Error, Equatable, LocalizedError {
    case signedOut
    case http(status: Int, title: String?)

    public var errorDescription: String? {
        switch self {
        case .signedOut: String(localized: "You are signed out. Open the dashboard to sign in.", bundle: .module)
        case let .http(status, title): title ?? String(localized: "The server answered with status \(status).", bundle: .module)
        }
    }
}

struct DataEnvelope<T: Decodable>: Decodable {
    var data: T
}

/// The few REST calls the native parts need. Everything else is the dashboard.
public actor APIClient {
    public private(set) var session: Session
    private let urlSession: URLSession
    private let onRefresh: @Sendable (Session) -> Void

    public init(
        session: Session, urlSession: URLSession = .shared,
        onRefresh: @escaping @Sendable (Session) -> Void = { _ in }
    ) {
        self.session = session
        self.urlSession = urlSession
        self.onRefresh = onRefresh
    }

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            // Go writes RFC 3339 with zero to nine fractional digits.
            let trimmed = text.replacing(/\.\d+/, with: "")
            guard let date = try? Date(trimmed, strategy: .iso8601) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Invalid date \(text)")
                )
            }
            return date
        }
        return decoder
    }()

    public func stats() async throws -> CheckStats {
        try await send("GET", orgPath("checks/stats"), query: ["with": "counts"])
    }

    public func activeIncidents(limit: Int = 5) async throws -> [Incident] {
        let page: DataEnvelope<[Incident]> = try await send(
            "GET", orgPath("incidents"), query: ["state": "active", "size": String(limit)]
        )
        return page.data
    }

    public func incident(_ uid: String) async throws -> Incident {
        try await send("GET", orgPath("incidents/\(uid)"))
    }

    public func vapidKeyIsAvailable() async throws -> Bool {
        do {
            _ = try await perform("GET", orgPath("webpush/vapid-public-key"))
            return true
        } catch APIError.http(status: 404, _) {
            return false
        }
    }

    public func addPushContact(subscription: String, label: String) async throws -> NotificationRoute {
        try await send(
            "POST", orgPath("users/me/notification-contacts"),
            body: ["type": "webpush", "value": subscription, "label": label]
        )
    }

    public func testRoute(_ uid: String) async throws {
        _ = try await perform("POST", orgPath("users/me/notification-routes/\(uid)/test"))
    }

    private func orgPath(_ path: String) -> String {
        "api/v1/orgs/\(session.org)/\(path)"
    }

    private func send<T: Decodable>(
        _ method: String, _ path: String, query: [String: String] = [:], body: [String: String]? = nil
    ) async throws -> T {
        try Self.decoder.decode(T.self, from: await perform(method, path, query: query, body: body))
    }

    private func perform(
        _ method: String, _ path: String, query: [String: String] = [:], body: [String: String]? = nil
    ) async throws -> Data {
        if session.needsRefresh() { try await refresh() }
        do {
            return try await request(method, path, query: query, body: body)
        } catch APIError.http(status: 401, _) where session.refreshToken != nil {
            try await refresh()
            return try await request(method, path, query: query, body: body)
        }
    }

    private struct RefreshResponse: Decodable {
        var accessToken: String
        var expiresIn: Double
    }

    /// Mints a new access token. The refresh token itself does not change, so
    /// the dashboard in the web view keeps working with its own copy.
    private func refresh() async throws {
        guard let refreshToken = session.refreshToken else { throw APIError.signedOut }
        let data: Data
        do {
            data = try await request(
                "POST", "api/v1/auth/refresh", body: ["refreshToken": refreshToken], authenticated: false
            )
        } catch APIError.http(status: 401, _) {
            throw APIError.signedOut
        }
        let response = try Self.decoder.decode(RefreshResponse.self, from: data)
        session.accessToken = response.accessToken
        session.expiresAt = Date(timeIntervalSinceNow: response.expiresIn)
        onRefresh(session)
    }

    private struct ErrorBody: Decodable {
        var title: String?
    }

    private func request(
        _ method: String, _ path: String, query: [String: String] = [:],
        body: [String: String]? = nil, authenticated: Bool = true
    ) async throws -> Data {
        var url = session.server.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        if authenticated {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await urlSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            throw APIError.http(status: status, title: (try? JSONDecoder().decode(ErrorBody.self, from: data))?.title)
        }
        return data
    }
}
