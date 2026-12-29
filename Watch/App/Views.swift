import SolidPingKit
import SwiftUI

struct StatusView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            content
                .navigationTitle("SolidPing")
                .navigationDestination(for: String.self) { IncidentView(uid: $0) }
        }
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .alert(model.notice ?? "", isPresented: Binding(
            get: { model.notice != nil }, set: { if !$0 { model.notice = nil } }
        )) {}
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = model.snapshot {
            status(snapshot)
        } else if model.session == nil, model.knowsAccount {
            Group {
                if model.phoneIsAway {
                    message("iPhone not reachable", String(localized: "Keep it close and open SolidPing on it."), symbol: "iphone.slash")
                } else {
                    message("Sign in on your iPhone", String(localized: "Open SolidPing there, then come back here."), symbol: "iphone")
                }
            }
            .accessibilityIdentifier("signed-out")
        } else if let error = model.error {
            message("Cannot load the status", error, symbol: "wifi.exclamationmark")
        } else {
            ProgressView()
        }
    }

    private func status(_ snapshot: StatusSnapshot) -> some View {
        List {
            HStack(spacing: 10) {
                Image(systemName: snapshot.isHealthy ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .font(.title)
                    .foregroundStyle(snapshot.isHealthy ? .green : .red)
                VStack(alignment: .leading) {
                    Text(snapshot.headline).font(.title3.bold())
                    Text("\(snapshot.stats.enabled) checks").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(Color.clear)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("status")

            Section("Open incidents") {
                ForEach(snapshot.incidents) { incident in
                    NavigationLink(value: incident.uid) { row(incident) }
                        .accessibilityIdentifier("incident-\(incident.uid)")
                }
                if snapshot.incidents.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                    .accessibilityIdentifier("refresh-button")
            } footer: {
                VStack(alignment: .leading) {
                    if let error = model.error { Text(error).foregroundStyle(.red) }
                    Text("\(model.session?.org ?? ""), updated at \(snapshot.date, style: .time)")
                }
            }
        }
    }

    private func row(_ incident: Incident) -> some View {
        VStack(alignment: .leading) {
            Text(incident.name).font(.headline).lineLimit(2)
            HStack(spacing: 4) {
                Text(incident.startedAt, style: .relative)
                if incident.acknowledgedAt != nil {
                    Image(systemName: "checkmark").accessibilityLabel("Acknowledged")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func message(_ title: LocalizedStringKey, _ text: String, symbol: String) -> some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(text))
    }
}

struct IncidentView: View {
    @Environment(WatchModel.self) private var model
    let uid: String
    @State private var loaded: Incident?
    @State private var error: String?

    private var incident: Incident? {
        loaded ?? model.snapshot?.incidents.first { $0.uid == uid }
    }

    var body: some View {
        Group {
            if let incident {
                details(incident)
            } else if let error {
                ContentUnavailableView(
                    "Cannot load the incident", systemImage: "wifi.exclamationmark", description: Text(error)
                )
            } else {
                ProgressView()
            }
        }
        .navigationTitle(incident?.number.map { "#\($0)" } ?? "Incident")
        // An alert can open the app before it has its session.
        .task(id: model.session?.account) {
            do {
                loaded = try await model.incident(uid)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func details(_ incident: Incident) -> some View {
        List {
            VStack(alignment: .leading, spacing: 4) {
                Text(incident.name).font(.title3.bold())
                Label(
                    incident.resolvedAt == nil ? "Open" : "Resolved",
                    systemImage: incident.resolvedAt == nil ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
                )
                .font(.headline)
                .foregroundStyle(incident.resolvedAt == nil ? .red : .green)
            }
            .listRowBackground(Color.clear)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("incident-details")
            if let title = incident.title, title != incident.name { Text(title) }
            date("Started", incident.startedAt)
            if let acknowledged = incident.acknowledgedAt { date("Acknowledged", acknowledged) }
            if let resolved = incident.resolvedAt { date("Resolved", resolved) }
        }
    }

    private func date(_ title: LocalizedStringKey, _ date: Date) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Text(date, format: .dateTime.month().day().hour().minute())
        }
    }
}
