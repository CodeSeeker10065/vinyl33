import Foundation

/// What's written on a friend's record, and where every letter goes: one
/// group, low and left, with as much bare card above it as below. The web
/// page's site/gift/handwriting.js follows the same rules with the same
/// chance in them, so a record looks the same in both, every time: change
/// both together. Both are tested with the same words (handwriting.json).
/// Everything's in shares of the sleeve's side, down from its top left corner.
enum Handwriting {
    static let left = 0.135, width = 0.655, gap = 0.052, space = 0.3

    enum Title {
        static let width = 0.582, height = 0.262, most = 0.2153, lead = 0.9
        static let nib = 0.00729, thick = 0.036, wild = 0.75, slope = 0.012, lines = 4
        /// One longer than this is "A record from …" and a long name: its
        /// words are kept as a name's are.
        static let long = 30
    }
    enum Names {
        static let size = 0.0694, nib = 0.00156, wild = 0.85
        /// One with more scalars than this goes over a few lines, this high
        /// together, rather than get small on one.
        static let short = 16, height = 0.165
        /// A word in it longer than this (in ems) may be broken.
        static let word = 15.0
        /// From one of its lines to the next. (Korean letters stand taller.)
        static func lead(_ name: String) -> Double { isHan(name) || isKorean(name) ? 1.12 : 1 }
    }
    enum Note { static let size = 0.043, lead = 1.05, nib = 0.00083, wild = 0.75, most = 0.5 }

    /// The pens, and what does for what none of them has.
    enum Face: String, Sendable {
        case pen, han, hangul
        /// Whatever the Mac has for other alphabets.
        case plain
        /// Emoji and signs.
        case picture

        /// How its letters sit beside the Latin pen's: their size, how far
        /// on the next is set, how broad the nib is.
        var fit: (scale: Double, step: Double, nib: Double) {
            switch self {
            case .pen: (1, 1, 1)
            case .han: (0.86, 0.9, 0.66)
            case .hangul: (1.25, 1, 0.66)
            case .plain: (0.86, 1, 0.4)
            case .picture: (0.86, 1.06, 0)
            }
        }
    }

    /// A letter, or a stretch of them, in ems: how far on the next one is,
    /// and where its ink is (`top` up from the line, `bottom` down from it).
    struct Measure: Equatable, Sendable { var wide = 0.0, left = 0.0, right = 0.0, top = 0.0, bottom = 0.0 }

    /// What knows the letters: the pens themselves, a table in the tests.
    protocol Pens {
        func has(_ letter: Character) -> Face?
        func measure(_ face: Face, _ text: String) -> Measure
    }

    /// `bare`: it says only its title, whoever it's for.
    struct Words: Hashable, Sendable {
        var title = "", to = "", from = "", note = "", bare = false
    }

    /// A letter where it's set down, or a whole stretch of them: turned and
    /// leant about the middle of its foot, at `x`, `y`.
    struct Unit: Equatable, Sendable {
        var text: String, face: Face, role: Role
        var x: Double, y: Double, size: Double
        var across: Double, tall: Double, turn: Double, lean: Double, nib: Double
        /// Half its width, in ems.
        var half: Double { measure.wide / 2 }
        fileprivate var measure: Measure
    }
    enum Role: String, Sendable { case title, to, note, from }
    struct Line: Equatable, Sendable { var role: Role, text: String, x: Double, y: Double, size: Double }
    struct Box: Equatable, Sendable { var left: Double, right: Double, top: Double, bottom: Double }
    struct Page: Equatable, Sendable {
        var units: [Unit] = [], lines: [Line] = []
        /// Where the ink is.
        var box: Box?

        init(units: [Unit] = [], lines: [Line] = [], box: Box? = nil) { (self.units, self.lines, self.box) = (units, lines, box) }
        fileprivate init(_ blocks: [Block]) {
            let boxes = blocks.map(\.box)
            units = blocks.flatMap(\.units)
            box = Box(left: boxes.map(\.left).min() ?? 0, right: boxes.map(\.right).max() ?? 0,
                      top: boxes.map(\.top).min() ?? 0, bottom: boxes.map(\.bottom).max() ?? 0)
        }
    }

    // MARK: Chance

    static func seed(_ text: String) -> UInt32 {
        text.utf16.reduce(0x811C_9DC5) { ($0 ^ UInt32($1)) &* 0x0100_0193 }
    }

