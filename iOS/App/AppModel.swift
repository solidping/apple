import Foundation
import Observation
import SolidPingKit
import WidgetKit

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private static let serverKey = "server"

    private(set) var server: URL?
    private(set) var session: Session?
    private(set) var web: WebController?
    var showsSettings = false
    /// The dashboard's menu carries the settings. The login pages and older
    /// servers have no such entry: the app then shows its own button.
    private(set) var showsSettingsButton = false
    private var settingsButtonDelay: Task<Void, Never>?
    let push = PushManager()
    let watch = WatchLink()

    private init() {
        session = SecureStore.shared.load(.session)
        if let server = UserDefaults.standard.string(forKey: Self.serverKey).flatMap(URL.init(string:)) {
            connect(to: server)
        }
    }

    /// Opens `server`, on `path` when given.
    func connect(to server: URL, path: String? = nil) {
        UserDefaults.standard.set(server.absoluteString, forKey: Self.serverKey)
        self.server = server
        showsSettings = false
        menuIsGone()
        web = WebController(
            server: server, start: Server.page(path, on: server),
            onStorage: { [weak self] in self?.dashboardStorageChanged($0) },
            onMenu: { [weak self] in self?.received($0) }
        )
    }

    private func received(_ message: WebController.MenuMessage) {
        switch message {
        case .shown:
            settingsButtonDelay?.cancel()
            showsSettingsButton = false
        case .hidden: menuIsGone()
        case .openSettings: showsSettings = true
        }
    }

    /// Leaves the next page the time to show its menu.
    private func menuIsGone() {
        settingsButtonDelay?.cancel()
        settingsButtonDelay = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.showsSettingsButton = true }
        }
    }

    /// Forgets the server, its session and its alerts.
    func disconnect() async {
        push.disable()
        showsSettings = false
        await web?.clearData()
        web = nil
        server = nil
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        setSession(nil)
    }

    func open(path: String?) {
        guard let server else { return }
        showsSettings = false
        web?.load(Server.page(path, on: server))
    }

    func client() -> APIClient? {
        session.map { APIClient(session: $0) { SecureStore.shared.save($0, for: .session) } }
    }

    private func dashboardStorageChanged(_ storage: [String: String]) {
        guard let server else { return }
        setSession(Session(server: server, dashboardStorage: storage))
    }

    private func setSession(_ new: Session?) {
        guard new != session else { return }
        let accountChanged = new?.org != session?.org || new?.server != session?.server
        session = new
        if let new {
            SecureStore.shared.save(new, for: .session)
        } else {
            SecureStore.shared.delete(.session)
        }
        guard accountChanged else { return }
        watch.announceAccount()
        WidgetCenter.shared.reloadAllTimelines()
        if new != nil { push.signedIn() }
    }
}
