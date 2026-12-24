import Foundation
import Testing
@testable import SolidPingKit

private let server = URL(string: "https://acme.com")!

@Suite struct WebPushTests {
    /// Body produced by webpush-go, the library the server sends with.
    private let body = "_22hCOiYVn8mrhU-R8Y5MwAAAUBBBKbJ9AIW5Lx-M8W-jnppv-vsDg7M22JfMYs9L1hsGxfxfqXODvk2N-N2rY-mTNOka4tKWtQbUE0zPPTD1YBE9gPU_-wvqjy5c4Mc4685oY-HolRHhMecEU-kZhgDLgpdd3Sv1R9ZiLKF6WxSukzGoUwyZ82429mLsonx2N3S5PoJCKEv2zC_h8XvxJoVNLDj9hM12H36Q8F3LC3EnrwoUQTShgWJzxOCN55_Zyw42dcYXq1bJNiOqrkrfQrha3ryFCXyzfJTSwvYDkclUYd7Hc7Dnby_KxzEAPRsyOP8xtMtd3Fz44gvkHz74N9AKBW4Cb_ksKc_ofVLW7tLBSRiyFOCX1eDItQ4_PSGnaAVFd9wIR8wmmNnc-REz-L-OfcyDsNqSWFTbK5ggzY"
    private let keys = PushKeys(privateKey: Data(1 ... 32), auth: Data(100 ... 115))

    @Test func decryptsWhatTheServerSends() throws {
        let plain = try keys.decrypt(#require(Data(base64URL: body)))
        let message = try JSONDecoder().decode(PushMessage.self, from: plain)
        #expect(message.title == "[DOWN] Website")
        #expect(message.url == "/d/orgs/acme/incidents/42")
        #expect(message.critical == true)
    }

    @Test func rejectsTamperedAndForeignBodies() throws {
        var data = try #require(Data(base64URL: body))
        #expect(throws: (any Error).self) { try PushKeys.generate().decrypt(data) }
        data[data.count - 1] ^= 1
        #expect(throws: (any Error).self) { try keys.decrypt(data) }
        #expect(throws: (any Error).self) { try keys.decrypt(Data([1, 2, 3])) }
    }

    @Test func subscriptionHasTheBrowserShape() throws {
        let endpoint = PushRelay.endpoint(deviceToken: Data([0x0A, 0xFF]), sandbox: true)
        #expect(endpoint.absoluteString == "https://solidping.io/api/v1/push/apns/sandbox/0aff")
        let json = try keys.subscription(endpoint: endpoint)
        #expect(try json == keys.subscription(endpoint: endpoint))
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let parts = try #require(object["keys"] as? [String: String])
        #expect(object["endpoint"] as? String == endpoint.absoluteString)
        #expect(Data(base64URL: parts["p256dh"] ?? "")?.count == 65)
        #expect(Data(base64URL: parts["auth"] ?? "") == keys.auth)
    }
}

@Suite struct ServerTests {
    @Test func parsesAddresses() {
        #expect(Server.parse(" Status.Acme.com ")?.absoluteString == "https://status.acme.com")
        #expect(Server.parse("http://10.0.0.2:4000/d/login")?.absoluteString == "http://10.0.0.2:4000")
        #expect(Server.parse("") == nil)
        #expect(Server.parse("ftp://acme.com") == nil)
        #expect(Server.parse("javascript:alert(1)") == nil)
    }

    @Test func alertLinksStayOnTheServer() {
        #expect(Server.page("/d/orgs/a/incidents/1", on: server).absoluteString == "https://acme.com/d/orgs/a/incidents/1")
        for outside in ["https://evil.example/x", "//evil.example/x", "javascript:alert(1)", "", nil] {
            #expect(Server.page(outside, on: server) == Server.dashboard(server))
        }
        #expect(!Server.isSameOrigin(URL(string: "https://acme.com.evil.example")!, server))
        #expect(!Server.isSameOrigin(URL(string: "http://acme.com")!, server))
        #expect(Server.isSameOrigin(URL(string: "https://acme.com:443/x")!, server))
    }

    @Test func findsTheIncidentOfAnAlert() throws {
        let incident = try #require(Server.incident("/d/orgs/acme/incidents/0198-ab"))
        #expect(incident.org == "acme")
        #expect(incident.uid == "0198-ab")
        for other in ["/d/orgs/acme", "/d/orgs/acme/incidents/", "/d/orgs/acme/incidents/1/../2", "", nil] {
            #expect(Server.incident(other) == nil)
        }
    }