    /// The same numbers every time for the same words: about -3 to 3, mostly near 0.
    struct Chance {
        private var state: UInt32
        init(_ text: String) { state = seed(text) }

        private mutating func one() -> Double {
            state = state &+ 0x6D2B_79F5
            var t = (state ^ (state >> 15)) &* (state | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }

        mutating func next() -> Double {
            let a = one(), b = one(), c = one()
            return (a + b + c - 1.5) * 2
        }
    }

    // MARK: Letters

    private static let same: [Character: Character] = [
        "\u{2010}": "-", "\u{2011}": "-", "\u{2012}": "–", "\u{2015}": "—", "\u{2032}": "'", "\u{2033}": "\"",
    ]

    /// The words as they're written: accents one with their letter, only plain spaces.
    static func tidy(_ text: String) -> String {
        let rows = text.precomposedStringWithCanonicalMapping.split(separator: "\n", omittingEmptySubsequences: false).map { row in
            String(row.map { $0.isWhitespace ? " " : same[$0] ?? $0 }).split(separator: " ").joined(separator: " ")
        }
        return rows.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Emoji and signs: drawn as they are, never a reason to leave the pen.
    static func isSign(_ letter: Character) -> Bool {
        let scalars = letter.unicodeScalars
        guard let first = scalars.first else { return false }
        if first.properties.isEmojiPresentation || scalars.contains(where: { $0.value == 0xFE0F || $0.value == 0x20E3 }) { return true }
        switch first.properties.generalCategory {
        case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol, .otherNumber: return true
        default: return false
        }
    }

    /// Chinese, Japanese: can be broken between any two letters.
    static func isWide(_ letter: Character) -> Bool {
        guard let code = letter.unicodeScalars.first?.value else { return false }
        return (code > 0x2E7F && code < 0xAC00) || (code >= 0xF900 && code < 0x1F000) || (code >= 0x20000 && code < 0x32400)
    }
    static func isHan(_ text: String) -> Bool { text.contains(where: isWide) }
    static func isKorean(_ text: String) -> Bool { text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }
    private static let closing = Set("，。、！？：；）」』》〉】…～ー々ぁぃぅぇぉっゃゅょァィゥェォッャュョ"), opening = Set("（「『《〈【")
    private static func closes(_ text: String) -> Bool { text.first.map(closing.contains) ?? false }
    private static func opens(_ text: String) -> Bool { text.last.map(opening.contains) ?? false }
    private static let small: Set<String> = ["the", "a", "an", "for", "of", "to", "in", "on", "and", "my"]
    /// A longer word may be broken.
    private static let longest = 12

    /// In Chinese each letter's a word; Latin in it stays together.
    private static func runs(_ word: String) -> [String] {
        var out: [String] = [], before: Character?
        for letter in word {
            if let last = before, !isWide(letter), !isWide(last) { out[out.count - 1].append(letter) } else { out.append(String(letter)) }
            before = letter
        }
        return out
    }

    /// What a name may be broken into: its words; a double one after its
    /// hyphen; and letters only where a whole line wouldn't take the word.
    private static func nameParts(_ word: String, _ pens: Pens, plain: Bool) -> [String] {
        if isHan(word) { return runs(word) }
        var parts = [""]
        for letter in word {
            parts[parts.count - 1].append(letter)
            if letter == "-" { parts.append("") }
        }
        return parts.filter { !$0.isEmpty }.flatMap { long($0, pens, plain: plain) > Names.word ? $0.map { String($0) } : [$0] }
    }

    private struct Piece {
        var text: String
        /// (None: a space.)
        var face: Face?
    }

    private static func lacks(_ text: String, _ pens: Pens) -> Bool {
        text.contains { $0 != " " && $0 != "\n" && pens.has($0) == nil }
    }

    /// Single letters where a pen has them, else whole stretches in the
    /// Mac's own font. `plain`: all of it is.
    private static func pieces(_ text: String, _ pens: Pens, plain: Bool) -> [Piece] {
        if text.isEmpty { return [] }
        if plain { return [Piece(text: text, face: .plain)] }
        var out: [Piece] = []
        for (index, word) in text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { out.append(Piece(text: " ", face: nil)) }
            if word.isEmpty { continue }
            for part in isHan(String(word)) ? runs(String(word)) : [String(word)] {
                if !lacks(part, pens) {
                    out += part.map { Piece(text: String($0), face: pens.has($0)) }
                } else if out.last?.face == .plain {
                    out[out.count - 1].text += part
                } else if out.last?.text == " ", out.count > 1, out[out.count - 2].face == .plain {
                    out.removeLast()
                    out[out.count - 1].text += " " + part
                } else {
                    out.append(Piece(text: part, face: .plain))
                }
            }
        }
        return out
    }

