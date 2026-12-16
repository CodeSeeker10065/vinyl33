import Foundation
import Testing
import WebKit
@testable import Vinyl33

/// Local pages in an offscreen web view with the app's own configuration:
/// nothing is fetched, and no passkey request ever reaches macOS.
@MainActor
@Suite struct SignInPasskeysTests {
    private static let signIn = "https://accounts.google.com/v3/signin/identifier"

    @Test func runsFirstInEveryFrame() throws {
        let scripts = PlayerWebView.configuration().userContentController.userScripts
        let script = try #require(scripts.first { $0.source == SignInPasskeys.source })
        #expect(script.injectionTime == .atDocumentStart)
        #expect(!script.isForMainFrameOnly)
    }

    /// The checks Google's sign-in script makes, made by the page's first script.
    @Test func googleSeesNoPasskeysFromItsFirstScript() async throws {
        let page = try await Page(at: Self.signIn, html: """
            <script>
            window.seen = [window.PublicKeyCredential ? 1 : 2, typeof PublicKeyCredential,
                           'PublicKeyCredential' in window, !!navigator.credentials].join();
            </script>
            """)
        #expect(try await page.run("return window.seen") == "2,undefined,false,true")
    }

    @Test(arguments: ["get", "create"])
    func aPasskeyRequestIsAnsweredAsUnsupported(_ name: String) async throws {
        let page = try await Page(at: Self.signIn)
        // Never let WebKit's own answer it: that would be a real request.
        try #require(try await page.run(Self.isNative(name)) == "false")
        let answer = try await page.run("""
            const asked = navigator.credentials.\(name)({ publicKey: { challenge: new Uint8Array(16) } });
            if (!(asked instanceof Promise)) return 'not a promise';
            return asked.then(() => 'answered', error => (error instanceof DOMException) + ' ' + error.name);
            """)
        #expect(answer == "true NotSupportedError")
    }

    /// Anything else goes to WebKit, as the page sent it.
    @Test func otherCredentialRequestsPassThrough() async throws {
        let configuration = WKWebViewConfiguration()
        // Stands in for WebKit's own get.
        configuration.userContentController.addUserScript(WKUserScript(source: """
            CredentialsContainer.prototype.get = async function (options) {
                return [this === navigator.credentials, arguments.length, options && options.mediation].join();
            };
            """, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        configuration.userContentController.addUserScript(SignInPasskeys.userScript())
        let page = try await Page(at: Self.signIn, configuration: configuration)
        #expect(try await page.run("return navigator.credentials.get({ mediation: 'silent' })") == "true,1,silent")
        #expect(try await page.run("return navigator.credentials.get()") == "true,0,")
    }

    @Test func framesInsideTheSignInPageSeeNoneEither() async throws {
        let page = try await Page(at: Self.signIn, html: "<iframe srcdoc='<p>inner</p>'></iframe>")
        #expect(try await page.run("return typeof frames[0].PublicKeyCredential") == "undefined")
        #expect(try await page.run("return String(frames[0].CredentialsContainer.prototype.get"
            + ".toString().includes('[native code]'))") == "false")
    }

    /// YouTube Music, Google's other sites and lookalikes keep the web as it is.
    @Test(arguments: ["https://music.youtube.com/", "https://www.youtube.com/signin",
                      "https://myaccount.google.com/", "https://accounts.google.com.example.org/",
                      "https://example.org/accounts.google.com"])
    func otherPagesAreLeftAlone(_ address: String) async throws {
        let page = try await Page(at: address, html: "<iframe srcdoc='<p>inner</p>'></iframe>")
        #expect(try await page.run("return typeof PublicKeyCredential") == "function")
        #expect(try await page.run("return typeof frames[0].PublicKeyCredential") == "function")
        #expect(try await page.run(Self.isNative("get")) == "true")
        #expect(try await page.run(Self.isNative("create")) == "true")
    }

    private static func isNative(_ name: String) -> String {
        "return String(CredentialsContainer.prototype.\(name).toString().includes('[native code]'))"
    }
}

/// A local page, loaded as if it came from `address`.
@MainActor
private final class Page: NSObject, WKNavigationDelegate {
    private struct Ended: Error {}

    private let web: WKWebView
    private var loaded: CheckedContinuation<Void, any Error>?

    init(at address: String, html: String = "<p>page</p>",
         configuration: WKWebViewConfiguration = PlayerWebView.configuration()) async throws {
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(html, baseURL: URL(string: address))
        }
    }

    func run(_ script: String) async throws -> String? {
        try await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page) as? String
    }

    private func end(_ result: Result<Void, any Error>) {
        loaded?.resume(with: result)
        loaded = nil
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) { end(.success(())) }
    func webView(_: WKWebView, didFail _: WKNavigation!, withError error: any Error) { end(.failure(error)) }
    func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: any Error) {
        end(.failure(error))
    }
    func webViewWebContentProcessDidTerminate(_: WKWebView) { end(.failure(Ended())) }
}
