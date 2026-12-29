import Foundation

/// What the widgets and the watch show.
public struct StatusSnapshot: Codable, Equatable, Sendable {
    public var stats: CheckStats
    public var incidents: [Incident]
    public var date: Date

    public init(stats: CheckStats, incidents: [Incident], date: Date) {
        self.stats = stats
        self.incidents = incidents
        self.date = date
    }

    public var isHealthy: Bool { stats.down == 0 && incidents.isEmpty }

    public var headline: String {
        if stats.down > 0 { return String(localized: "\(stats.down) down", bundle: .module) }
        if !incidents.isEmpty { return incidents.count == 1 ? String(localized: "1 incident", bundle: .module) : String(localized: "\(incidents.count) incidents", bundle: .module) }
        return stats.enabled == 0 ? String(localized: "No checks", bundle: .module) : String(localized: "All up", bundle: .module)
    }

    public static func load(with client: APIClient, incidentLimit: Int = 5) async throws -> StatusSnapshot {
        async let stats = client.stats()
        async let incidents = client.activeIncidents(limit: incidentLimit)
        return try await StatusSnapshot(stats: stats, incidents: incidents, date: Date())
    }

    public static let sample = StatusSnapshot(
        stats: CheckStats(total: 24, enabled: 24, down: 1),
        incidents: [Incident(uid: "sample", number: 42, checkName: "Website", startedAt: Date(timeIntervalSinceNow: -720))],
        date: Date()
    )
}
