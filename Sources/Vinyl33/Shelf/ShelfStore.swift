import AppKit
import ImageIO
import Observation

/// A song on a shelved album or mixtape.
struct ShelfTrack: Codable, Equatable, Sendable {
    var title: String
    var artist: String
    var videoId: String?
    var duration: String
    /// An album track's YTM video type (see AlbumTrack.videoType).
    var videoType: String? = nil
    /// The music video YTM listed the track by, when `videoId` is the song
    /// found in its place.
    var musicVideoId: String? = nil

    /// Listed by its music video: its song in its place.
    mutating func swap(for song: String) {
        guard song != videoId else { return }
        musicVideoId = videoId
        videoId = song
        videoType = "MUSIC_VIDEO_TYPE_ATV"
    }
}

/// What's on the shelf: a song, a whole album, or a mixtape (a copy of
/// what was in Up next — a playlist, a radio — frozen as it was).
enum ShelfKind: String, Codable, Sendable {
    case song, album, mixtape
}

/// One record the listener put on their shelf.
struct ShelfRecord: Codable, Equatable, Identifiable, Sendable {
    /// The song's, album's or mixtape's name.
    var title: String
    /// The artist (an album's artist; a mixtape's is empty).
    var artist: String
    /// The exact YouTube video; nil when it wasn't known yet (playing it
    /// looks it up through search once, like old crate records). Songs only.
    var videoId: String?
    /// Large cover art (already upgraded, like the crate's).
    var artworkURL: String
    var addedAt: Date
    /// nil in shelves saved before albums and mixtapes: a song.
    var kind: ShelfKind? = nil
    /// An album's or mixtape's songs, in order.
    var tracks: [ShelfTrack]? = nil
    /// An album's browse ID ("MPREb_…"), or a mixtape's own made-up one.
    var collectionId: String? = nil
    /// An album's play-in-order list, so YTM plays it as the album.
    var playlistId: String? = nil
    /// An album's cover was checked against its page (albums kept before
    /// the fix took the artist's face from it instead).
    var coverChecked: Bool? = nil
    /// An album YTM lists by its music videos had them swapped for the
    /// songs (see `ownOrder`).
    var songsChecked: Bool? = nil
    /// Which version of that check ran (a better one re-checks the tracks
    /// still listed by their music videos).
    var songsCheck: Int? = nil

    /// 2: search's "Top result" card is read too (often the song itself).
    static let songsCheckVersion = 2
    var songsCurrent: Bool { (songsCheck ?? (songsChecked == true ? 1 : 0)) >= Self.songsCheckVersion }
    /// Played song by song in its own order: YTM's album list would play
    /// the music videos.
    var ownOrder: Bool? = nil
    /// Saved in the listener's YouTube Music library (shown on the shelf's
    /// library side), not kept on this Mac.
    var fromLibrary: Bool? = nil
    /// Pressed for the listener by a friend (and filed as a mixtape): what's
    /// written on it.
    var gift: GiftCard? = nil
    /// A friend's, still in its mailer: it was put away before it was opened.
    var sealed: Bool? = nil

    var isSong: Bool { (kind ?? .song) == .song }

    /// What's on it: an album's or mixtape's songs (none while an album's
    /// aren't known), or the song itself.
    var songs: [ShelfTrack] {
        isSong ? [ShelfTrack(title: title, artist: artist, videoId: videoId, duration: "")] : tracks ?? []
    }

    var id: String {
        if !isSong, let collectionId { return (kind ?? .song).rawValue + ":" + collectionId }
        return videoId ?? Self.key(title: title, artist: artist)
    }

    static func key(title: String, artist: String) -> String {
        (title + "|" + artist).lowercased()
    }

    /// The same song, whether or not both sides know its video. (Albums and
    /// mixtapes are only ever the same as themselves.)
    func matches(title: String, artist: String, videoId: String?) -> Bool {
        guard isSong else { return false }
        if let videoId, let mine = self.videoId, videoId == mine { return true }
        return Self.sameSong(self.title, self.artist, title, artist)
    }