    /// How long `text` is in ems, as it's set down.
    static func long(_ text: String, _ pens: Pens, plain: Bool = false) -> Double {
        pieces(text, pens, plain: plain).reduce(0) { sum, piece in
            guard let face = piece.face else { return sum + space }
            return sum + pens.measure(face, piece.text).wide * face.fit.scale * face.fit.step
        }
    }

    // MARK: A few lines in one hand

    struct Hand {
        var role: Role, size: Double, nib: Double, wild: Double
        var lead = 1.0, slope = 0.0, plain = false
        /// What its first line begins with in the pen, `plain` or not.
        var before = ""
        /// Where its ink ends, if not where it happens to.
        var right: Double?
        /// What its chance goes by, if not its role.
        var key: String?
    }

    struct Block {
        var units: [Unit] = []
        var box = Box(left: .infinity, right: -.infinity, top: .infinity, bottom: -.infinity)

        mutating func move(_ x: Double, _ y: Double) {
            for index in units.indices {
                units[index].x += x
                units[index].y += y
            }
            box = Box(left: box.left + x, right: box.right + x, top: box.top + y, bottom: box.bottom + y)
        }
    }

    /// Each letter where it's set down, the first line standing on 0.
    static func write(_ lines: [String], _ hand: Hand, _ pens: Pens) -> Block {
        var block = Block(), down = 0.0, count = 0
        let key = hand.key ?? hand.role.rawValue, size = hand.size, wild = hand.wild
        for (row, text) in lines.enumerated() {
            var own = Chance("\(key)/\(row)")
            let tilt = own.next() * 0.012 * wild + hand.slope, pitch = own.next(), shift = own.next()
            if row > 0 { down += hand.lead * size * (1 + pitch * 0.02 * wild) }
            let off = row > 0 ? shift * 0.02 * wild * size : 0
            var at = 0.0, walk = 0.0
            let start = row == 0 ? hand.before : ""
            for piece in pieces(start, pens, plain: false) + pieces(String(text.dropFirst(start.count)), pens, plain: hand.plain) {
                var n = Chance("\(key)/\(count)/\(piece.text)")
                count += piece.text.utf16.count
                guard let face = piece.face else {
                    at += space * size * (1 + n.next() * 0.14 * wild)
                    continue
                }
                let fit = face.fit, measure = pens.measure(face, piece.text), loose = face == .plain ? 0 : wild
                walk = walk * 0.72 + n.next() * 0.016 * loose
                let tall = fit.scale * (1 + n.next() * 0.045 * loose)
                let across = tall * (1 + n.next() * 0.035 * loose)
                let turn = n.next() * 2.2 * loose * Double.pi / 180, lean = n.next() * 0.045 * loose
                let half = measure.wide * across * size / 2, x = at + half
                let unit = Unit(text: piece.text, face: face, role: hand.role, x: x + off, y: down - walk * size - x * tilt, size: size,
                                across: across, tall: tall, turn: -turn - tilt, lean: lean, nib: hand.nib * fit.nib, measure: measure)
                at += measure.wide * across * fit.step * size + n.next() * 0.012 * loose * size
                let start = unit.x - half
                block.box.left = min(block.box.left, start + measure.left * across * size - unit.nib)
                block.box.right = max(block.box.right, start + measure.right * across * size + unit.nib)
                block.box.top = min(block.box.top, unit.y - measure.top * tall * size - unit.nib)
                block.box.bottom = max(block.box.bottom, unit.y + measure.bottom * tall * size + unit.nib)
                block.units.append(unit)
            }
        }
        if let right = hand.right { block.move(right - block.box.right, 0) }
        return block
    }

    // MARK: The title's lines