    @Test func providerSignInGoesThroughTheSystemBrowser() throws {
        let start = URL(string: "https://acme.com/api/v1/auth/google/login?org=default&redirect_uri=%2Fd%2F")!
        let target = try #require(Server.systemSignIn(start, challenge: "abc", on: server))
        let items = try #require(URLComponents(url: target, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "org" }?.value == "default")
        #expect(items.filter { $0.name == "redirect_uri" }.map(\.value) == ["/d/auth/app?client=ios&challenge=abc"])
        #expect(target.query()?.contains("client%3Dios%26challenge%3Dabc") == true)
        #expect(Server.signInProvider(URL(string: "https://acme.com/api/v1/auth/login")!, on: server) == nil)
        #expect(Server.signInProvider(URL(string: "https://evil.example/api/v1/auth/google/login")!, on: server) == nil)
    }

    @Test func signInCallbackCarriesTheVerifierInTheFragment() {
        let callback = URL(string: "io.solidping.app://auth?code=xyz")!
        #expect(Server.completeSignIn(callback: callback, verifier: "v", on: server)?.absoluteString
            == "https://acme.com/d/auth/complete?code=xyz#verifier=v")
        #expect(Server.completeSignIn(callback: URL(string: "io.solidping.app://auth?error=x")!, verifier: "v", on: server) == nil)
        #expect(Server.completeSignIn(callback: URL(string: "https://acme.com/?code=x")!, verifier: "v", on: server) == nil)
    }

    /// RFC 7636, appendix B.
    @Test func pkceMatchesTheRFC() {
        #expect(Server.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
            == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }
}

@Suite struct SessionTests {
    @Test func readsTheDashboardStorage() throws {
        let session = try #require(Session(server: server, dashboardStorage: [
            "solidping_session_token": "a", "solidping_refresh_token": "r",
            "solidping_org": "acme", "solidping_expires_at": "1000000",
        ]))
        #expect(session.org == "acme")
        #expect(session.expiresAt == Date(timeIntervalSince1970: 1000))
        #expect(session.needsRefresh())
        #expect(Session(server: server, dashboardStorage: ["solidping_org": "acme"]) == nil)
        #expect(Session(server: server, dashboardStorage: ["solidping_session_token": "a"]) == nil)
    }
}

@Suite struct WatchSyncTests {
    private let session = Session(
        server: server, org: "acme", accessToken: "secret-a", refreshToken: "secret-r",
        expiresAt: Date(timeIntervalSince1970: 1000)
    )

    @Test func theSessionOnlyTravelsInTheReply() {
        #expect(WatchSync.session(in: WatchSync.reply(with: session)) == session)
        #expect(!"\(WatchSync.context(for: session))".contains("secret"))
    }

    @Test func tellsSignedOutFromUnknown() {
        #expect(WatchSync.account(in: WatchSync.context(for: session)) == session.account)
        #expect(WatchSync.account(in: WatchSync.context(for: nil)) == "")
        #expect(WatchSync.account(in: [:]) == nil)
        #expect(WatchSync.session(in: WatchSync.reply(with: nil)) == nil)
    }
}

@Suite struct DecodingTests {
    @Test func decodesIncidentsWithAnyFraction() throws {
        let json = #"{"data":[{"uid":"1","number":7,"checkName":"API","state":"active","startedAt":"2026-12-22T01:02:03.123456789Z"},{"uid":"2","title":"Payments","startedAt":"2026-12-22T01:02:03Z"}]}"#
        let incidents = try APIClient.decoder.decode(DataEnvelope<[Incident]>.self, from: Data(json.utf8)).data
        #expect(incidents.map(\.name) == ["API", "Payments"])
        #expect(incidents[0].startedAt == incidents[1].startedAt)
    }

    @Test func headlines() {
        func text(_ enabled: Int, _ down: Int, _ incidents: Int) -> String {
            StatusSnapshot(
                stats: CheckStats(total: enabled, enabled: enabled, down: down),
                incidents: Array(repeating: Incident(uid: "1", startedAt: Date()), count: incidents), date: Date()
            ).headline
        }
        #expect(text(5, 0, 0) == "All up")
        #expect(text(5, 2, 1) == "2 down")
        #expect(text(5, 0, 1) == "1 incident")
        #expect(text(0, 0, 0) == "No checks")
    }
}
