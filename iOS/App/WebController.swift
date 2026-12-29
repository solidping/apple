import AuthenticationServices
import SolidPingKit
import UIKit
import WebKit

/// Owns the web view that shows the dashboard: keeps navigation on the server,
/// hands sign-ins with a provider to the system browser, and reports the
/// dashboard's session to the native side.
@MainActor
final class WebController: NSObject {
    let webView: WKWebView
    private let server: URL
    private let onStorage: ([String: String]) -> Void
    private let onMenu: (MenuMessage) -> Void
    private var signIn: ASWebAuthenticationSession?

    private static let handler = "session"
    private static let menuHandler = "menu"

    /// What the dashboard says about its menu (`web/dash0/src/lib/native-app.ts`).
    enum MenuMessage: String {
        case shown = "menu-shown"
        case hidden = "menu-hidden"
        case openSettings = "open-settings"
    }

    /// Reports the session keys at load and after each write. The dashboard
    /// writes them from its own page, where no `storage` event fires.
    private static let script = """
    window.solidpingApp = {
      postMessage: (message) => webkit.messageHandlers.\(menuHandler).postMessage(message),
    };
    (() => {
      const keys = ['solidping_session_token', 'solidping_refresh_token', 'solidping_expires_at', 'solidping_org'];
      let queued = false;
      const report = () => {
        queued = false;
        const values = {};
        for (const key of keys) {
          const value = localStorage.getItem(key);
          if (value !== null) values[key] = value;
        }
        webkit.messageHandlers.\(handler).postMessage(values);
      };
      for (const name of ['setItem', 'removeItem', 'clear']) {
        const original = Storage.prototype[name];
        Storage.prototype[name] = function (...args) {
          const result = original.apply(this, args);
          if (this === window.localStorage && !queued) {
            queued = true;
            setTimeout(report, 0);
          }
          return result;
        };
      }
      report();
    })();
    """

    init(
        server: URL, start: URL, onStorage: @escaping ([String: String]) -> Void,
        onMenu: @escaping (MenuMessage) -> Void
    ) {
        self.server = server
        self.onStorage = onStorage
        self.onMenu = onMenu
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.applicationNameForUserAgent = "SolidPingApp/iOS"
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.script, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(MessageProxy(self), name: Self.handler)
        configuration.userContentController.add(MessageProxy(self), name: Self.menuHandler)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.accessibilityIdentifier = "dashboard-web-view"
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(reload(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        load(start)
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func clearData() async {
        let store = webView.configuration.websiteDataStore
        let host = server.host() ?? ""
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        await store.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            for: records.filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }
        )
    }

    @objc private func reload(_ sender: UIRefreshControl) {
        if webView.url == nil { load(Server.dashboard(server)) } else { webView.reload() }
        sender.endRefreshing()
    }

    fileprivate func received(_ message: WKScriptMessage) {
        let origin = message.frameInfo.securityOrigin
        var source = URLComponents()
        source.scheme = origin.protocol
        source.host = origin.host
        source.port = origin.port == 0 ? nil : origin.port
        guard message.frameInfo.isMainFrame, let url = source.url, Server.isSameOrigin(url, server) else { return }
        if let storage = message.body as? [String: String] {
            onStorage(storage)
        } else if let message = (message.body as? String).flatMap(MenuMessage.init) {
            onMenu(message)
        }
    }

    private func startSignIn(_ url: URL) {
        let pkce = Server.pkce()
        guard let target = Server.systemSignIn(url, challenge: pkce.challenge, on: server) else { return }
        let session = ASWebAuthenticationSession(
            url: target, callbackURLScheme: Server.signInScheme
        ) { [weak self] callback, _ in
            Task { @MainActor in
                guard let self else { return }
                self.signIn = nil
                if let callback,
                   let page = Server.completeSignIn(callback: callback, verifier: pkce.verifier, on: self.server) {
                    self.load(page)
                }
            }
        }
        session.presentationContextProvider = self
        signIn = session
        session.start()
    }

    private func showError(_ error: any Error) {
        let error = error as NSError
        // A cancelled load, or one this class took over, is not a failure.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", error.code == 102 { return }
        let alert = UIAlertController(
            title: server.host().map { String(localized: "Cannot reach \($0)") } ?? String(localized: "Cannot reach the server"),
            message: error.localizedDescription, preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: String(localized: "Try again"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.load(self.webView.url ?? Server.dashboard(self.server))
        })
        alert.addAction(UIAlertAction(title: String(localized: "Close"), style: .cancel))
        present(alert)
    }

    private func present(_ controller: UIViewController) {
        webView.window?.rootViewController?.present(controller, animated: true)
    }
}

extension WebController: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        // Embedded frames (a captcha, a chart) load where the page says.
        if let target = action.targetFrame, !target.isMainFrame { return .allow }
        if Server.signInProvider(url, on: server) != nil {
            startSignIn(url)
            return .cancel
        }
        if Server.isSameOrigin(url, server) || url.scheme == "about" { return .allow }
        if ["https", "http", "mailto", "tel"].contains(url.scheme) { await UIApplication.shared.open(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        onMenu(.hidden)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        showError(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    /// `target="_blank"`: same server here, the rest was sent to the browser.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url, Server.isSameOrigin(url, server) { load(url) }
        return nil
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in continuation.resume(returning: true) })
            present(alert)
        }
    }
}

extension WebController: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        webView.window ?? ASPresentationAnchor()
    }
}

/// The content controller retains its handlers: this breaks the cycle.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: WebController?

    init(_ target: WebController) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.received(message)
    }
}
