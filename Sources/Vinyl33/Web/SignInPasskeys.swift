import WebKit

/// Google's sign-in page sees a browser without passkeys.
///
/// macOS lets only web browsers Apple has approved (a restricted
/// entitlement, which an ad-hoc signed app can't carry) use another site's
/// passkeys in a web view. WebKit still shows pages the passkey API, so
/// Google offered one, macOS refused it, and Google blamed Bluetooth on a
/// page that can't be satisfied. Told there are no passkeys, Google can ask
/// for the password, a phone prompt or a code instead.
enum SignInPasskeys {
    /// Before the page's own scripts, in every frame, on accounts.google.com
    /// only (frames without an address of their own have their page's
    /// origin). It takes the API away and nothing else: the page's contents
    /// and what's typed there are never looked at.
    ///
    /// A request made anyway gets the standard's answer for a browser
    /// without passkeys, NotSupportedError. macOS's refusal,
    /// NotAllowedError, is the one that leads to the Bluetooth page.
    static let source = """
    (() => {
        if (self.origin !== 'https://accounts.google.com') return;
        delete window.PublicKeyCredential;
        const container = window.CredentialsContainer && CredentialsContainer.prototype;
        if (!container) return;
        for (const name of ['get', 'create']) {
            const original = container[name];
            if (typeof original !== 'function') continue;
            container[name] = async function (options) {
                if (options && options.publicKey) {
                    throw new DOMException('Passkeys are not supported here.', 'NotSupportedError');
                }
                return original.apply(this, arguments);
            };
        }
    })();
    """

    @MainActor
    static func userScript() -> WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentStart,
                     forMainFrameOnly: false, in: .page)
    }
}