    /// The lines that let it be written biggest. `before`: it's a name, after
    /// this ("for "), which it stays on a line with.
    static func breaks(_ text: String, width: Double, height: Double, _ pens: Pens, most: Double = Title.most, before: String? = nil) -> (lines: [String], size: Double) {
        struct Part { var text: String, gap: Bool, cost: Double, count: Int, isSmall: Bool }
        let plain = lacks(text, pens), asia = isHan(text), lead = before != nil ? Names.lead(text) : asia ? 1 : Title.lead, spaced = text.contains(" ")
        var parts: [Part] = []
        let name = before.map { $0.isEmpty ? 0 : 1 } // (the word it begins with)
        for (index, word) in text.split(separator: " ").map(String.init).enumerated() {
            let han = isHan(word)
            let inner = name != nil ? nameParts(word, pens, plain: plain) : han ? runs(word) : word.count > longest ? word.map { String($0) } : [word]
            for (k, part) in inner.enumerated() {
                var cost = index > 0 && index == name ? 0.0 : 1
                if k > 0 { cost = !han ? (name == nil ? 0.6 : 0.9) : closes(part) || opens(inner[k - 1]) ? 0.3 : spaced ? 0.8 : 1 }
                parts.append(Part(text: part, gap: index > 0 && k == 0, cost: cost, count: part.utf16.count, isSmall: small.contains(part.lowercased())))
            }
        }
        guard !parts.isEmpty else { return ([], most) }
        var ends = [0.0], counts = [0]
        for part in parts {
            ends.append(ends[ends.count - 1] + long(part.text, pens, plain: plain) + (part.gap ? space : 0))
            counts.append(counts[counts.count - 1] + part.count)
        }
        let n = parts.count
        func span(_ a: Int, _ b: Int) -> Double { ends[b] - ends[a] - (parts[a].gap ? space : 0) }
        var best = (score: 0.0, cuts: [0, n], size: most)
        func go(_ cuts: [Int], _ longest: Double, _ shortest: Double, _ cost: Double) {
            let from = cuts[cuts.count - 1], rows = cuts.count, rest = span(from, n)
            let long = max(longest, rest), short = min(shortest, rest)
            let size = min(width / long, height / (1.02 + Double(rows - 1) * lead), most)
            var score = size * (1 - 0.1 * (long - short) / long) * (1 - 0.02 * Double(rows - 1)) * cost
            if rows > 1, !asia, counts[n] - counts[from] < 2 { score *= 0.7 }
            if score > best.score + 1e-9 { best = (score, cuts + [n], size) }
            if rows == Title.lines || from + 1 >= n { return }
            for to in (from + 1)..<n {
                let here = span(from, to)
                var more = cost * parts[to].cost
                if parts[to - 1].isSmall { more *= 0.94 }
                if !asia, counts[to] - counts[from] < 2 { more *= 0.7 }
                go(cuts + [to], max(longest, here), min(shortest, here), more)
            }
        }
        go([0], 0, .infinity, 1)
        let lines = zip(best.cuts, best.cuts.dropFirst()).map { a, b in
            parts[a..<b].enumerated().map { ($1.gap && $0 > 0 ? " " : "") + $1.text }.joined()
        }
        return (lines, best.size)
    }

    // MARK: The note's lines

    private static func fill(_ text: String, _ width: Double, _ pens: Pens, plain: Bool) -> [String] {
        var out: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var row = "", at = 0.0
            for (index, word) in line.split(separator: " ", omittingEmptySubsequences: false).map(String.init).enumerated() {
                var inner = isHan(word) ? runs(word) : [word]
                if inner.contains(where: { long($0, pens, plain: plain) > width }) { inner = word.map { String($0) } }
                var glued: [String] = []
                for part in inner {
                    if let last = glued.last, closes(part) || opens(last) { glued[glued.count - 1] += part } else { glued.append(part) }
                }
                for (k, part) in glued.enumerated() {
                    let gap = index > 0 && k == 0 && !row.isEmpty, wide = long(part, pens, plain: plain)
                    if !row.isEmpty, at + (gap ? space : 0) + wide > width {
                        out.append(row)
                        row = ""
                        at = 0
                    }
                    let spaced = gap && !row.isEmpty
                    at += (spaced ? space : 0) + wide
                    row += (spaced ? " " : "") + part
                }
            }
            out.append(row)
        }
        return out
    }

