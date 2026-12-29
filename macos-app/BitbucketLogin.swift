import AppKit
import SwiftUI
import WebKit

/// One Bitbucket sign-in in a real browser view. It runs unseen while the remembered session still works,
/// and the same view is put on screen when a person is needed.
@MainActor final class BitbucketLogin: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    struct SignedIn {
        let session: BitbucketSession
        let identity: BitbucketSession.Identity
        let email: String?
    }
    enum Quiet { case signedIn(SignedIn), needsPerson, failed(String) }

    /// The account this sign-in was opened for, if any.
    let accountId: String?
    let forPipeline: Bool
    let browser: UUID
    @Published private(set) var problem = ""
    @Published private(set) var popupOpen = false

    let container = NSView()
    private let webView: WKWebView
    private var popup: WKWebView?
    private let network: URLSession
    private var lastCookie = ""
    private var nextCheck = Date.distantPast
    private var nextLoad: Date?
    private var openedSettings = false
    /// Bitbucket or the network refused; no sign-in can fix that.
    private var refused = false

    private static let signInURL = URL(string: "https://bitbucket.org/account/signin/")!
    private static let settingsURL = URL(string: "https://bitbucket.org/account/settings/")!

    init(browser: UUID, accountId: String?, forPipeline: Bool, network: URLSession) {
        self.browser = browser
        self.accountId = accountId
        self.forPipeline = forPipeline
        self.network = network
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = BitbucketBrowsers.store(browser)
        configuration.applicationNameForUserAgent = "Version/18.5 Safari/605.1.15"
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        // A real size, so the page lays out as a desktop page while it is not on screen.
        container.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
        webView = WKWebView(frame: container.bounds, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        show(webView)
        webView.load(URLRequest(url: Self.signInURL))
    }

    private func show(_ view: NSView) {
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
    }

    // MARK: Waiting for a session

    /// Waits for the person to finish; nil when cancelled.
    func waitForSignIn() async -> SignedIn? {
        while !Task.isCancelled {
            if let nextLoad, Date() >= nextLoad {
                self.nextLoad = nil
                webView.load(URLRequest(url: Self.signInURL))
            }
            if let done = await check() { return Task.isCancelled ? nil : done }
            try? await Task.sleep(for: .seconds(1))
        }
        return nil
    }

    /// Uses only what this browser remembers. Nothing is shown and nobody is asked.
    func connectQuietly() async -> Quiet {
        let deadline = Date().addingTimeInterval(40)
        var waitingSince: Date?
        while !Task.isCancelled, Date() < deadline {
            if let done = await check() { return .signedIn(done) }
            if refused || nextLoad != nil { return .failed(problem) }
            // A remembered Atlassian session passes through its page by itself; standing still there means it asks for a person.
            if !webView.isLoading, let host = webView.url?.host, host != "bitbucket.org" {
                let since = waitingSince ?? Date()
                waitingSince = since
                if Date().timeIntervalSince(since) > 8 { return .needsPerson }
            } else { waitingSince = nil }
            try? await Task.sleep(for: .seconds(1))
        }
        return .needsPerson
    }

    /// Reports a session only after Bitbucket has confirmed who is signed in.
    private func check() async -> SignedIn? {
        // While the person is on Atlassian/Google/SSO there is nothing to verify yet.
        guard webView.url?.host == "bitbucket.org", !webView.isLoading else { return nil }
        let cookie = BitbucketSession.cookieHeader(from: await webView.configuration.websiteDataStore.httpCookieStore.allCookies())
        guard !cookie.isEmpty, cookie != lastCookie || Date() >= nextCheck else { return nil }
        lastCookie = cookie
        nextCheck = Date().addingTimeInterval(15)
        do {
            let identity = try await BitbucketSession.identity(cookie: cookie, using: network)
            var csrf = BitbucketSession.csrf(inCookieHeader: cookie)
            if csrf.isEmpty { csrf = await csrfInPage() }
            guard !csrf.isEmpty else {
                if openedSettings {
                    problem = "Đã đăng nhập \(identity.displayName) nhưng Bitbucket chưa cấp CSRF. App đang tự thử lại."
                } else {
                    openedSettings = true
                    nextCheck = Date().addingTimeInterval(3)
                    webView.load(URLRequest(url: Self.settingsURL))
                }
                return nil
            }
            problem = ""
            return SignedIn(session: BitbucketSession(cookie: cookie, csrfToken: csrf), identity: identity,
                            email: await BitbucketSession.email(cookie: cookie, using: network))
        } catch BitbucketSession.Failure.notSignedIn {
            refused = false
            problem = ""
        } catch {
            guard !Task.isCancelled else { return nil }
            refused = true
            problem = error.localizedDescription
        }
        return nil
    }

    private func csrfInPage() async -> String {
        guard webView.url?.host == "bitbucket.org" else { return "" }
        let script = "(document.querySelector('input[name=csrfmiddlewaretoken]')||{}).value||(document.querySelector('meta[name=csrf-token]')||{}).content||''"
        return BitbucketSession.cleanCsrf((try? await webView.evaluateJavaScript(script)) as? String ?? "")
    }

    func stop() {
        closePopup()
        webView.stopLoading()
    }

    // MARK: Google/SSO window

    func closePopup() {
        popup?.removeFromSuperview()
        popup = nil
        popupOpen = false
    }

    // Google/SSO sign-in opens a second window; without this it silently does nothing.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        closePopup()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        show(view)
        popup = view
        popupOpen = true
        return view
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popup { closePopup() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === self.webView, nextLoad == nil, !refused { problem = "" }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        // -999: replaced by another navigation; 102: handed over to another app.
        guard webView === self.webView, code != NSURLErrorCancelled, code != 102 else { return }
        problem = "Không tải được Bitbucket: \(error.localizedDescription)"
        nextLoad = Date().addingTimeInterval(5)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
}

/// Each account keeps its own signed-in browser, so renewing one never signs another out.
@MainActor enum BitbucketBrowsers {
    /// The single browser used up to 0.3.42; an account without its own browser may still be signed in there.
    private static let shared = UUID(uuidString: "6B1F0C52-3D0E-4E0B-9A57-2C8E5B7D1A40")!
    private static let key = "bitbucketBrowsers"
    /// Held so that cookies without an expiry date live until the app quits.
    private static var open: [UUID: WKWebsiteDataStore] = [:]

    private static var saved: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func store(_ id: UUID) -> WKWebsiteDataStore {
        if let known = open[id] { return known }
        let store = WKWebsiteDataStore(forIdentifier: id)
        open[id] = store
        return store
    }

    static func browser(of accountId: String) -> UUID { saved[accountId].flatMap(UUID.init(uuidString:)) ?? shared }
    static func remember(_ browser: UUID, for accountId: String) { saved[accountId] = browser.uuidString }
    static func forget(_ accountId: String) { saved[accountId] = nil }

    /// Removes browsers left by abandoned or replaced sign-ins. Only ones not used since launch can be removed.
    /// Call it once a web view exists: listing the stores before WebKit has started crashes.
    static func removeUnused() async {
        for id in await WKWebsiteDataStore.allDataStoreIdentifiers {
            guard id != shared, open[id] == nil, !saved.values.contains(id.uuidString) else { continue }
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
    }
}

/// Bitbucket itself, edge to edge in the app's detail area. It has no controls of its own:
/// signing in ends it, and the app's navigation leaves it.
struct BitbucketLoginPage: View {
    @ObservedObject var login: BitbucketLogin

    var body: some View {
        VStack(spacing: 0) {
            if !login.problem.isEmpty {
                InlineNotice(tone: .warning, title: "Chưa đăng nhập được, app đang tự thử lại", message: login.problem) { EmptyView() }
                    .padding(Space.m)
                Hairline()
            }
            BitbucketWebView(container: login.container)
        }
        .animation(Motion.fade, value: login.problem)
    }
}

private struct BitbucketWebView: NSViewRepresentable {
    let container: NSView
    func makeNSView(context: Context) -> NSView { container }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
