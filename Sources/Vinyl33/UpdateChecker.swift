import AppKit
import Observation

/// Asks GitHub for the newest release (anonymously: a plain request for the
/// public release list, nothing about the listener is sent) at launch and
/// every few hours. A newer one shows as an "Update" pill on the deck that
/// offers to install it and relaunch (UpdateInstaller), or opens its release
/// page when it can't be installed from here; Vinyl 33⅓ ▸ Check for Updates…
/// asks right away.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let page: URL
        /// Its disk image, when GitHub lists one with a SHA-256.
        var download: Download?
    }

    struct Download: Equatable {
        let url: URL
        let sha256: String
    }

    /// A release newer than this app, once one is found.
    private(set) var available: Release?
    /// The version whose pill the listener closed (the menu still offers it).
    private(set) var dismissedVersion: String?
    /// How far installing the newer release has got, while it does.
    private(set) var installStep: UpdateInstaller.Step?
    /// The newer release is being downloaded and put in.
    var installing: Bool { installStep != nil }

    /// Whether this copy of the app can be swapped where it stands.
    private let replaceable = UpdateInstaller.canReplace(Bundle.main.bundleURL)

    /// The newer release's disk image, when the app can install it itself.
    var installable: Download? { replaceable ? available?.download : nil }

    /// Shown on the deck: a newer release the listener hasn't closed, or
    /// one being installed (from the menu too) so its progress shows.
    var pill: Release? {
        guard let available, installing || available.version != dismissedVersion else { return nil }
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
        // Snapshot hook: VINYL33_SNAPSHOT_UPDATE=1.2.0 fakes a newer release,
        // 1.2.0,0.4 one 40% downloaded, 1.2.0,installing one being checked.
        if let fake = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_UPDATE"] {
            let parts = fake.split(separator: ",").map(String.init)
            available = Release(version: parts.first ?? fake, page: URL(string: "https://github.com")!)
            dismissedVersion = nil
            if parts.count > 1 {
                installStep = parts[1] == "installing" ? .checking : .downloading(Double(parts[1]))
            }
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
              let found = Self.release(from: json)
        else { return nil }
        let release = Self.isNewer(found.version, than: Self.currentVersion) ? found : nil
        available = release
        return .some(release)
    }

    /// The release in GitHub's answer. Its disk image is the .dmg served
    /// from github.com over https that GitHub lists a SHA-256 for.
    nonisolated static func release(from json: [String: Any]) -> Release? {
        guard let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:))
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let assets = json["assets"] as? [[String: Any]] ?? []
        let download = assets.lazy.compactMap { asset -> Download? in
            guard let name = asset["name"] as? String, name.hasSuffix(".dmg"),
                  let url = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
                  url.scheme == "https", url.host == "github.com",
                  let digest = asset["digest"] as? String, digest.hasPrefix("sha256:")
            else { return nil }
            let sha256 = digest.dropFirst("sha256:".count).lowercased()
            guard sha256.count == 64, sha256.allSatisfy(\.isHexDigit) else { return nil }
            return Download(url: url, sha256: sha256)
        }.first
        return Release(version: version, page: page, download: download)
    }

    func openRelease() {
        guard let available else { return }
        NSWorkspace.shared.open(available.page)
    }

    /// The pill's click: offers to install the newer release, or opens its
    /// page when it can't be installed from here.
    func update() {
        if installable != nil { offer() } else { openRelease() }
    }

    /// Downloads the newer release, checks it, swaps it in for this app and
    /// relaunches. A release that doesn't check out changes nothing.
    func install() {
        guard let available, let download = installable, !installing else { return }
        installStep = .downloading(nil)
        let target = Bundle.main.bundleURL
        let identifier = Bundle.main.bundleIdentifier ?? ""
        Task {
            do {
                let staged = try await UpdateInstaller.fetch(download, version: available.version,
                                                             identifier: identifier, beside: target) { step in
                    Task { @MainActor in self.installStep = Self.step(self.installStep, then: step) }
                }
                try UpdateInstaller.swap(staged: staged, target: target,
                                         waitingFor: ProcessInfo.processInfo.processIdentifier, relaunch: true)
                NSApp.terminate(nil)
            } catch {
                installStep = nil
                let alert = NSAlert()
                alert.messageText = "Couldn't install Vinyl 33⅓ \(available.version)"
                alert.informativeText = "The download failed or didn't check out, so nothing was changed. The release page has the new version to download."
                alert.addButton(withTitle: "Open Release Page")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn { openRelease() }
            }
        }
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
        guard let available, !installing else { return }
        let alert = NSAlert()
        alert.messageText = "Vinyl 33⅓ \(available.version) is available"
        guard installable != nil else {
            alert.informativeText = "You have \(Self.currentVersion). The release page has the new version to download."
            alert.addButton(withTitle: "Open Release Page")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn { openRelease() }
            return
        }
        alert.informativeText = "You have \(Self.currentVersion). Vinyl 33⅓ can download the new version, install it and relaunch; the music stops while it does."
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Open Release Page")
        switch alert.runModal() {
        case .alertFirstButtonReturn: install()
        case .alertThirdButtonReturn: openRelease()
        default: break
        }
    }

    /// The install's step once `incoming` is heard. Reports can arrive out
    /// of order: the download's share never goes back, a late download
    /// report doesn't undo checking, and a finished or failed install
    /// (nil) stays gone.
    nonisolated static func step(_ current: UpdateInstaller.Step?,
                                 then incoming: UpdateInstaller.Step) -> UpdateInstaller.Step? {
        switch (current, incoming) {
        case (nil, _): nil
        case (.checking, .downloading): .checking
        case let (.downloading(had?), .downloading(heard)): .downloading(max(had, heard ?? 0))
        default: incoming
        }
    }

    /// What the pill and the menu say for a step.
    nonisolated static func label(_ step: UpdateInstaller.Step) -> String {
        switch step {
        case .downloading(let share?): "Downloading \(Int(share * 100))%"
        case .downloading(nil): "Downloading…"
        case .checking: "Installing…"
        }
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
                if let step = checker.installStep {
                    item.title = "Updating — \(UpdateChecker.label(step))"
                    return false
                }
                item.title = checker.available.map { "Update to \($0.version)…" } ?? "Check for Updates…"
            } else {
                item.state = checker.automatic ? .on : .off
            }
            return true
        }
    }
}
