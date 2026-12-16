import Foundation

/// One new feature of a release, as plain text.
struct UpdateNote: Equatable, Sendable {
    let title: String
    let line: String
}

/// Reads the new features out of a release's notes: GitHub's `body`, which
/// comes with the answer the update check already asks for. Ours are
/// bullets like `- **Title**: sentences`; everything else (the version, how
/// to install it, notarization) is left out. The body is whatever the
/// internet sent: it's capped, and only ever becomes plain text, never
/// markdown, HTML, links or pictures.
enum UpdateNotes {
    /// Characters (Unicode scalars) looked at: of the body, and of a bullet.
    static let longestBody = 20_000
    static let longestBullet = 1_500
    static let most = 20
    static let longestTitle = 60
    /// Two lines on the slip.
    static let longestLine = 100

    static func read(_ body: String?) -> [UpdateNote] {
        guard let body else { return [] }
        return Array(bullets(in: withoutComments(head(body, longestBody))).lazy.compactMap(note).prefix(most))
    }

    // MARK: Finding the bullets

    private static func head(_ text: some StringProtocol, _ count: Int) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.prefix(count)))
    }

    private static func withoutComments(_ text: String) -> String {
        var out = "", rest = text[...]
        while let start = rest.range(of: "<!--") {
            out += rest[..<start.lowerBound]
            guard let end = rest.range(of: "-->", range: start.upperBound..<rest.endIndex) else { return out }
            rest = rest[end.upperBound...]
        }
        return out + rest
    }

    /// The list's items, each with the lines it was wrapped over. Not the
    /// ones under another item, nor in a block of code.
    private static func bullets(in text: String) -> [String] {
        var found: [String] = [], open = false, inCode = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let words = line.trimmingCharacters(in: .whitespaces)
            if words.hasPrefix("```") || words.hasPrefix("~~~") {
                inCode.toggle()
                open = false
                continue
            }
            guard !inCode, let first = words.first else { open = false; continue }
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            let isItem = "-*+".contains(first) && words.dropFirst().first?.isWhitespace == true
            if isItem {
                open = indent.count < 2 && !indent.contains("\t")
                if open { found.append(String(words.dropFirst(2))) }
            } else if open, !indent.isEmpty {
                found[found.count - 1] += " " + words
            } else {
                open = false
            }
        }
        return found
    }

    /// `**Title**: sentences` (or `**Title:** sentences`); nil for anything else.
    private static func note(_ bullet: String) -> UpdateNote? {
        let text = head(bullet, longestBullet).trimmingCharacters(in: .whitespaces)
        guard let mark = ["**", "__"].first(where: text.hasPrefix) else { return nil }
        let inside = text.dropFirst(2)
        guard let end = inside.range(of: mark) else { return nil }
        var title = String(inside[..<end.lowerBound]).trimmingCharacters(in: .whitespaces)
        var rest = String(inside[end.upperBound...]).trimmingCharacters(in: .whitespaces)
        if title.hasSuffix(":") {
            title.removeLast()
        } else {
            guard rest.hasPrefix(":") else { return nil }
            rest.removeFirst()
        }
        title = cut(plain(title), longestTitle)
        let line = capitalized(cut(firstSentence(plain(rest)), longestLine))
        guard title.contains(where: \.isLetter), line.contains(where: \.isLetter) else { return nil }
        return UpdateNote(title: title, line: line)
    }

    // MARK: Plain text

    /// In order: what to look for, and what's left in its place.
    private static let strips: [(pattern: String, with: String)] = [
        (#"(?is)<(script|style)\b[^>]*>.*?</\1\s*>"#, " "),
        // Pictures go; links leave their words.
        (#"!\[[^\]]*\](?:\((?:[^()]|\([^()]*\))*\)|\[[^\]]*\])"#, " "),
        (#"\[([^\]]*)\](?:\((?:[^()]|\([^()]*\))*\)|\[[^\]]*\])"#, "$1"),
        (#"</?[A-Za-z!][^>]*(?:>|$)"#, " "),
        (#"(?i)\b(?:https?://|www\.)\S+"#, " "),
        // Pull requests: (#16, #17), #21
        (#"\((?:\s*#\d+\s*,?)+\)"#, " "),
        (#"(?<!\w)#\d+\b"#, " "),
        // Bold, italics, struck out, code, \escapes.
        (#"\\(?=[!-/:-@\[-`{-~])"#, ""),
        (#"[*`]|~~|(?<!\w)_+|_+(?!\w)"#, ""),
        ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;|&apos;", "'"), ("&nbsp;", " "), ("&amp;", "&"),
    ]

    private static let tidies: [(pattern: String, with: String)] = [
        (#"\(\s*\)"#, " "), (#"\s+"#, " "), (#" +([.,;:!?)])"#, "$1"),
    ]

    static func plain(_ markdown: String) -> String {
        func apply(_ rules: [(pattern: String, with: String)], to text: String) -> String {
            rules.reduce(text) {
                $0.replacingOccurrences(of: $1.pattern, with: $1.with, options: .regularExpression)
            }
        }
        return apply(tidies, to: printable(apply(strips, to: markdown))).trimmingCharacters(in: .whitespaces)
    }

    /// Without control characters, invisible ones, ones that turn the text
    /// round, and piles of accents.
    private static func printable(_ text: String) -> String {
        var out = String.UnicodeScalarView(), accents = 0
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator:
                out.append(" ")
            case .format, .privateUse, .surrogate, .unassigned:
                continue
            case .nonspacingMark, .enclosingMark:
                accents += 1
                if accents <= 2 { out.append(scalar) }
                continue
            default:
                out.append(scalar)
            }
            accents = 0
        }
        return String(out)
    }

    // MARK: Short

    private static let abbreviations: Set<String> = ["e.g", "i.e", "vs", "etc", "approx", "incl"]

    /// Up to the first full stop (or ! or ?) with a new sentence after it.
    static func firstSentence(_ text: String) -> String {
        var index = text.startIndex
        while index < text.endIndex {
            let mark = text[index]
            let after = text.index(after: index)
            if ".!?…".contains(mark) {
                var end = after
                while end < text.endIndex, "\"'”’)]".contains(text[end]) { end = text.index(after: end) }
                let rest = text[end...]
                let next = rest.first { !$0.isWhitespace }
                let word = text[..<index].split(separator: " ").last.map { $0.lowercased() } ?? ""
                if next == nil || (rest.first?.isWhitespace == true && next?.isLowercase == false
                                   && !(mark == "." && abbreviations.contains(word))) {
                    return String(text[..<end])
                }
            }
            index = after
        }
        return text
    }

    /// At most `limit` characters: cut after a clause when there's one near
    /// the end, else between two words.
    static func cut(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit - 1)
        let late = head.index(head.startIndex, offsetBy: limit / 2)
        let clause = head[late...].lastIndex { ",;:".contains($0) }
        var kept = head[..<(clause ?? head.lastIndex(of: " ") ?? head.endIndex)]
        // Not in the middle of a bracket.
        if let open = kept.lastIndex(of: "("), !kept[open...].contains(")"), open > head.startIndex {
            kept = kept[..<open]
        }
        return kept.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",;:.–—-"))) + "…"
    }

    /// The line stands on its own, so it starts with a capital ("macOS" and
    /// the like stay as they are).
    private static func capitalized(_ text: String) -> String {
        guard let first = text.first, first.isLowercase,
              !text.prefix(while: { !$0.isWhitespace }).contains(where: \.isUppercase) else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
