import AppKit
import Observation
import os

/// Whether the parts of YouTube Music's page the app drives are still where
/// YTMusicJS looks for them. YTM changes its page now and then; when it
/// does, features stop working without a word. A look every minute
/// (YTMusicJS.probe) turns that into a quiet note on the deck instead.
/// Only parts that ought to be there count (no queue before a song has
/// played, no like buttons signed out), and only once missed a few looks
/// running, so a page still rendering isn't taken for a change.
struct PageCheck {
    /// One look at the page: what's going on, and which parts were found.
    struct Report: Decodable, Equatable {
        var app: Bool
        var playing: Bool
        var track: Bool
        var signedIn: Bool
        var found: [String: Bool]
    }

    /// The parts looked for (raw values are YTMusicJS.probe's names).
    enum Part: String, CaseIterable {
        case bar, video, playPause, next, previous, progress, title
        case shuffle, `repeat`, like, queue, lyrics, search

        var label: String {
            switch self {
            case .bar: "player bar"
            case .video: "player"
            case .playPause: "play button"
            case .next: "next button"
            case .previous: "previous button"
            case .progress: "progress bar"
            case .title: "song title"
            case .shuffle: "shuffle button"
            case .repeat: "repeat button"
            case .like: "like buttons"
            case .queue: "Up next queue"
            case .lyrics: "lyrics tab"
            case .search: "search box"
            }
        }
    }

    /// Looks running a part must be missed to count as gone.
    static let strikes = 3
    /// First look after launch, then one a minute (seconds).
    static let firstLook: TimeInterval = 20
    static let interval: TimeInterval = 60

    static func parse(_ raw: String) -> Report? {
        try? JSONDecoder().decode(Report.self, from: Data(raw.utf8))
    }

    /// The parts that ought to be on the page as it is. Off YouTube Music
    /// (the sign-in pages) nothing; the search box always; the player bar
    /// while something plays, and its controls whenever it's there (with
    /// no bar they can't be looked for); the player, the queue and the
    /// lyrics tab once a song is loaded; its like buttons signed in.
    static func expected(in report: Report) -> [Part] {
        guard report.app else { return [] }
        var parts: [Part] = [.search]
        if report.playing || report.found[Part.bar.rawValue] == true { parts.append(.bar) }
        if report.found[Part.bar.rawValue] == true {
            parts += [.playPause, .next, .previous, .progress, .title, .shuffle, .repeat]
        }
        if report.track {
            parts += [.video, .queue, .lyrics]
            if report.signedIn { parts.append(.like) }
        }
        return parts
    }

    /// Looks running each part has been missed while it ought to be there
    /// (a look where it needn't be leaves the count as it is).
    private var misses: [Part: Int] = [:]
    /// The parts the warning named: it's only ever given once.
    private(set) var reported: [Part]?

    /// Take in a look. The parts to warn about, the first time any part has
    /// been missed `strikes` looks running; nil otherwise.
    mutating func note(_ report: Report) -> [Part]? {
        guard reported == nil else { return nil }
        for part in Self.expected(in: report) {
            misses[part] = report.found[part.rawValue] == true ? 0 : misses[part, default: 0] + 1
        }
        let gone = Part.allCases.filter { misses[$0, default: 0] >= Self.strikes }
        guard !gone.isEmpty else { return nil }
        reported = gone
        return gone
    }

    /// A new GitHub issue, filled in with what wasn't found.
    static func issueURL(missing: [Part], version: String) -> URL {
        let names = missing.map(\.label).joined(separator: ", ")
        var url = URLComponents(string: "https://github.com/CodeSeeker10065/vinyl33/issues/new")!
        url.queryItems = [
            URLQueryItem(name: "title", value: "YouTube Music changed: \(names) not found"),
            URLQueryItem(name: "body", value: """
                Vinyl 33⅓ \(version) couldn't find these on YouTube Music's page: \(names).

                What stopped working:
                """),
        ]
        return url.url!
    }
}

/// The deck's note that YouTube Music's page changed (PageCheck), with a
/// link to report it. Closing it hides it until the next launch.
@MainActor
@Observable
final class PageWarning {
    static let shared = PageWarning()

    /// The parts found gone (empty: nothing to warn about).
    private(set) var missing: [PageCheck.Part] = []
    private var dismissed = false

    /// Shown on the deck: parts gone, and the note not closed.
    var pill: [PageCheck.Part]? { missing.isEmpty || dismissed ? nil : missing }

    @ObservationIgnored private var check = PageCheck()
    private static let log = Logger(subsystem: "com.tohjingwei.vinyl33", category: "page")

    private init() {
        // Snapshot hook: VINYL33_SNAPSHOT_PAGE=queue,lyrics fakes those gone.
        if let fake = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_PAGE"] {
            missing = fake.split(separator: ",").compactMap { PageCheck.Part(rawValue: String($0)) }
        }
    }

    func note(_ report: PageCheck.Report) {
        guard let gone = check.note(report) else { return }
        let names = gone.map(\.label).joined(separator: ", ")
        Self.log.error("YouTube Music's page changed: no \(names, privacy: .public) found")
        missing = gone
    }

    func dismiss() { dismissed = true }

    func report() {
        NSWorkspace.shared.open(PageCheck.issueURL(missing: missing, version: UpdateChecker.currentVersion))
    }
}
