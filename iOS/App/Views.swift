import SolidPingKit
import SwiftUI
import WebKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let web = model.web {
            TabView(selection: $model.tab) {
                WebView(controller: web)
                    .id(ObjectIdentifier(web))
                    .ignoresSafeArea(.keyboard)
                    .tabItem { Label("Dashboard", systemImage: "waveform.path.ecg") }
                    .tag(AppTab.dashboard)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(AppTab.settings)
            }
        } else {
            WelcomeView()
        }
    }
}

private struct WebView: UIViewRepresentable {
    let controller: WebController

    func makeUIView(context: Context) -> WKWebView { controller.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var showsAddress = false

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 112)
                .accessibilityHidden(true)
            Text("SolidPing").font(.largeTitle.bold())
            Text("Your checks, incidents and alerts.")
                .foregroundStyle(.secondary)
            Spacer()
            if showsAddress {
                TextField("status.example.com", text: $address)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(connect)
                    .accessibilityIdentifier("server-address")
                Button(action: connect) { Text("Connect").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .disabled(Server.parse(address) == nil)
                    .accessibilityIdentifier("connect-button")
            } else {
                Button { model.connect(to: Server.hosted) } label: {
                    Text("Use solidping.io").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("hosted-button")
                Button { showsAddress = true } label: {
                    Text("Use my own server").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("self-hosted-button")
                Button("Try the demo") { model.connect(to: Server.hosted, path: "/demo") }
                    .accessibilityIdentifier("demo-button")
            }
        }
        .controlSize(.large)
        .padding(24)
    }

    private func connect() {
        if let server = Server.parse(address) { model.connect(to: server) }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var testResult: String?
    @State private var confirmsDisconnect = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Server", value: model.server?.host() ?? "")
                    LabeledContent("Organization", value: model.session?.org ?? "Signed out")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("organization")
                }
                alerts
                Section {
                    Button("Change server", role: .destructive) { confirmsDisconnect = true }
                        .accessibilityIdentifier("change-server-button")
                } footer: {
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog(
                "This signs you out and stops the alerts on this iPhone.",
                isPresented: $confirmsDisconnect, titleVisibility: .visible
            ) {
                Button("Change server", role: .destructive) { Task { await model.disconnect() } }
            }
        }
    }

    private var alerts: some View {
        Section {
            Toggle("Alerts on this iPhone", isOn: Binding(
                get: { [.on, .registering].contains(model.push.state) },
                set: { on in if on { Task { await model.push.enable() } } else { model.push.disable() } }
            ))
            .disabled(model.session == nil && model.push.state == .off)
            .accessibilityIdentifier("alerts-toggle")
            switch model.push.state {
            case .denied:
                Button("Allow notifications in iOS Settings") {
                    openURL(URL(string: UIApplication.openNotificationSettingsURLString)!)
                }
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            case .on:
                Button("Send a test alert") {
                    Task {
                        do {
                            try await model.push.sendTest()
                            testResult = "Sent. It should arrive in a few seconds."
                        } catch {
                            testResult = error.localizedDescription
                        }
                    }
                }
                .accessibilityIdentifier("test-alert-button")
                if let testResult { Text(testResult).font(.footnote).foregroundStyle(.secondary) }
            case .off, .registering:
                EmptyView()
            }
        } header: {
            Text("Alerts")
        } footer: {
            Text(PushManager.criticalAlerts
                ? "An outage rings even when the iPhone is muted or in a Focus."
                : "An outage is shown on the lock screen and can break through a Focus.")
        }
    }
}