    /// A song and its music video are one song: the same title, credited
    /// to the same artist (or to their channel, "徐暐翔Vash Hsu").
    static func sameSong(_ title: String, _ artist: String, _ otherTitle: String, _ otherArtist: String) -> Bool {
        if key(title: title, artist: artist) == key(title: otherTitle, artist: otherArtist) { return true }
        return Album.sameTitle(title, otherTitle) && AlbumLookup.sameArtist(artist, otherArtist)
    }

    /// The same record: a song by `matches`, an album or mixtape by its ID.
    func same(as other: ShelfRecord) -> Bool {
        if isSong, other.isSong { return matches(title: other.title, artist: other.artist, videoId: other.videoId) }
        return !isSong && !other.isSong && id == other.id
    }

    /// An album holding this song: by video, else by plain title with the
    /// artist agreeing (an album's copy can be another upload of it).
    func albumHolds(title: String, artist: String, videoId: String?) -> Bool {
        guard kind == .album, let tracks else { return false }
        if let videoId, tracks.contains(where: { $0.videoId == videoId || $0.musicVideoId == videoId }) {
            return true
        }
        let wanted = Album.plainTitle(title)
        guard !wanted.isEmpty else { return false }
        guard AlbumLookup.sameArtist(self.artist, artist) else { return false }
        return tracks.contains { Album.plainTitle($0.title) == wanted }
    }

    /// A kept album as the back of the sleeve prints it.
    var asAlbum: Album? {
        guard kind == .album, let collectionId, let tracks else { return nil }
        return Album(id: collectionId, title: title, artist: artist,
                     meta: ["Album", "\(tracks.count) songs"],
                     tracks: tracks.map { AlbumTrack(title: $0.title, duration: $0.duration,
                                                     videoId: $0.videoId, videoType: $0.videoType,
                                                     musicVideoId: $0.musicVideoId) },
                     cover: artworkURL, playlistId: playlistId)
    }

    /// "Album · 11 songs", "Mixtape · 24 songs", "From a friend · 1 song", or nil for a song.
    var countLabel: String? {
        guard !isSong else { return nil }
        let count = tracks?.count ?? 0
        return (kind == .album ? "Album" : gift == nil ? "Mixtape" : "From a friend") + " · \(count) song\(count == 1 ? "" : "s")"
    }

    /// Who it's from, on a friend's that says so.
    var sender: String? { gift.flatMap { $0.from.isEmpty ? nil : $0.from } }

    /// Filed the record-store way: by artist, "The" left off (a friend's by
    /// who it's from).
    var sortKey: String {
        var key = (sender ?? (artist.isEmpty ? title : artist))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
        if key.hasPrefix("the ") { key.removeFirst(4) }
        return key
    }

    /// The divider it's filed behind: A–Z, or # for everything else.
    var letter: String {
        guard let first = sortKey.unicodeScalars.first,
              ("a"..."z").contains(Character(first)) else { return "#" }
        return String(first).uppercased()
    }

    /// The same record as the queue crate's pieces draw it (sleeve, vinyl).
    var record: QueueItem {
        QueueItem(key: id, videoId: videoId ?? "", title: title,
                  artist: kind == .mixtape ? "Mixtape" : artist, duration: "",
                  artwork: artworkURL, current: false, autoplay: false)
    }

    /// A small copy of the cover, enough to pick the spine's colour from.
    var paletteURL: String {
        artworkURL.replacingOccurrences(of: #"w\d+-h\d+"#, with: "w120-h120",
                                        options: .regularExpression)
    }

    /// Stable per song (hashValue changes per launch): spine thickness etc.
    var seed: Int {
        Self.key(title: title, artist: artist).unicodeScalars
            .reduce(7) { ($0 &* 31 &+ Int($1.value)) % 100_003 }
    }
}

/// The listener's own shelf, kept by the app (not their YouTube Music
/// library): songs put on it from the deck or the crate. Saved as JSON in
/// Application Support/Vinyl33/shelf.json. No cap. What friends sent is kept
/// beside it in friends.json: a file of its own, as an app from before that
/// would save over what it doesn't know (the note, who it's from).
@MainActor
@Observable
final class ShelfStore {
    static let shared = ShelfStore(folder: isTestRun ? nil : defaultFolder)

