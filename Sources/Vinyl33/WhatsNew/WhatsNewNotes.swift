import Foundation

// What each release brought, for the What's New crate: read from
// Resources/WhatsNew/whats-new.json (with the pictures beside it), which
// build-app.sh puts in the app. Nothing is fetched. Every release adds its
// entry there, with no features when there's nothing to show.

/// What a feature's "Show me" opens.
enum WhatsNewAction: String, CaseIterable, Sendable {
    case albumWall, upNext, shelf, welcomeTour
}

/// One new feature: a record in the crate.
struct WhatsNewFeature: Equatable, Identifiable, Sendable {
    let version: String
    let title: String
    /// One or two plain sentences; `keys` between backticks are drawn as a
    /// key cap.
    let text: String
    /// A picture beside the JSON; nil: the sleeve gets a printed cover.
    var picture: String?
    var action: WhatsNewAction?
    /// Its place among all features ever, the oldest first: picks the
    /// sleeve's colours, so they never change and neighbours differ.
    var number = 0
    /// Its place among the ones with no picture, for their printed covers.
    var coverNumber = 0

    var id: String { version + "|" + title }
}

struct WhatsNewRelease: Equatable, Sendable {
    let version: String
    var features: [WhatsNewFeature]
}

struct WhatsNewNotes: Equatable, Sendable {
    /// Newest first, whatever order the file has them in.
    private(set) var releases: [WhatsNewRelease] = []

    static let empty = WhatsNewNotes()

    init(releases: [WhatsNewRelease] = []) {
        // Oldest first to number the features, then newest first.
        var number = 0, cover = 0
        let oldestFirst = releases.sorted { UpdateChecker.isNewer($1.version, than: $0.version) }
        self.releases = oldestFirst.map { release in
            var release = release
            for index in release.features.indices {
                release.features[index].number = number
                number += 1
                if release.features[index].picture == nil {
                    release.features[index].coverNumber = cover
                    cover += 1
                }
            }
            return release
        }.reversed()
    }

    // MARK: Reading the file

    private struct File: Decodable {
        struct Release: Decodable {
            var version: String
            var features: [Feature]
        }

        struct Feature: Decodable {
            var title: String
            var text: String
            var picture: String?
            var action: String?
        }

        var releases: [Release]
    }

    /// Throws on a file that can't be read. An action this app doesn't know
    /// is left out (no "Show me").
    init(json: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: json)
        self.init(releases: file.releases.map { release in
            WhatsNewRelease(version: release.version, features: release.features.map {
                WhatsNewFeature(version: release.version, title: $0.title, text: $0.text,
                                picture: $0.picture, action: $0.action.flatMap(WhatsNewAction.init))
            })
        })
    }

    /// The app's own notes (none when run outside the app bundle).
    static func bundled(in folder: URL? = Self.folder) -> WhatsNewNotes {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("whats-new.json")),
              let notes = try? WhatsNewNotes(json: data) else { return .empty }
        return notes
    }

    static var folder: URL? { Bundle.main.resourceURL?.appendingPathComponent("WhatsNew") }

    // MARK: Looking things up

    /// Listed, even with nothing to show.
    func lists(_ version: String) -> Bool { release(version) != nil }

    /// The entry for a version ("1.1" is "1.1.0").
    func release(_ version: String) -> WhatsNewRelease? {
        releases.first {
            !UpdateChecker.isNewer($0.version, than: version) && !UpdateChecker.isNewer(version, than: $0.version)
        }
    }

    /// Everything that came after `seen`, up to and with `current`, the
    /// newest version first.
    func features(after seen: String, upTo current: String) -> [WhatsNewFeature] {
        releases.filter {
            UpdateChecker.isNewer($0.version, than: seen) && !UpdateChecker.isNewer($0.version, than: current)
        }.flatMap(\.features)
    }

    /// What the menu item opens: everything since the version updated from
    /// (as the crate showed it then), else this version's, else the newest
    /// version up to it that has any.
    func featuresToReopen(current: String, updatedFrom: String?) -> [WhatsNewFeature] {
        if let updatedFrom {
            let since = features(after: updatedFrom, upTo: current)
            if !since.isEmpty { return since }
        }
        return releases.first {
            !UpdateChecker.isNewer($0.version, than: current) && !$0.features.isEmpty
        }?.features ?? []
    }

    // MARK: At launch

    enum AtLaunch: Equatable {
        /// The same version as last time, or an older one.
        case nothing
        /// Nothing to show, but this version counts as seen.
        case markSeen
        /// The version went up: show these once.
        case show([WhatsNewFeature])
    }

    /// `seen` is the last version whose crate was shown (nil: none stored,
    /// so either a fresh install or someone updating from before there was
    /// a crate, whom the app's own data gives away).
    func atLaunch(seen: String?, current: String, usedBefore: Bool) -> AtLaunch {
        let features: [WhatsNewFeature]
        if let seen {
            guard UpdateChecker.isNewer(current, than: seen) else { return .nothing }
            features = self.features(after: seen, upTo: current)
        } else {
            guard usedBefore else { return .markSeen }
            features = release(current)?.features ?? []
        }
        return features.isEmpty ? .markSeen : .show(features)
    }
}

/// What's remembered between launches.
struct WhatsNewMemory {
    static let seenKey = "whatsNewSeenVersion"
    /// The version updated from, so the menu reopens the same crate.
    static let updatedFromKey = "whatsNewUpdatedFrom"

    var defaults: UserDefaults = .standard

    var seen: String? { defaults.string(forKey: Self.seenKey) }
    var updatedFrom: String? { defaults.string(forKey: Self.updatedFromKey) }

    /// Never goes back: an older copy opened for a while changes nothing.
    func markSeen(_ version: String) {
        if let seen {
            guard UpdateChecker.isNewer(version, than: seen) else { return }
            defaults.set(seen, forKey: Self.updatedFromKey)
        }
        defaults.set(version, forKey: Self.seenKey)
    }

    // MARK: Used before?

    /// What the app has left behind once it's been used: its settings,
    /// the records played, the shelf, YouTube Music's own storage. Asked at
    /// launch, before this run leaves anything itself.
    static func usedBefore(defaults: UserDefaults = .standard,
                           files: [URL] = Self.traces,
                           exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> Bool {
        settings.contains { defaults.object(forKey: $0) != nil } || files.contains(where: exists)
    }

    static let settings = [
        "vinylHistory", "seenRecords", "likeHeartHintSeen", "shelfSortOrder", "shelfSource",
        "coloredVinyl", "vinylLooks", "vinylRareStayRare", "vinylStyle", "vinylLookMode", "vinylOneLook",
        "syncedLyricsEnabled",
        "autoFlipToDeck", "miniShowsLyrics", "pollingInterval", "checkForUpdatesAutomatically",
        "dismissedUpdateVersion", "panelScale.mini", "panelScale.pill", "panelScale.notch",
        "panelTopLeft.mini", "panelTopLeft.pill",
    ]

    static var traces: [URL] {
        var urls = [ShelfStore.defaultFolder].compactMap { $0 }
        if let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first,
           let id = Bundle.main.bundleIdentifier {
            urls.append(library.appendingPathComponent("WebKit").appendingPathComponent(id))
        }
        return urls
    }
}