    /// Even lines: narrower rather than one stray word at the end.
    private static func wrap(_ text: String, _ width: Double, _ pens: Pens, plain: Bool) -> [String] {
        let first = fill(text, width, pens, plain: plain)
        if text.contains("\n") { return first }
        var narrow = width
        while narrow > width * 0.7 {
            let lines = fill(text, narrow, pens, plain: plain)
            if lines.count > first.count { break }
            let wides = lines.map { long($0, pens, plain: plain) }
            if lines.count == 1 || wides[wides.count - 1] > 0.38 * (wides.max() ?? 0) { return lines }
            narrow *= 0.985
        }
        return first
    }

    // MARK: The sleeve

    private struct Placed { var block: Block, lines: [Line] }

    static func sleeve(_ words: Words, _ pens: Pens) -> Page {
        let title = tidy(words.title), to = tidy(words.to), from = tidy(words.from), note = tidy(words.note)
        let said = title.lowercased(), named = !words.bare && (!to.isEmpty || !said.contains("for you"))

        struct Signed {
            var block: Block, rows: [String], size: Double
            /// Its longest line, and from one to the next.
            var full: Double, lead = 0.0
            /// How much lower its last line is than its first.
            var more: Double { Double(rows.count - 1) * lead }
            func places(_ y: Double) -> [Double] { rows.indices.map { y + Double($0) * lead } }
        }
        /// A long name's lines.
        func spread(_ before: String, _ who: String) -> (lines: [String], size: Double)? {
            guard who.unicodeScalars.count > Names.short else { return nil }
            return breaks(before + who, width: width * 0.96, height: Names.height, pens, most: Names.size * (isHan(who) ? 0.95 : 1), before: before)
        }
        let toLines = named ? spread("for ", to) : nil, fromLines = words.bare ? nil : spread(note.isEmpty ? "from " : "", from)

        /// `before`, "for " or "from ", stays in the pen; a name it lacks is
        /// all in one other face.
        func signed(_ before: String, _ who: String, _ role: Role, _ y: Double, slope: Double = 0, right: Double? = nil) -> Signed {
            if let name = role == .to ? toLines : fromLines {
                let plain = lacks(who, pens), size = name.size, lead = Names.lead(who)
                var block = write(name.lines, Hand(role: role, size: size, nib: Names.nib * pow(size / Names.size, 0.6), wild: Names.wild, lead: lead, slope: slope,
                                                   plain: plain, before: plain ? before : "", right: right), pens)
                block.move(0, y)
                return Signed(block: block, rows: name.lines, size: size, full: (name.lines.map { long($0, pens, plain: plain) }.max() ?? 0) * size, lead: size * lead)
            }
            let plain = lacks(who, pens), full = long(before, pens) + long(who, pens, plain: plain)
            let size = min(Names.size * (isHan(who) ? 0.95 : 1), width * 0.96 / max(full, 0.1))
            var hand = Hand(role: role, size: size, nib: Names.nib * pow(size / Names.size, 0.6), wild: Names.wild, slope: slope, plain: plain && before.isEmpty, right: right)
            var block = write([before.isEmpty ? who : plain ? before : before + who], hand, pens)
            if !before.isEmpty, plain {
                (hand.plain, hand.key) = (true, role.rawValue + "/name")
                var after = write([who], hand, pens)
                after.move(long(before, pens) * size, 0)
                block = Block(units: block.units + after.units,
                              box: Box(left: block.box.left, right: after.box.right, top: min(block.box.top, after.box.top), bottom: max(block.box.bottom, after.box.bottom)))
            }
            block.move(0, y)
            return Signed(block: block, rows: [before + who], size: size, full: full * size)
        }
        func flush(_ block: Block) -> Block {
            var block = block
            block.move(left - block.box.left, 0)
            return block
        }

        // Names and note first: the title has what they leave.
        func pack(_ shrink: Double) -> [Placed] {
            var out: [Placed] = [], y = 0.0
            func add(_ role: Role, _ block: Block, _ rows: [String], _ size: Double, _ places: [Double]) {
                out.append(Placed(block: block, lines: zip(rows, places).map { Line(role: role, text: $0, x: block.box.left, y: $1, size: size) }))
            }
            if named {
                let name = to.isEmpty ? "you" : to, one = signed("for ", name, .to, 0)
                add(.to, flush(one.block), one.rows, one.size, one.places(0))
                y = one.more
            }
            if !note.isEmpty {
                let asia = isHan(note), size = Note.size * (asia ? 1.16 : isKorean(note) ? 1.12 : 1) * shrink, lead = Note.lead * (asia ? 1.1 : 1)
                let all = note.filter { !$0.isWhitespace }, plain = 3 * all.count(where: { pens.has($0) == nil }) > all.count
                let rows = wrap(note, width * 0.975 / size, pens, plain: plain), wides = rows.map { long($0, pens, plain: plain) * size }
                y += (named ? Names.size * 0.2 : 0) + size * 0.98
                var block = write(rows, Hand(role: .note, size: size, nib: Note.nib * shrink, wild: Note.wild, lead: lead, plain: plain), pens)
                block.move(0, y)
                let first = y
                add(.note, flush(block), rows, size, rows.indices.map { first + Double($0) * size * lead })
                y += Double(rows.count - 1) * size * lead
                if !from.isEmpty, !words.bare {
                    let probe = signed("", from, .from, 0), last = wides[wides.count - 1], above = wides.count > 1 ? wides[wides.count - 2] : 0
                    let beside = probe.rows.count == 1 && last + probe.full + size * 1.1 < width && above + probe.full * 0.9 < width
                    y += beside ? probe.size * 0.16 : probe.size * 0.84 + size * 0.26
                    // (A long one goes uphill under all of the note's last line.)
                    if fromLines != nil { y += last * 0.04 + probe.size * (Names.lead(from) - 1) * 1.5 }
                    let under = max(wides.max() ?? 0, probe.full) + size * 0.4
                    let right = left + min(width, max(under, beside ? last + probe.full + size * 1.1 : 0))
                    let one = signed("", from, .from, y, slope: 0.04, right: right)
                    add(.from, one.block, one.rows, one.size, one.places(y))
                }
            } else if !from.isEmpty, !words.bare, !said.contains("from " + from.lowercased()) {
                y += named ? Names.size * 0.98 : 0
                let one = signed("from ", from, .from, y)
                add(.from, flush(one.block), one.rows, one.size, one.places(y))
            }
            return out
        }
        func ends(_ placed: [Placed]) -> (top: Double, bottom: Double) {
            (placed.map(\.block.box.top).min() ?? 0, placed.map(\.block.box.bottom).max() ?? 0)
        }
        var under = pack(1), shrink = 0.95
        while ends(under).bottom - ends(under).top > Note.most, shrink > 0.5 {
            under = pack(shrink)
            shrink *= 0.95
        }
        let edges = ends(under), tall = edges.bottom - edges.top, between = under.isEmpty || title.isEmpty ? 0 : gap

        var head: Placed?
        if !title.isEmpty {
            let asia = isHan(title), isLong = title.unicodeScalars.count > Title.long, room = min(Title.height * (words.bare ? 1.6 : 1), 1 - 1.7 * left - tall - between)
            let (rows, size) = breaks(title, width: Title.width, height: room, pens, most: Title.most * (asia ? 0.92 : 1), before: isLong ? "" : nil)
            let lead = isLong ? Names.lead(title) : asia ? 1 : Title.lead
            let hand = Hand(role: .title, size: size, nib: min(Title.nib, size * Title.thick), wild: Title.wild, lead: lead, slope: Title.slope, plain: lacks(title, pens))
            let block = flush(write(rows, hand, pens))
            head = Placed(block: block, lines: rows.enumerated().map { Line(role: .title, text: $1, x: block.box.left, y: Double($0) * size * lead, size: size) })
        }
        let first = head.map { $0.block.box.bottom - $0.block.box.top } ?? 0, all = first + tall + between, top = (1 - all) / 2
        func moved(_ placed: Placed, _ by: Double) -> Placed {
            var placed = placed
            placed.block.move(0, by)
            for index in placed.lines.indices { placed.lines[index].y += by }
            return placed
        }
        let placed = (head.map { [moved($0, top - $0.block.box.top)] } ?? []) + under.map { moved($0, top + first + between - edges.top) }
        guard !placed.isEmpty else { return Page() }
        return Page(units: placed.flatMap(\.block.units), lines: placed.flatMap(\.lines),
                    box: Box(left: placed.map(\.block.box.left).min() ?? 0, right: placed.map(\.block.box.right).max() ?? 0, top: top, bottom: top + all))
    }