    /// Tests share the Mac with the listener's own shelf: never read or
    /// written by them.
    private static let isTestRun = ["xctest", "swiftpm-testing-helper"].contains(ProcessInfo.processInfo.processName)

    enum SortOrder: String { case artist, recent }

    /// In the order they were put on (oldest first).
    private(set) var records: [ShelfRecord] = []
    /// What friends sent, in the order it came (oldest first).
    private(set) var friends: [ShelfRecord] = []
    /// The last one put on, so an open shelf can show it sliding in.
    private(set) var lastAdded: String?

    /// How the showing shelf is filed. Friends' records have their own
    /// order: newest first until it's changed.
    var sortOrder: SortOrder {
        get { source == .friends ? friendsOrder : shelfOrder }
        set { if source == .friends { friendsOrder = newValue } else { shelfOrder = newValue } }
    }
    private var shelfOrder: SortOrder {
        didSet { if persistent { UserDefaults.standard.set(shelfOrder.rawValue, forKey: Self.sortKey) } }
    }
    private var friendsOrder: SortOrder {
        didSet { if persistent { UserDefaults.standard.set(friendsOrder.rawValue, forKey: Self.friendsSortKey) } }
    }

    /// Which shelf is showing: the records kept here, the albums saved in
    /// the listener's YouTube Music library, or what friends sent
    /// (remembered).
    enum Source: String { case mine, library, friends }
    var source: Source {
        didSet { if persistent { UserDefaults.standard.set(source.rawValue, forKey: Self.sourceKey) } }
    }
    private static let sourceKey = "shelfSource"

    enum LibraryStatus: Equatable { case idle, syncing, signedOut, failed }
    /// The library's saved albums, as last synced (cached on disk, so the
    /// shelf shows them at once; a sync refreshes them).
    private(set) var library: [ShelfRecord] = []
    private(set) var libraryStatus: LibraryStatus = .idle
    @ObservationIgnored private(set) var librarySynced: Date?

    /// The records on the showing shelf.
    var shown: [ShelfRecord] {
        switch source {
        case .mine: records
        case .library: library
        case .friends: friends
        }
    }

    @ObservationIgnored private var persistent = true
    private static let sortKey = "shelfSortOrder"
    private static let friendsSortKey = "shelfFriendsSortOrder"

    /// Where shelf.json, friends.json and library.json live (nil: nowhere,
    /// it's all in memory).
    private let folder: URL?
    var isInMemory: Bool { folder == nil }
    /// Albums are looked over online (`checkAlbums`); off in tests and snapshots.
    private let checksAlbums: Bool

    init(folder: URL? = ShelfStore.defaultFolder,
         checksAlbums: Bool = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT"] == nil) {
        self.folder = folder
        self.checksAlbums = checksAlbums
        shelfOrder = UserDefaults.standard.string(forKey: Self.sortKey).flatMap(SortOrder.init) ?? .artist
        friendsOrder = UserDefaults.standard.string(forKey: Self.friendsSortKey).flatMap(SortOrder.init) ?? .recent
        source = UserDefaults.standard.string(forKey: Self.sourceKey).flatMap(Source.init) ?? .mine
        load()
        library = Self.read(libraryURL) ?? []
        if checksAlbums {
            Task { await checkAlbums() }
        }
    }

    @ObservationIgnored private var checking = false

    /// Albums are looked over once, in the background, after they're kept:
    /// the real cover (older ones show the artist's face), and — for one
    /// YTM lists by its music videos — each track's song in its place, so
    /// it plays the songs.
    private func checkAlbums() async {
        guard checksAlbums, !checking, persistent else { return }
        checking = true
        defer { checking = false }
        while let record = records.first(where: {
            $0.kind == .album && ($0.coverChecked != true || !$0.songsCurrent)
        }) {
            guard let id = record.collectionId, var tracks = record.tracks else {
                mark(record) { $0.coverChecked = true; $0.songsCheck = ShelfRecord.songsCheckVersion } // nothing to check
                continue
            }
            // Offline (or YTM refused): try again next launch.
            guard let album = try? await AlbumLookup.album(browseId: id) else { return }
            let (songs, swapped) = await Self.songTracks(tracks, album: album, artist: record.artist)
            tracks = songs
            mark(record) {
                if let cover = album.cover { $0.artworkURL = PlayerController.upgradedArtworkURL(cover) }
                $0.tracks = tracks
                if swapped || tracks.contains(where: { $0.musicVideoId != nil }) { $0.ownOrder = true }
                $0.coverChecked = true
                $0.songsCheck = ShelfRecord.songsCheckVersion
            }
        }
    }

