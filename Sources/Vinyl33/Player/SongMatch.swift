import Foundation

/// Whether two listings name the same recording of a song. Written any way
/// ("Song (feat. X)", "Song - Remastered 2011"), but a live, sped-up,
/// remixed or otherwise different version is another recording: its lyrics'
/// timing doesn't fit.
enum SongMatch {
    static func same(title: String, artist: String, as otherTitle: String, by otherArtist: String) -> Bool {
        let a = Title(title), b = Title(otherTitle)
        guard !a.name.isEmpty, a.name == b.name, a.version == b.version else { return false }
        return sharesArtist(artist, otherArtist)
    }

    // MARK: Titles

    /// A title's name, and the words that make it a version of its own.
    struct Title {
        let name: String
        let version: Set<String>

        init(_ raw: String) {
            let (main, asides) = SongMatch.split(raw)
            name = words(main).joined(separator: " ").nonEmpty
                ?? words(raw).joined(separator: " ").nonEmpty
                ?? raw.trimmingCharacters(in: .whitespaces).lowercased()
            var version: Set<String> = []
            for aside in asides where !isCredit(aside) && !isRelease(aside) {
                let all = words(aside)
                if plainMixWords.isSuperset(of: all) { continue }
                for word in all where versionWords.contains(word) || word.allSatisfy(\.isNumber) {
                    version.insert(["ver": "version", "pt": "part"][word] ?? word)
                }
            }
            self.version = version
        }
    }

    /// The title to search for: its credits and release notes left out.
    static func searchTitle(_ raw: String) -> String {
        let (main, asides) = split(raw)
        let kept = asides.filter { aside in !isCredit(aside) && !isRelease(aside) }
        return ([main] + kept).joined(separator: " ").trimmingCharacters(in: .whitespaces).nonEmpty ?? raw
    }

    /// "Song (Live) - Remastered 2011" → "Song", ["Live", "Remastered 2011"].
    private static func split(_ raw: String) -> (main: String, asides: [String]) {
        var main = "", asides: [String] = [], aside = ""
        var depth = 0
        for character in raw {
            switch character {
            case "(", "[", "{", "（", "【", "［":
                if depth > 0 { aside.append(" ") }
                depth += 1
            case ")", "]", "}", "）", "】", "］":
                guard depth > 0 else { continue }
                depth -= 1
                if depth == 0 { asides.append(aside); aside = "" } else { aside.append(" ") }
            default:
                if depth > 0 { aside.append(character) } else { main.append(character) }
            }
        }
        if !aside.isEmpty { asides.append(aside) }
        // "Song - Live at …", as Spotify and LRCLIB write it.
        var parts = main.replacingOccurrences(of: " – ", with: " - ").components(separatedBy: " - ")
        main = parts.removeFirst()
        asides += parts
        // "Song feat. Someone", with no brackets round it.
        let spaced = main.components(separatedBy: " ")
        if let at = spaced.dropFirst().firstIndex(where: { ["feat", "feat.", "ft", "ft.", "featuring"].contains($0.lowercased()) }) {
            asides.append(spaced[at...].joined(separator: " "))
            main = spaced[..<at].joined(separator: " ")
        }
        return (main.trimmingCharacters(in: .whitespaces),
                asides.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// "feat. Someone", "with Someone", "prod. Someone".
    private static func isCredit(_ aside: String) -> Bool {
        ["feat", "ft", "featuring", "with", "prod", "produced"].contains(words(aside).first ?? "")
    }

    /// The same recording, put out again: "Remastered 2011", "Official Video".
    private static func isRelease(_ aside: String) -> Bool {
        let all = words(aside)
        return !all.contains(where: versionWords.contains)
            && all.contains { ["remaster", "remastered", "official", "explicit", "clean", "audio", "video", "mv",
                               "visualizer", "visualiser", "lyric", "lyrics", "deluxe", "bonus"].contains($0) }
    }

    private static let versionWords: Set<String> = [
        "live", "unplugged", "session", "sessions", "concert", "tour", "rehearsal", "demo", "take", "outtake",
        "remix", "mix", "rmx", "edit", "extended", "bootleg", "mashup", "dub", "vip", "club", "radio", "version", "ver",
        "sped", "speed", "spedup", "slowed", "slow", "fast", "faster", "reverb", "nightcore", "daycore", "chopped", "screwed", "8d",
        "acoustic", "stripped", "piano", "orchestral", "symphonic", "instrumental", "karaoke", "acapella", "cappella",
        "cover", "rework", "reprise", "interlude", "intro", "outro", "part", "pt", "alternate", "alternative", "original", "single", "album",
        "english", "korean", "japanese", "chinese", "mandarin", "cantonese", "spanish", "french", "german", "italian", "portuguese",
        "라이브", "ライブ", "リミックス", "现场", "現場", "伴奏",
    ]

    /// "(Album Version)", "(Original Mix)": the song as it came out.
    private static let plainMixWords: Set<String> = ["album", "original", "single", "version", "ver", "mix"]

    // MARK: Artists

    /// One name in common is enough: sites credit guests differently.
    static func sharesArtist(_ a: String, _ b: String) -> Bool {
        let one = names(a), other = names(b)
        return !one.isEmpty && !one.isDisjoint(with: other)
    }

    /// The first artist credited, for the search.
    static func mainArtist(_ raw: String) -> String {
        credits(raw).first ?? raw
    }

    private static func names(_ raw: String) -> Set<String> {
        Set((credits(raw) + [raw]).map { credit in
            var all = words(credit.replacingOccurrences(of: " - Topic", with: ""))
            if all.count > 1, all.first == "the" { all.removeFirst() }
            return all.joined(separator: " ")
        }.filter { !$0.isEmpty })
    }

    private static func credits(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: #"(?i)\s(feat\.?|ft\.?|featuring|with|and|x|×|\+|vs\.?)\s|[,&/;、・•()\[\]（）]"#,
                                 with: "\n", options: .regularExpression)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    // MARK: Words

    /// In lower case, without accents or punctuation.
    private static func words(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: "&", with: " and ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"['’‘`´]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
