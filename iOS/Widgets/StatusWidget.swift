import SolidPingKit
import SwiftUI
import WidgetKit

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: Date(), content: .status(.sample))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (StatusEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            Task { await completion(load()) }
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<StatusEntry>) -> Void) {
        Task {
            // Alerts also reload the widget, so this is only the slow path.
            await completion(Timeline(entries: [load()], policy: .after(Date(timeIntervalSinceNow: 15 * 60))))
        }
    }

    private func load() async -> StatusEntry {
        guard let session: Session = SecureStore.shared.load(.session) else {
            return StatusEntry(date: Date(), content: .signedOut)
        }
        let client = APIClient(session: session) { SecureStore.shared.save($0, for: .session) }
        do {
            return try await StatusEntry(date: Date(), content: .status(.load(with: client)))
        } catch APIError.signedOut {
            return StatusEntry(date: Date(), content: .signedOut)
        } catch {
            return StatusEntry(date: Date(), content: .unavailable)
        }
    }
}

@main
struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "status", provider: StatusProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Status")
        .description("Checks that are down and open incidents.")
        .supportedFamilies(Self.families)
    }

    #if os(watchOS)
        private static let families: [WidgetFamily] = [
            .accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline,
        ]
    #else
        private static let families: [WidgetFamily] = [
            .systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ]
    #endif
}