    /// An album's tracks with each one YTM lists by its music video
    /// swapped for its song (when search finds it); true if any was.
    static func songTracks(_ tracks: [ShelfTrack], album: Album, artist: String,
                           find: @escaping SongFinder = { await AlbumLookup.songVersion(title: $0, artist: $1) })
        async -> ([ShelfTrack], Bool) {
        var tracks = tracks
        var swapped = false
        await withTaskGroup(of: (Int, String?).self) { group in
            for (index, track) in tracks.enumerated() {
                let type = track.videoType
                    ?? album.tracks.first { $0.videoId == track.videoId }?.videoType
                tracks[index].videoType = type
                guard track.musicVideoId == nil, AlbumLookup.isMusicVideo(type) else { continue }
                group.addTask {
                    (index, await find(track.title, artist))
                }
            }
            for await (index, song) in group {
                guard let song, song != tracks[index].videoId else { continue }
                tracks[index].swap(for: song)
                swapped = true
            }
        }
        return (tracks, swapped)
    }

    /// A track's song (title, artist), for one listed by its music video.
    typealias SongFinder = @Sendable (String, String) async -> String?

    private func mark(_ record: ShelfRecord, _ change: (inout ShelfRecord) -> Void) {
        guard persistent, let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        change(&records[index])
        save()
    }