    // MARK: Other things that are written on

    /// The front of the mailer: who it's from, and in marker who it's for.
    static func mailer(to: String, from: String, _ pens: Pens) -> Page {
        let to = tidy(to), from = tidy(from), left = 0.072
        var blocks: [Block] = []
        if from.unicodeScalars.count > Names.short {
            // (Between the strip and who it's for, left of "Do not bend".)
            let name = breaks("from " + from, width: 0.56, height: 0.125, pens, most: 0.06, before: "from ")
            let plain = lacks(from, pens)
            var block = write(name.lines, Hand(role: .from, size: name.size, nib: 0.0015, wild: Names.wild, lead: Names.lead(from), plain: plain,
                                               before: plain ? "from " : "", key: "mailer"), pens)
            block.move(left - block.box.left, 0.168 - block.box.top)
            blocks.append(block)
        } else if !from.isEmpty {
            let text = "from " + from, plain = lacks(from, pens), long = long(text, pens, plain: plain)
            var block = write([text], Hand(role: .from, size: min(0.082, 0.5 / max(long, 0.1)), nib: 0.0017, wild: Names.wild, plain: plain, key: "mailer"), pens)
            block.move(left - block.box.left, 0.232)
            blocks.append(block)
        }
        let who = to.isEmpty ? "you" : to, han = isHan(who), plain = lacks(who, pens)
        var lines = [who], size = min(0.82 / max(long(who, pens, plain: plain), 0.1), han ? 0.38 : 0.49)
        if who.unicodeScalars.count > Names.short { (lines, size) = breaks(who, width: 0.82, height: 0.46, pens, most: 0.19, before: "") }
        var name = write(lines, Hand(role: .title, size: size, nib: min(0.0135, size * 0.034), wild: Title.wild, lead: Names.lead(who), slope: 0.02, plain: plain, key: "mailer/to"), pens)
        name.move(left - name.box.left, 0.625 - (name.box.top + name.box.bottom) / 2)
        blocks.append(name)
        return Page(blocks)
    }

