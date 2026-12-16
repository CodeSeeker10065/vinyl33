import AppKit
import Observation

/// Asks GitHub for the newest release (anonymously: a plain request for the
/// public release list, nothing about the listener is sent) at launch and
/// every few hours. A newer one shows as an "Update" pill on the deck; its
/// slip (UpdateSlip) says what's new and offers to install it and relaunch
/// (UpdateInstaller), or opens its release page when it can't be installed
/// from here. Vinyl 33⅓ ▸ Check for Updates… asks right away.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let page: URL
        /// Its disk image, when GitHub lists one with a SHA-256.
        var download: Download?
        /// What's new in it, from its notes.
        var notes: [UpdateNote] = []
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
    private let replaceable: Bool
    /// A made-up release (VINYL33_SNAPSHOT_UPDATE): nothing is asked of
    /// GitHub, installed or remembered.
    private let pretend: PretendUpdate?

    /// The newer release's disk image, when the app can install it itself.
    var installable: Download? { replaceable ? available?.download : nil }

    /// What's new in it, hung from the pill.
    let slip = UpdateSlip()

    /// Shown on the deck: a newer release the listener hasn't closed, or
    /// one whose slip is out or that's being installed (from the menu too)
    /// so its progress shows.
    var pill: Release? {
        guard let available, installing || slip.isShown || available.version != dismissedVersion else { return nil }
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

    init(pretend: PretendUpdate? = .asked()) {
        self.pretend = pretend
        if let pretend {
            replaceable = pretend.installs
            available = pretend.release
            installStep = pretend.step
        } else {
            replaceable = UpdateInstaller.canReplace(Bundle.main.bundleURL)
            dismissedVersion = UserDefaults.standard.string(forKey: Self.dismissedKey)
        }
    }

    /// At launch: a first look shortly after, then every few hours.
    func start() {
        schedule()
        guard automatic, pretend == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            Task { await self?.check() }
        }
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard automatic, pretend == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
    }

    /// The newest release, or nil when the check fails (offline, rate limit…).
    @discardableResult
    func check() async -> Release?? {
        if pretend != nil { return .some(available) }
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
        if release == nil { slip.closeAtOnce() }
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
        return Release(version: version, page: page, download: download,
                       notes: UpdateNotes.read(json["body"] as? String))
    }

    func openRelease() {
        guard let available else { return }
        NSWorkspace.shared.open(available.page)
    }

    /// The pill's click: its slip comes out, or folds away.
    func update() {
        if slip.isOpen { slip.foldAway() } else { offer() }
    }

    /// Downloads the newer release, checks it, swaps it in for this app and
    /// relaunches. A release that doesn't check out changes nothing.
    func install() {
        guard let available, let download = installable, !installing else { return }
        if pretend != nil { pretendToInstall(); return }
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

    /// Only the pill's progress, then it's on offer again: for a made-up
    /// release, with nothing downloaded or changed.
    private func pretendToInstall() {
        installStep = .downloading(nil)
        Task {
            for share in 0...20 {
                try? await Task.sleep(for: .milliseconds(200))
                installStep = .downloading(Double(share) / 20)
            }
            installStep = .checking
            try? await Task.sleep(for: .seconds(2))
            installStep = nil
        }
    }

    /// Hides the deck's pill (and its slip) until a newer version than this
    /// one comes out.
    func dismissPill() {
        guard let available else { return }
        dismissedVersion = available.version
        slip.closeAtOnce()
        guard pretend == nil else { return }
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

    /// What's new, and the choice to install it: on the slip when the deck's
    /// there to hang it on, else in an alert.
    private func offer() {
        guard let available, !installing else { return }
        if slip.canHang {
            slip.open()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Vinyl 33⅓ \(available.version) is available"
        alert.informativeText = Self.alertText(available, current: Self.currentVersion, installs: installable != nil)
        guard installable != nil else {
            alert.addButton(withTitle: "Open Release Page")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn { openRelease() }
            return
        }
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Open Release Page")
        switch alert.runModal() {
        case .alertFirstButtonReturn: install()
        case .alertThirdButtonReturn: openRelease()
        default: break
        }
    }

    /// The alert's text: what happens next, then what's new by name.
    nonisolated static func alertText(_ release: Release, current: String, installs: Bool) -> String {
        let next = "You have \(current). " + (installs
            ? "Vinyl 33⅓ can download the new version, install it and relaunch; the music stops while it does."
            : "The release page has the new version to download.")
        guard !release.notes.isEmpty else { return next }
        return next + "\n\nWhat's new:\n" + release.notes.map { "• " + $0.title }.joined(separator: "\n")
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

/// Debug: a made-up newer release, to look at the pill and its slip, or to
/// try them in the running app. VINYL33_SNAPSHOT_UPDATE =
///   1.2.0              on offer ("Install and Relaunch" only plays the pill's progress)
///   1.2.0,manual       one this copy can't install itself
///   1.2.0,0.4          40% downloaded
///   1.2.0,installing   being checked
/// VINYL33_SNAPSHOT_UPDATE_NOTES = a file with its notes (else made-up ones).
struct PretendUpdate {
    var release: UpdateChecker.Release
    var installs = true
    var step: UpdateInstaller.Step?

    init(version: String, notes: String = Self.notes, installs: Bool = true) {
        // (Never fetched: install() doesn't get that far.)
        release = UpdateChecker.Release(
            version: version, page: URL(string: "https://github.com/CodeSeeker10065/vinyl33/releases")!,
            download: .init(url: URL(string: "https://github.com/")!, sha256: String(repeating: "0", count: 64)),
            notes: UpdateNotes.read(notes))
        self.installs = installs
    }

    static func asked(_ env: [String: String] = ProcessInfo.processInfo.environment) -> PretendUpdate? {
        guard let parts = env["VINYL33_SNAPSHOT_UPDATE"]?.split(separator: ",").map(String.init),
              let version = parts.first else { return nil }
        let file = env["VINYL33_SNAPSHOT_UPDATE_NOTES"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        var pretend = PretendUpdate(version: version, notes: file ?? notes)
        switch parts.dropFirst().first {
        case nil: break
        case "manual": pretend.installs = false
        case "installing": pretend.step = .checking
        case let share?: pretend.step = .downloading(Double(share))
        }
        return pretend
    }

    /// Written the way the real ones are.
    static let notes = """
        **Vinyl 33⅓** (#16, #17)

        - **Update progress**: the **Update** pill fills as a new version downloads, so you know how far it has got. Then it reads **Installing…**.
        - **Pack up your shelf**: save the records you've kept to a file, and bring them back on this Mac or another. See **File → Export Shelf…**.
        - **A safer shelf**: if the shelf's file is ever damaged, it's kept aside instead of being written over.
        - **A heads-up**: if YouTube Music changes and a control can't be found, a quiet note says so.

        Runs on Apple Silicon and Intel. Open the .dmg and drag **Vinyl 33⅓** onto **Applications**.

        The app isn't notarized, so the first launch shows macOS's "could not verify… free of malware" dialog.
        """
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