    /// The showing shelf A–Z by artist (then title), or newest first.
    var sorted: [ShelfRecord] {
        switch sortOrder {
        case .recent:
            return shown.sorted { $0.addedAt > $1.addedAt }
        case .artist:
            return shown.sorted {
                let byArtist = $0.sortKey.localizedStandardCompare($1.sortKey)
                if byArtist != .orderedSame { return byArtist == .orderedAscending }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        }
    }

    /// The song on the shelf on its own (not inside an album).
    func record(title: String, artist: String, videoId: String?) -> ShelfRecord? {
        guard !title.isEmpty else { return nil }
        return records.first { $0.matches(title: title, artist: artist, videoId: videoId) }
    }

    /// A shelved album this song is on.
    func album(holding title: String, artist: String, videoId: String?) -> ShelfRecord? {
        guard !title.isEmpty else { return nil }
        return records.first { $0.albumHolds(title: title, artist: artist, videoId: videoId) }
    }

    func album(id: String) -> ShelfRecord? {
        records.first { $0.kind == .album && $0.collectionId == id }
    }

    func contains(_ record: ShelfRecord) -> Bool {
        (record.gift == nil ? records : friends).contains { $0.same(as: record) }
    }

    /// The singles a new album would take in (its songs already shelved).
    func singles(on album: ShelfRecord) -> [ShelfRecord] {
        records.filter { $0.isSong && album.albumHolds(title: $0.title, artist: $0.artist, videoId: $0.videoId) }
    }

    /// Puts it on (see `file`); a friend's goes with the others from friends.
    func add(_ record: ShelfRecord) {
        guard record.gift == nil else {
            guard Self.fileFriends(record, into: &friends) else { return }
            lastAdded = record.id
            saveFriends()
            return
        }
        guard let filed = Self.file(record, into: &records) else { return }
        lastAdded = filed.id
        save()
        if filed.kind == .album { Task { await checkAlbums() } }
    }

    /// Files a record onto `records`, returning it as filed (nil: it's on
    /// already). A song already on a shelved album isn't added again; an
    /// album takes in the songs from it already shelved as singles (they're
    /// filed inside it now).
    nonisolated static func file(_ record: ShelfRecord, into records: inout [ShelfRecord]) -> ShelfRecord? {
        guard !record.title.isEmpty, !records.contains(where: { $0.same(as: record) }) else { return nil }
        var record = record
        record.videoId = record.videoId.flatMap { $0.isEmpty ? nil : $0 }
        if record.isSong {
            guard !records.contains(where: {
                $0.albumHolds(title: record.title, artist: record.artist, videoId: record.videoId)
            }) else { return nil }
        } else if record.kind == .album {
            records.removeAll { $0.isSong && record.albumHolds(title: $0.title, artist: $0.artist, videoId: $0.videoId) }
        }
        records.append(record)
        return record
    }

    /// Records from an exported shelf, filed in as Keep files them (see
    /// `ShelfTransfer.merge`). Returns how many were added.
    func importRecords(_ incoming: [ShelfRecord]) -> Int {
        let sent = incoming.compactMap(Self.checked).filter { Self.fileFriends($0, into: &friends) }.count
        if sent > 0 { saveFriends() }
        let (merged, added) = ShelfTransfer.merge(incoming.filter { $0.gift == nil }, into: records)
        guard added > 0 else { return sent }
        records = merged
        save()
        Task { await checkAlbums() }
        return added + sent
    }

    func remove(_ record: ShelfRecord) {
        if record.gift != nil {
            friends.removeAll { $0.same(as: record) }
            saveFriends()
        } else {
            records.removeAll { $0.same(as: record) }
            save()
        }
    }

    // MARK: From friends

    /// What's in friends.json isn't all that's here: the last save failed.
    @ObservationIgnored private var friendsUnsaved = false

    /// A record that came in the post, kept at once, sealed as it is. One
    /// that's here already stays as it was. False: it couldn't be saved (it's
    /// tried again with the next).
    @discardableResult
    func receive(_ gift: Gift) -> Bool {
        var record = gift.record()
        record.sealed = true
        guard Self.fileFriends(record, into: &friends) || friendsUnsaved else { return true }
        return saveFriends()
    }

    /// Out of its mailer.
    func opened(_ gift: Gift) {
        guard let index = friends.firstIndex(where: { $0.collectionId == gift.shelfId }),
              friends[index].sealed != nil else { return }
        friends[index].sealed = nil
        saveFriends()
    }

    /// False: it's there already.
    private static func fileFriends(_ record: ShelfRecord, into friends: inout [ShelfRecord]) -> Bool {
        guard !friends.contains(where: { $0.same(as: record) }) else { return false }
        friends.append(record)
        return true
    }

    /// A friend's record out of a file, checked as one out of a link is (it's
    /// on the same one-off ID then, too).
    private static func checked(_ record: ShelfRecord) -> ShelfRecord? {
        guard let gift = Gift(record) else { return nil }
        var checked = gift.record(at: record.addedAt)
        checked.sealed = record.sealed
        return checked
    }

    /// Friends' records were kept among the listener's own at first: over
    /// they go. They only leave shelf.json once they're in friends.json.
    private func moveFriendsOver() {
        let sent = records.filter { $0.gift != nil }
        guard !sent.isEmpty else { return }
        for record in sent { _ = Self.fileFriends(record, into: &friends) }
        records.removeAll { $0.gift != nil }
        if saveFriends() { save() }
    }

    /// Remember the video found (or later seen playing) for a record saved without one.
    func setVideoId(_ videoId: String, for record: ShelfRecord) {
        guard let index = records.firstIndex(where: {
            $0.matches(title: record.title, artist: record.artist, videoId: record.videoId)
        }), records[index].videoId == nil else { return }
        records[index].videoId = videoId
        save()
    }

    // MARK: The YouTube Music library

    func librarySyncStarted() { libraryStatus = .syncing }

    /// A fresh read of the library's albums (nil: couldn't ask the page).
    /// Saved in YTM's order, newest first; tracks already looked up for
    /// an album are kept.
    func libraryFetched(_ result: WebBridge.Library?) {
        guard let result, result.error == nil else { libraryStatus = .failed; return }
        guard result.signedIn == true else { libraryStatus = .signedOut; return }
        let now = Date.now
        let known = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        library = (result.items ?? []).enumerated().compactMap { index, item in
            guard item.browseId.range(of: #"^MPREb_[A-Za-z0-9_-]{4,60}$"#, options: .regularExpression) != nil,
                  !item.title.isEmpty else { return nil }
            var record = ShelfRecord(
                title: item.title, artist: item.artist, videoId: nil,
                artworkURL: item.thumb.isEmpty ? "" : PlayerController.upgradedArtworkURL(item.thumb),
                // YTM lists the most recently saved first.
                addedAt: now.addingTimeInterval(-Double(index)),
                kind: .album, collectionId: item.browseId, fromLibrary: true)
            if let old = known[record.id] {
                record.tracks = old.tracks
                record.playlistId = old.playlistId
                record.ownOrder = old.ownOrder
                record.songsChecked = old.songsChecked
                record.songsCheck = old.songsCheck
                record.coverChecked = old.coverChecked
                if old.coverChecked == true { record.artworkURL = old.artworkURL }
            }
            return record
        }
        libraryStatus = .idle
        librarySynced = now
        saveLibrary()
    }

    /// A library album with its tracks (looked up the first time it's
    /// pulled out, songs swapped in for music videos as for kept albums).
    func withTracks(_ record: ShelfRecord) async -> ShelfRecord? {
        if record.tracks != nil, record.songsCurrent { return record }
        guard let id = record.collectionId,
              let album = try? await AlbumLookup.album(browseId: id) else { return record.tracks == nil ? nil : record }
        let listed = record.tracks ?? album.tracks.map {
            ShelfTrack(title: $0.title, artist: album.artist, videoId: $0.videoId,
                       duration: $0.duration, videoType: $0.videoType)
        }
        let (tracks, _) = await Self.songTracks(listed, album: album, artist: album.artist)
        var full = record
        full.tracks = tracks
        full.playlistId = album.playlistId
        full.ownOrder = tracks.contains { $0.musicVideoId != nil } ? true : nil
        full.songsCheck = ShelfRecord.songsCheckVersion
        full.coverChecked = true
        if let cover = album.cover { full.artworkURL = PlayerController.upgradedArtworkURL(cover) }
        if let index = library.firstIndex(where: { $0.id == record.id }) {
            library[index] = full
            saveLibrary()
        }
        return full
    }

    /// A library album copied onto this Mac's shelf.
    func keep(_ libraryRecord: ShelfRecord) {
        var record = libraryRecord
        record.fromLibrary = nil
        record.addedAt = .now
        add(record)
    }

    private var libraryURL: URL? { folder?.appendingPathComponent("library.json") }

    private func saveLibrary() {
        guard persistent else { return }
        write(library, to: libraryURL)
    }

    // MARK: Disk

    /// The app isn't sandboxed, but if it were, Application Support would
    /// resolve inside its container all the same.
    nonisolated static var defaultFolder: URL? {
        guard let support = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                         in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
        else { return nil }
        return support.appendingPathComponent("Vinyl33", isDirectory: true)
    }

    private var fileURL: URL? { folder?.appendingPathComponent("shelf.json") }
    private var friendsURL: URL? { folder?.appendingPathComponent("friends.json") }

    nonisolated static func coder() -> (JSONEncoder, JSONDecoder) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (encoder, decoder)
    }

    private func load() {
        friends = Self.read(friendsURL) ?? []
        records = Self.read(fileURL) ?? []
        moveFriendsOver()
    }

    private func save() {
        guard persistent else { return }
        // (Not moved over for good yet: they stay in this file too.)
        write(friendsUnsaved ? records + friends : records, to: fileURL)
    }

    @discardableResult
    private func saveFriends() -> Bool {
        guard persistent else { return true }
        let waited = friendsUnsaved
        friendsUnsaved = !write(friends, to: friendsURL)
        if friendsUnsaved || waited { save() }
        return !friendsUnsaved
    }

    /// A file that's there but can't be read (damaged, half written) is
    /// moved aside as shelf.unreadable-<time>.json, so the next save starts
    /// a new one instead of writing over the listener's records.
    private static func read(_ url: URL?) -> [ShelfRecord]? {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try coder().1.decode([ShelfRecord].self, from: Data(contentsOf: url))
        } catch {
            let aside = url.deletingPathExtension()
                .appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970))")
                .appendingPathExtension(url.pathExtension)
            let moved = (try? FileManager.default.moveItem(at: url, to: aside)) != nil
            NSLog("Vinyl33: shelf — couldn't read \(url.path)\(moved ? ", kept as \(aside.lastPathComponent)" : ""): \(error)")
            return nil
        }
    }

    @discardableResult
    private func write(_ records: [ShelfRecord], to url: URL?) -> Bool {
        guard let url else { return true }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Self.coder().0.encode(records).write(to: url, options: .atomic)
            return true
        } catch {
            NSLog("Vinyl33: shelf — couldn't save \(url.path): \(error)")
            return false
        }
    }

    /// Snapshot/debug hook: these records, in memory only (never saved).
    func stage(_ records: [ShelfRecord], friends: [ShelfRecord] = [], order: SortOrder, source: Source = .mine) {
        persistent = false
        self.records = records
        self.friends = friends
        self.source = source
        sortOrder = order
    }
}

