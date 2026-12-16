import WebKit

/// The audio engine: one always-alive WKWebView hosting music.youtube.com.
/// It stays attached to the window (alpha 0 in deck mode) so playback never
/// gets throttled or suspended.
@MainActor
enum PlayerWebView {
    // Present as Safari — Google blocks sign-in from "insecure" embedded
    // browsers, but a WKWebView with Safari's UA is indistinguishable.
    static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    static func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default() // persistent login
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.userContentController.addUserScript(SignInPasskeys.userScript())
        return configuration
    }

    static func make() -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: configuration())
        webView.customUserAgent = safariUserAgent
        webView.allowsMagnification = true
        webView.allowsBackForwardNavigationGestures = true
        webView.underPageBackgroundColor = NSColor(calibratedWhite: 0.05, alpha: 1)
        if #available(macOS 13.3, *) {
            webView.isInspectable = true
        }
        webView.load(URLRequest(url: URL(string: "https://music.youtube.com")!))
        return webView
    }
}
