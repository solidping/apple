import Observation
import SolidPingKit
import WidgetKit

@MainActor @Observable
final class WatchModel {
    static let shared = WatchModel()

    private(set) var session: Session?
    private(set) var snapshot: StatusSnapshot?
    /// Why the last load failed. The last known status stays on screen.
    private(set) var error: String?
    /// False until the iPhone answered, so that the app does not open on a sign-in message.
    private(set) var knowsAccount = false
    /// The iPhone did not answer: it may well be signed in.
    private(set) var phoneIsAway = false
    /// The open incident, by uid.
    var path: [String] = []
    var notice: String?

    private let phone = PhoneLink()
    private var isLoading = false
    private var refreshAgain = false
    private var isSample = false

    private init() {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-sample") {
                isSample = true
                knowsAccount = true
                session = Session(
                    server: Server.hosted, org: "acme", accessToken: "", refreshToken: nil, expiresAt: nil
                )
                snapshot = .sample
                return
            }
        #endif
        session = SecureStore.shared.load(.session)
        knowsAccount = session != nil
    }

    func start() {
        guard !isSample else { return }
        phone.activate()
        stopWaitingForPhone()
    }

    /// The link to the iPhone may never come up, or never answer: do not load forever.
    /// A later answer still signs in.
    private func stopWaitingForPhone() {
        Task {
            try? await Task.sleep(for: .seconds(10))
            guard session == nil, !knowsAccount else { return }
            phoneIsAway = true
            knowsAccount = true
        }
    }

    func refresh() async {
        guard !isSample else { return }
        guard !isLoading else {
            refreshAgain = true
            return
        }
        isLoading = true
        repeat {
            refreshAgain = false
            await update()
        } while refreshAgain
        isLoading = false
    }

    private func update() async {
        if session == nil { await askPhone() }
        guard session != nil else { return }
        do {
            try await load()
        } catch where Self.isSignedOut(error) {
            // The iPhone may have signed in again since.
            setSession(nil)
            await askPhone()
            guard session != nil else { return }
            do {
                try await load()
            } catch where Self.isSignedOut(error) {
                setSession(nil)
            } catch {
                self.error = error.localizedDescription
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The iPhone says which account it uses, empty when signed out.
    func phoneAccountChanged(_ account: String) async {
        guard account != session?.account ?? "" else {
            knowsAccount = true
            return
        }
        setSession(nil)
        knowsAccount = account.isEmpty
        phoneIsAway = false
        if !account.isEmpty {
            stopWaitingForPhone()
            await refresh()
        }
    }

    func open(alert path: String?) {
        guard let incident = Server.incident(path) else { return }
        if let session, session.org != incident.org {
            notice = String(localized: "This incident is in another organization. Open it on your iPhone.")
        } else {
            self.path = [incident.uid]
        }
    }

    func incident(_ uid: String) async throws -> Incident {
        if let known = snapshot?.incidents.first(where: { $0.uid == uid }), isSample { return known }
        guard let client = client() else { throw APIError.signedOut }
        return try await client.incident(uid)
    }

    private func load() async throws {
        guard let client = client(), let account = session?.account else { return }
        let new = try await StatusSnapshot.load(with: client, incidentLimit: 20)
        guard session?.account == account else { return }
        let changed = new.stats != snapshot?.stats || new.incidents != snapshot?.incidents
        snapshot = new
        error = nil
        if changed { WidgetCenter.shared.reloadAllTimelines() }
    }

    private func askPhone() async {
        do {
            let session = try await phone.requestSession()
            setSession(session)
            phoneIsAway = false
            knowsAccount = true
        } catch PhoneLink.NotReady.activating {
            // The link asks for a refresh once it is up.
        } catch {
            phoneIsAway = true
            knowsAccount = true
        }
    }

    private func client() -> APIClient? {
        session.map { session in
            APIClient(session: session) { new in
                Task { @MainActor in self.refreshed(new) }
            }
        }
    }

    /// A new access token, unless the account changed while it was on its way.
    private func refreshed(_ new: Session) {
        guard session?.account == new.account, session?.refreshToken == new.refreshToken else { return }
        session = new
        SecureStore.shared.save(new, for: .session)
    }

    private func setSession(_ new: Session?) {
        guard new != session else { return }
        if new?.account != session?.account {
            snapshot = nil
            error = nil
            // Kept when an alert opened the app before it had its session.
            if session != nil { path = [] }
        }
        session = new
        if let new {
            SecureStore.shared.save(new, for: .session)
        } else {
            SecureStore.shared.delete(.session)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func isSignedOut(_ error: any Error) -> Bool {
        switch error as? APIError {
        case .signedOut, .http(status: 401, _): true
        default: false
        }
    }
}
