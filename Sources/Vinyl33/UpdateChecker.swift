import AppKit
import Observation

/// Asks GitHub for the newest release (anonymously: a plain request for the
/// public release list, nothing about the listener is sent) at launch and
/// every few hours. A newer one shows as an "Update" pill on the deck that
/// opens its release page; Vinyl 33⅓ ▸ Check for Updates… asks right away.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    /// A release newer than this app, once one is found.
    private(set) var available: Release?
    /// The version whose pill the listener closed (the menu still offers it).
    private(set) var dismissedVersion: String?

    /// Shown on the deck: a newer release the listener hasn't closed.
    var pill: Release? {
        guard let available, available.version != dismissedVersion else { return nil }
        return available
    }

    nonisolated static let autoCheckKey = "checkForUpdatesAutomatically"
    private static let dismissedKey = "dismissedUpdateVersion"
    private static let latestURL = URL(string: "https://api.github.com/repos/CodeSeeker10065/vinyl33/releases/latest")!
    private static let interval: TimeInterval = 6 * 60 * 60

    private var timer: Timer?
    private var checking = false

    /// VINYL33_PRETEND_VERSION=1.1.0 tries the update flow against the real releases.
    static var currentVersion: String {
        ProcessInfo.processInfo.environment["VINYL33_PRETEND_VERSION"]
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var automatic: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey)
            schedule()
        }
    }

    private init() {
        dismissedVersion = UserDefaults.standard.string(forKey: Self.dismissedKey)
        // Snapshot hook: VINYL33_SNAPSHOT_UPDATE=1.2.0 fakes a newer release.
        if let fake = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_UPDATE"] {
            available = Release(version: fake, page: URL(string: "https://github.com")!)
            dismissedVersion = nil
        }
    }

    /// At launch: a first look shortly after, then every few hours.
    func start() {
        schedule()
        guard automatic else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            Task { await self?.check() }
        }
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard automatic else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
    }

    /// The newest release, or nil when the check fails (offline, rate limit…).
    @discardableResult
    func check() async -> Release?? {
        guard !checking else { return nil }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: Self.latestURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Vinyl33", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:))
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let release = Self.isNewer(version, than: Self.currentVersion)
            ? Release(version: version, page: page) : nil
        available = release
        return .some(release)
    }

    func openRelease() {
        guard let available else { return }
        NSWorkspace.shared.open(available.page)
    }

    /// Hides the deck's pill until a newer version than this one comes out.
    func dismissPill() {
        guard let available else { return }
        dismissedVersion = available.version
        UserDefaults.standard.set(available.version, forKey: Self.dismissedKey)
    }

    /// Vinyl 33⅓ ▸ Check for Updates…: asks now and says what it found.
    func checkFromMenu() {
        if available != nil {
            offer()
            return
        }
        Task {
            let result = await check()
            let alert = NSAlert()
            switch result {
            case .some(.some):
                offer()
                return
            case .some(.none):
                alert.messageText = "You're up to date"
                alert.informativeText = "Vinyl 33⅓ \(Self.currentVersion) is the newest version."
            case .none:
                alert.messageText = "Couldn't check for updates"
                alert.informativeText = "GitHub couldn't be reached. Try again in a little while."
            }
            alert.runModal()
        }
    }

    private func offer() {
        guard let available else { return }
        let alert = NSAlert()
        alert.messageText = "Vinyl 33⅓ \(available.version) is available"
        alert.informativeText = "You have \(Self.currentVersion). The release page has the new version to download."
        alert.addButton(withTitle: "Open Release Page")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { openRelease() }
    }

    /// Dotted versions compared number by number ("1.10" > "1.9", "1.1" == "1.1.0").
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// The app menu's update items.
@MainActor
enum UpdateMenu {
    static func items() -> [NSMenuItem] {
        let check = NSMenuItem(title: "Check for Updates…",
                               action: #selector(Target.check(_:)), keyEquivalent: "")
        check.target = Target.shared
        let auto = NSMenuItem(title: "Check Automatically",
                              action: #selector(Target.toggleAuto(_:)), keyEquivalent: "")
        auto.target = Target.shared
        return [check, auto]
    }

    @MainActor
    final class Target: NSObject, NSMenuItemValidation {
        static let shared = Target()

        @objc func check(_ sender: Any?) { UpdateChecker.shared.checkFromMenu() }
        @objc func toggleAuto(_ sender: Any?) { UpdateChecker.shared.automatic.toggle() }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            let checker = UpdateChecker.shared
            if item.action == #selector(check(_:)) {
                item.title = checker.available.map { "Update to \($0.version)…" } ?? "Check for Updates…"
            } else {
                item.state = checker.automatic ? .on : .off
            }
            return true
        }
    }
}
