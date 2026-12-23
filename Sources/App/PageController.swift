import AppKit
import Observation
import WebKit

/// Shows a provider's own website for the user to operate. There are no scripts here on
/// purpose: the app doesn't type into the page, click in it, or read answers from it.
@MainActor @Observable
final class PageController: NSObject, WKNavigationDelegate, WKUIDelegate {
    @ObservationIgnored let view: WKWebView
    private(set) var problem: String?
    private(set) var isLoading = false
    @ObservationIgnored private let start: URL?

    var currentURL: URL? { view.url ?? start }

    init(url: URL?) {
        start = url
        let configuration = WKWebViewConfiguration()
        // Test runs must not leave website data behind.
        if ProcessInfo.processInfo.environment[Branding.homeOverrideVariable] != nil {
            configuration.websiteDataStore = .nonPersistent()
        }
        // The user agent is left as it is: the app doesn't pretend to be another browser.
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 420, height: 500), configuration: configuration)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = false
        reload()
    }

    func reload() {
        problem = nil
        if view.url != nil { view.reload() } else if let start { view.load(URLRequest(url: start)) } else { problem = "This address can't be opened." }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        problem = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoading = false }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoading = false
        problem = "The page stopped working."
    }

    private func failed(_ error: Error) {
        isLoading = false
        let error = error as NSError
        // A page that replaces its own navigation reports a cancellation, which isn't a problem.
        guard error.code != NSURLErrorCancelled, !(error.domain == "WebKitErrorDomain" && error.code == 102) else { return }
        problem = error.localizedDescription
    }

    /// Only web pages may load, so a page can't open other apps.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let scheme = action.request.url?.scheme ?? ""
        decisionHandler(["https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel)
    }

    /// Links that want a new window open in the default browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.begin { completionHandler($0 == .OK ? panel.urls : nil) }
    }
}
