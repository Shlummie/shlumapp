import SwiftUI
import UIKit
import WebKit

/// Load state of the dashboard page, reported by `BotWebView`.
enum BotPageState: Equatable {
    case loading
    case loaded
    case failed(String)
}

/// The hosted dashboard page in a web view on the Blend ground, with pull to refresh.
/// `reloadToken` changes force a reload.
struct BotWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    @Binding var state: BotPageState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: $state)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        let ground = UIColor(Blend.ground)
        webView.backgroundColor = ground
        webView.underPageBackgroundColor = ground
        webView.scrollView.backgroundColor = ground
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.allowsBackForwardNavigationGestures = false

        let refresh = UIRefreshControl()
        refresh.tintColor = UIColor(Blend.muted)
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pulledToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        context.coordinator.webView = webView
        context.coordinator.load(url, reloadToken: reloadToken)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.state = $state
        context.coordinator.load(url, reloadToken: reloadToken)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var state: Binding<BotPageState>
        weak var webView: WKWebView?
        private var loadedURL: URL?
        private var loadedToken: Int?

        init(state: Binding<BotPageState>) {
            self.state = state
        }

        func load(_ url: URL, reloadToken: Int) {
            guard let webView, url != loadedURL || reloadToken != loadedToken else { return }
            loadedURL = url
            loadedToken = reloadToken
            state.wrappedValue = .loading
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
        }

        @objc func pulledToRefresh(_ control: UIRefreshControl) {
            webView?.reload()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.scrollView.refreshControl?.endRefreshing()
            state.wrappedValue = .loaded
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(webView, error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(webView, error)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse
        ) async -> WKNavigationResponsePolicy {
            if let http = navigationResponse.response as? HTTPURLResponse,
               navigationResponse.isForMainFrame,
               !(200..<400).contains(http.statusCode) {
                state.wrappedValue = .failed("The dashboard answered with HTTP \(http.statusCode).")
                return .cancel
            }
            return .allow
        }

        private func fail(_ webView: WKWebView, _ error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            let nsError = error as NSError
            // A cancelled load is replaced by a newer one, or by the HTTP status message above.
            guard nsError.code != NSURLErrorCancelled, nsError.code != 102 else { return }
            state.wrappedValue = .failed(error.localizedDescription)
        }
    }
}