// MARK: - Spine colours

/// A colour from each cover for its spine: the dominant vivid hue of a tiny
/// downsample (or the plain average for black-and-white covers), worked
/// out off the main thread and cached for the session.
@MainActor
final class SpinePalette {
    static let shared = SpinePalette()

    struct RGB: Sendable, Equatable {
        var r: Double, g: Double, b: Double
    }

    private var cache: [String: RGB] = [:]
    private var misses: Set<String> = []

    func cached(_ urlString: String) -> RGB? { cache[urlString] }

    /// Snapshot/debug hook: work out a local cover's colour right away.
    func prime(fileURL urlString: String) {
        guard let url = URL(string: urlString), url.isFileURL,
              let data = try? Data(contentsOf: url) else { return }
        cache[urlString] = Self.dominant(in: data)
    }

    func color(for urlString: String) async -> RGB? {
        if let hit = cache[urlString] { return hit }
        guard !urlString.isEmpty, !misses.contains(urlString),
              let url = URL(string: urlString) else { return nil }
        let data: Data
        do {
            let (body, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else {
                misses.insert(urlString)
                return nil
            }
            data = body
        } catch {
            return nil // offline / cancelled: try again next time
        }
        let rgb = await Task.detached(priority: .utility) { Self.dominant(in: data) }.value
        if let rgb { cache[urlString] = rgb } else { misses.insert(urlString) }
        return rgb
    }

    nonisolated static func dominant(in data: Data) -> RGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 48,
              ] as CFDictionary) else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(thumb, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Twelve hue buckets weighted by vividness; the plain mean too.
        var buckets = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        var mean = (r: 0.0, g: 0.0, b: 0.0)
        let count = Double(side * side)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            mean.r += r; mean.g += g; mean.b += b
            let maxC = max(r, g, b), minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            guard saturation > 0.25, maxC > 0.2 else { continue }
            var hue: Double
            if maxC == r { hue = (g - b) / (maxC - minC) }
            else if maxC == g { hue = 2 + (b - r) / (maxC - minC) }
            else { hue = 4 + (r - g) / (maxC - minC) }
            hue = (hue / 6).truncatingRemainder(dividingBy: 1)
            if hue < 0 { hue += 1 }
            let weight = saturation * maxC
            let index = min(Int(hue * 12), 11)
            buckets[index].w += weight
            buckets[index].r += r * weight
            buckets[index].g += g * weight
            buckets[index].b += b * weight
        }
        let vivid = buckets.reduce(0) { $0 + $1.w }
        if vivid > count * 0.06, let top = buckets.max(by: { $0.w < $1.w }), top.w > 0 {
            return RGB(r: top.r / top.w, g: top.g / top.w, b: top.b / top.w)
        }
        return RGB(r: mean.r / count, g: mean.g / count, b: mean.b / count)
    }
}
