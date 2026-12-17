import Foundation

/// One song of what's playing now: of YouTube Music's queue, or of a record
/// the app plays in its own order.
struct QueuedSong: Decodable, Equatable, Sendable {
    /// Finds it again in the page ('@3': YouTube Music's own number for it;
    /// else the crate's key).
    var key = ""
    /// Its video, and its other version's when it has a Song/Video switch.
    var ids: [String]
    var title: String
    var artist: String
    var current = false
}

/// A song clicked on the back of the sleeve: which one it is in what's
/// playing now, so it can be jumped to with the rest left as it is.
enum SleevePick {
    /// nil: it isn't there (autoplay's picks aren't handed in: with one of
    /// those on, what follows isn't the album).
    static func spot(of index: Int, in album: Album, artist: String, among songs: [QueuedSong]) -> Int? {
        guard album.tracks.indices.contains(index) else { return nil }
        let matches = places(of: index, in: album, artist: artist, among: songs)
        guard matches.count > 1 else { return matches.first }
        // In there more than once: the one standing where the album has it
        // (a copy put on to play next doesn't lead on to the next song),
        // then the next to come up.
        let before = Set(places(of: index - 1, in: album, artist: artist, among: songs).map { $0 + 1 })
        let after = Set(places(of: index + 1, in: album, artist: artist, among: songs).map { $0 - 1 })
        func standing(_ spot: Int) -> Int { (after.contains(spot) ? 2 : 0) + (before.contains(spot) ? 1 : 0) }
        let current = songs.firstIndex(where: \.current) ?? -1
        func wait(_ spot: Int) -> Int {
            spot == current ? .max : spot > current ? spot - current : songs.count + current - spot
        }
        return matches.min { (-standing($0), wait($0)) < (-standing($1), wait($1)) }
    }

    /// Everywhere an album's track is: by its video; failing that by its
    /// name (the queue can hold another upload of it), never a song that's
    /// another of the album's tracks.
    private static func places(of index: Int, in album: Album, artist: String, among songs: [QueuedSong]) -> [Int] {
        guard album.tracks.indices.contains(index) else { return [] }
        let ids = album.tracks.map(\.ids)
        let exact = songs.indices.filter { !ids[index].isDisjoint(with: songs[$0].ids) }
        guard exact.isEmpty else { return exact }
        let others = Set(ids.joined())
        let title = album.tracks[index].title
        return songs.indices.filter { spot in
            let song = songs[spot]
            return others.isDisjoint(with: song.ids) && [album.artist, artist].contains {
                SongMatch.same(title: title, artist: $0, as: song.title, by: song.artist)
            }
        }
    }
}