    /// Down a spine, `thick` of its height across: its name in marker, and
    /// who it's from at the foot. Written lying down, its head at the left.
    static func spine(_ title: String, from: String, thick: Double, _ pens: Pens) -> Page {
        let title = tidy(title), from = tidy(from)
        func line(_ text: String, _ role: Role, room: Double, most: Double, nib: Double) -> Block {
            let plain = lacks(text, pens), han = isHan(text)
            let size = min(room / max(long(text, pens, plain: plain), 0.1), most * (han ? 0.92 : 1))
            var block = write([text], Hand(role: role, size: size, nib: size * nib, wild: 0.6, plain: plain, key: "spine"), pens)
            block.move(0, thick / 2 + size * (han ? 0.29 : 0.25))
            return block
        }
        var blocks: [Block] = []
        if from.unicodeScalars.count > Names.short {
            // A long one's on as many lines as there's room for. (With no
            // name of its own a record is "A record from …": said once.)
            if !title.contains(from) {
                let (lines, size) = breaks(from, width: 0.38, height: thick * 0.84, pens, most: thick * 0.5, before: "")
                var name = write(lines, Hand(role: .from, size: size, nib: size * 0.02, wild: 0.6, lead: Names.lead(from), plain: lacks(from, pens), key: "spine"), pens)
                name.move(0.965 - name.box.right, thick / 2 - (name.box.top + name.box.bottom) / 2)
                blocks.append(name)
            }
        } else if !from.isEmpty {
            var name = line(from, .from, room: 0.28, most: thick * 0.56, nib: 0.02)
            name.move(0.965 - name.box.right, 0)
            blocks.append(name)
        }
        let room = (blocks.first?.box.left ?? 0.97) - 0.04 - 0.035
        var name = line(title, .title, room: room, most: thick * 0.70, nib: 0.034)
        name.move(0.04 - name.box.left, 0)
        blocks.append(name)
        return Page(blocks)
    }

    // MARK: The card

    /// The card's shade, the same for a record wherever it's seen: its first
    /// song says which.
    static let shades: [(red: Double, green: Double, blue: Double)] = [
        (0.98, 0.955, 0.925), (0.95, 0.917, 0.889), (0.975, 0.955, 0.93), (0.91, 0.865, 0.81), (0.96, 0.95, 0.955), (0.925, 0.89, 0.86),
    ]
    static func shade(_ song: String) -> Int { Int(seed(song) % UInt32(shades.count)) }
}
