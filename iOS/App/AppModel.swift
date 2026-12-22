import Foundation
import Observation
import SolidPingKit
import WidgetKit

enum AppTab: Hashable {
    case dashboard
    case settings
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private static let serverKey = "server"

    private(set) var server: URL?
    private(set) var session: Session?
    private(set) var web: WebController?
    var tab = AppTab.dashboard
    let push = PushManager()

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
        tab = .dashboard
        web = WebController(server: server, start: Server.page(path, on: server)) { [weak self] in
            self?.dashboardStorageChanged($0)
        }
    }

    /// Forgets the server, its session and its alerts.
    func disconnect() async {
        push.disable()
        await web?.clearData()
        web = nil
        server = nil
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        setSession(nil)
    }

    func open(path: String?) {
        guard let server else { return }
        tab = .dashboard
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
        WidgetCenter.shared.reloadAllTimelines()
        if new != nil { push.signedIn() }
    }
}
