import SolidPingKit
import SwiftUI
import WidgetKit

struct StatusEntry: TimelineEntry {
    enum Content {
        case signedOut
        case unavailable
        case status(StatusSnapshot)
    }

    var date: Date
    var content: Content
}

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: StatusEntry
    /// Set by the tests, which render without a widget host.
    var family: WidgetFamily?

    var body: some View {
        switch entry.content {
        case .signedOut:
            message("Open SolidPing to sign in", symbol: "person.crop.circle")
        case .unavailable:
            message("Server unreachable", symbol: "wifi.exclamationmark")
        case let .status(snapshot):
            status(snapshot)
        }
    }

    @ViewBuilder
    private func status(_ snapshot: StatusSnapshot) -> some View {
        switch family ?? environmentFamily {
        case .accessoryInline:
            Label(snapshot.headline, systemImage: symbol(snapshot))
        case .accessoryCircular:
            Gauge(value: Double(snapshot.stats.enabled - snapshot.stats.down), in: 0 ... Double(max(snapshot.stats.enabled, 1))) {
                Image(systemName: symbol(snapshot))
            } currentValueLabel: {
                Text(snapshot.stats.down > 0 ? "\(snapshot.stats.down)" : "\(snapshot.stats.enabled)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel(snapshot.headline)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label(snapshot.headline, systemImage: symbol(snapshot)).font(.headline)
                Text(snapshot.incidents.first?.name ?? String(localized: "\(snapshot.stats.enabled) checks")).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        #if os(watchOS)
            case .accessoryCorner:
                Image(systemName: symbol(snapshot))
                    .font(.title2)
                    .widgetLabel { Text(snapshot.headline) }
        #else
            case .systemMedium:
                HStack(alignment: .top, spacing: 16) {
                    summary(snapshot)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(snapshot.incidents.prefix(3)) { row($0) }
                        if snapshot.incidents.isEmpty {
                            Text("No open incident").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
        #endif
        default:
            summary(snapshot)
        }
    }

    private func summary(_ snapshot: StatusSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol(snapshot))
                .font(.title)
                .foregroundStyle(snapshot.isHealthy ? .green : .red)
            Spacer(minLength: 0)
            Text(snapshot.headline).font(.title2.bold()).minimumScaleFactor(0.7).lineLimit(1)
            Text("\(snapshot.stats.enabled) checks").font(.caption).foregroundStyle(.secondary)
            Text(snapshot.date, style: .time).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func row(_ incident: Incident) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(incident.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            HStack(spacing: 4) {
                if let number = incident.number { Text(verbatim: "#\(number)") }
                Text(incident.startedAt, style: .relative)
                if incident.acknowledgedAt != nil { Image(systemName: "checkmark") }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func message(_ text: LocalizedStringKey, symbol: String) -> some View {
        #if os(watchOS)
            if [.accessoryCircular, .accessoryCorner].contains(family ?? environmentFamily) {
                Image(systemName: symbol).font(.title2).accessibilityLabel(text)
            } else {
                Label(text, systemImage: symbol).font(.footnote)
            }
        #else
            Label(text, systemImage: symbol).font(.footnote).foregroundStyle(.secondary)
        #endif
    }

    private func symbol(_ snapshot: StatusSnapshot) -> String {
        snapshot.isHealthy ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
    }
}
