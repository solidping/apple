import Foundation
import Observation
import SolidPingKit
import UIKit
import UserNotifications

/// Registers this iPhone as a notification contact of the signed-in user.
///
/// Signing out of the dashboard, or an expired session, does not stop the
/// alerts: an on-call phone must not go silent on its own. The switch in the
/// settings and changing server do.
@MainActor @Observable
final class PushManager {
    enum State: Equatable {
        case off
        case registering
        case on
        case denied
        case failed(String)
    }

    private(set) var state = State.off
    private var token: Data?

    private let defaults = UserDefaults.standard
    private static let wantedKey = "alertsWanted"
    private static let routesKey = "alertRoutes"

    /// Apple grants critical alerts app by app: asking for them without the
    /// entitlement makes the whole permission request fail.
    static let criticalAlerts = Bundle.main.object(forInfoDictionaryKey: "SPCriticalAlerts") as? Bool ?? false

    /// The route of each organization this device registered with.
    private var routes: [String: String] {
        get { defaults.dictionary(forKey: Self.routesKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.routesKey) }
    }

    /// Device tokens change, so Apple wants a registration at each launch.
    func resume() {
        guard defaults.bool(forKey: Self.wantedKey) else { return }
        state = .registering
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Offers the alerts once, right after the first sign-in.
    func signedIn() {
        if defaults.object(forKey: Self.wantedKey) == nil {
            Task { await enable() }
        } else if state != .off {
            Task { await registerContact() }
        }
    }

    func enable() async {
        state = .registering
        var options: UNAuthorizationOptions = [.alert, .sound, .badge]
        if Self.criticalAlerts { options.insert(.criticalAlert) }
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: options)
            defaults.set(granted, forKey: Self.wantedKey)
            guard granted else {
                state = .denied
                return
            }
            UIApplication.shared.registerForRemoteNotifications()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Apple then answers "gone" for this device, and the server drops the contact.
    func disable() {
        defaults.set(false, forKey: Self.wantedKey)
        UIApplication.shared.unregisterForRemoteNotifications()
        SecureStore.shared.delete(.pushKeys)
        routes = [:]
        token = nil
        state = .off
    }

    func didRegister(token: Data) {
        self.token = token
        Task { await registerContact() }
    }

    func didFail(_ error: any Error) {
        state = .failed(error.localizedDescription)
    }

    func sendTest() async throws {
        guard let client = AppModel.shared.client(), let route = await routeKey(client).flatMap({ routes[$0] }) else {
            throw APIError.signedOut
        }
        try await client.testRoute(route)
    }

    private var endpoint: URL? {
        #if DEBUG
            let sandbox = true
        #else
            let sandbox = false
        #endif
        return token.map { PushRelay.endpoint(deviceToken: $0, sandbox: sandbox) }
    }

    private func routeKey(_ client: APIClient) async -> String? {
        let session = await client.session
        return endpoint.map { "\(session.server.absoluteString) \(session.org) \($0.lastPathComponent)" }
    }

    /// Runs at each launch, also when the contact is known: a server drops a
    /// contact whose relay was unavailable, and registering it again brings it back.
    private func registerContact() async {
        guard let endpoint, let client = AppModel.shared.client(), let key = await routeKey(client) else { return }
        do {
            guard try await client.vapidKeyIsAvailable() else {
                state = .failed(String(localized: "Push notifications are turned off on this server."))
                return
            }
            let route = try await client.addPushContact(
                subscription: pushKeys().subscription(endpoint: endpoint), label: UIDevice.current.name
            )
            routes[key] = route.uid
            state = .on
        } catch {
            // Offline, or signed out: a phone registered earlier still gets its alerts.
            state = routes[key] == nil ? .failed(error.localizedDescription) : .on
        }
    }

    private func pushKeys() -> PushKeys {
        if let keys: PushKeys = SecureStore.shared.load(.pushKeys) { return keys }
        let keys = PushKeys.generate()
        SecureStore.shared.save(keys, for: .pushKeys)
        return keys
    }
}
