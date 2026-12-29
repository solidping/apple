import SolidPingKit
import SwiftUI
import WebKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let web = model.web {
            WebView(controller: web)
                .id(ObjectIdentifier(web))
                .ignoresSafeArea()
                .overlay(alignment: .bottomTrailing) {
                    if model.showsSettingsButton { settingsButton }
                }
                .sheet(isPresented: $model.showsSettings) { SettingsView() }
        } else {
            WelcomeView()
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .menu), ignoresSafeAreaEdges: .all)
                .environment(\.colorScheme, .dark)
        }
    }

    private var settingsButton: some View {
        Button("App settings", systemImage: "gearshape.fill") { model.showsSettings = true }
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: 48, height: 48)
            .background(.regularMaterial, in: .circle)
            .shadow(radius: 4, y: 1)
            .padding(16)
            .accessibilityIdentifier("settings-button")
    }
}

private struct WebView: UIViewRepresentable {
    let controller: WebController

    func makeUIView(context: Context) -> WebContainer { WebContainer(controller.webView) }
    func updateUIView(_ view: WebContainer, context: Context) {}
}

/// Lets the page fill the screen down to its bottom edge, and keeps it clear of
/// the status bar and, on an iPad, of the window's own buttons. The bar above
/// the page takes the color of the dashboard's menu, the sides that of the page.
private final class WebContainer: UIView {
    private var color: NSKeyValueObservation?

    init(_ webView: WKWebView) {
        super.init(frame: .zero)
        webView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(webView)
        let bar = UIView()
        bar.backgroundColor = .menu
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        let top = if #available(iOS 26, *) {
            layoutGuide(for: .safeArea(cornerAdaptation: .vertical)).topAnchor
        } else {
            safeAreaLayoutGuide.topAnchor
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: topAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: top),
            webView.topAnchor.constraint(equalTo: top),
            webView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        color = webView.observe(\.underPageBackgroundColor, options: .initial) { [weak self] webView, _ in
            MainActor.assumeIsolated { self?.backgroundColor = webView.underPageBackgroundColor }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

private extension UIColor {
    /// The dashboard's `theme-color`. The status bar's text is white on it (`project.yml`).
    static let menu = UIColor(red: 0x0a / 255, green: 0x17 / 255, blue: 0x31 / 255, alpha: 1)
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
    private let device = UIDevice.current.model

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Server", value: model.server?.host() ?? "")
                    LabeledContent("Organization", value: model.session?.org ?? String(localized: "Signed out"))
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
            .toolbar {
                Button("Done") { model.showsSettings = false }
                    .accessibilityIdentifier("settings-done-button")
            }
            .confirmationDialog(
                "This signs you out and stops the alerts on this \(device).",
                isPresented: $confirmsDisconnect, titleVisibility: .visible
            ) {
                Button("Change server", role: .destructive) { Task { await model.disconnect() } }
            }
        }
    }

    private var alerts: some View {
        Section {
            Toggle("Alerts on this \(device)", isOn: Binding(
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
                            testResult = String(localized: "Sent. It should arrive in a few seconds.")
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
                ? "An outage rings even when the \(device) is muted or in a Focus."
                : "An outage is shown on the lock screen and can break through a Focus.")
        }
    }
}
