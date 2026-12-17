import AppKit
import SwiftUI

/// The words are the picture: a title broken into lines, each stretched to
/// run from edge to edge, that together fill the sleeve.
///
/// Of every way to break it, the one that fills the sleeve with its letters
/// nearest their own shape wins; short words ("for the") aren't left a line
/// to themselves, nor one Chinese character. Then every line is made taller
/// or flatter by as much, first with the font's own width and then, so far
/// and no further, by squeezing it. What can't be filled stays empty above
/// the words: they stand on the bottom edge.
///
/// The web page does the same (`site/gift/title.js`). Change both, and what
/// both are tested with (`Tests/Vinyl33Tests/Fixtures/big_words.json`).
enum BigWords {
    /// A line as it's drawn, in a box 1 wide: where its baseline begins, the
    /// size of its font, the font's own width (62 to 125 %), and how much is
    /// still to be scaled across.
    struct Line: Equatable {
        var text: String
        var x, y, size, width, stretch: Double
    }

    /// A piece's length in each of `widths`, the empty edges it has, and how
    /// far its ink goes over and under the baseline: all in ems.
    struct Measured: Equatable {
        var widths: [Double]
        var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0
    }

    struct Shape: Hashable {
        /// Of the box, its width being 1.
        var height: Double
        /// The most lines.
        var most = 6
        /// How much of the height goes over the bottom edge.
        var crop = 0.05
        /// A very long word may be broken.
        var breaks = true
    }

    /// Archivo's capitals, and the widths it comes in.
    static let cap = 0.686, widths = [62.0, 100, 125]
    /// How far past that a line is squeezed and stretched: Latin, and what's
    /// made of squares.
    private static let supple = (0.72, 1.3), stiff = (0.8, 1.22)
    private static let gap = 0.018
    private static let long = 10
    private static let small: Set<String> = Set("A AN AND AS AT BY FOR FROM I IN IS IT MY OF ON OR SO THE THIS TO WE WITH YOU YOUR".components(separatedBy: " "))
    private static let noStart = Set("，。、！？：；）」』】》〉〕…ー·々〻ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮ％!?,.:;)]}'\"’”%")
    private static let noEnd = Set("（「『【《〈〔([{‘“")

    // MARK: What it's broken into

    enum Joint { case space, none, hyphen }

    /// What a line may be broken between: words; each character of Chinese
    /// and Japanese; and the parts of a very long word.
    struct Piece: Equatable {
        var text: String
        /// To the one before.
        var joint: Joint
    }

    static func pieces(_ text: String, breaks: Bool = true) -> [Piece] {
        var out: [Piece] = []
        for word in text.uppercased().split(whereSeparator: \.isWhitespace) {
            var run: [Character] = []
            let first = out.count
            func put(_ text: String, _ joint: Joint) { out.append(Piece(text: text, joint: out.count == first ? .space : joint)) }
            func part(_ all: ArraySlice<Character>) {
                let all = Array(all)
                guard all.count > long else { return put(String(all), .none) }
                let count = (all.count + 6) / 7
                var from = 0, joint = Joint.none
                for part in 1...count {
                    var to = Int((Double(part * all.count) / Double(count)).rounded())
                    if part < count {
                        // Where it can be said: before a consonant with a vowel after it.
                        to = [to, to - 1, to + 1].first { i in
                            isLetter(all[i]) && !isVowel(all[i]) && i + 1 < all.count && isVowel(all[i + 1])
                        } ?? to
                    }
                    put(String(all[from..<to]), joint)
                    joint = to < all.count && isLetter(all[to - 1]) && isLetter(all[to]) ? .hyphen : .none
                    from = to
                }
            }
            func flush() {
                let all = run
                run = []
                guard !all.isEmpty else { return }
                guard breaks else { return put(String(all), .none) }
                var from = 0 // (after a hyphen or a stroke of its own, in between words)
                for i in stride(from: 3, through: all.count - 3, by: 1) where i - from >= 3 && "-–—/".contains(all[i - 1]) {
                    part(all[from..<i])
                    from = i
                }
                part(all[from...])
            }
            for letter in word {
                guard isIdeograph(letter) else {
                    // A mark stays with the character before it.
                    if run.isEmpty, out.count > first, noStart.contains(letter), out[out.count - 1].text.contains(where: isIdeograph) {
                        out[out.count - 1].text.append(letter)
                    } else { run.append(letter) }
                    continue
                }
                if let opening = run.last, noEnd.contains(opening) { // …and an opening one with the one after
                    run.removeLast()
                    flush()
                    put(String([opening, letter]), .none)
                    continue
                }
                flush()
                if out.count > first, noStart.contains(letter) { out[out.count - 1].text.append(letter) } else { put(String(letter), .none) }
            }
            flush()
        }
        return out
    }

    /// Chinese and Japanese.
    private static func isIdeograph(_ letter: Character) -> Bool {
        letter.unicodeScalars.contains {
            switch $0.value {
            case 0x2E80...0x2FDF, 0x3005...0x3007, 0x3021...0x3029, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
                 0xF900...0xFAFF, 0xFF66...0xFF9D, 0x20000...0x3FFFF: true
            default: false
            }
        }
    }

    /// Latin and its like, figures and marks.
    private static func isSupple(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy {
            switch $0.value {
            case 0x20...0x52F, 0x1E00...0x1FFF, 0x2000...0x2BFF: true
            default: false
            }
        }
    }

    private static func isAlphabetic(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    private static func isLetter(_ letter: Character) -> Bool {
        letter.unicodeScalars.first.map(isAlphabetic) == true && isSupple(String(letter))
    }

    private static func isVowel(_ letter: Character) -> Bool {
        letter.unicodeScalars.contains {
            switch $0.value {
            case 0xC0...0xC6, 0xC8...0xCF, 0xD2...0xD6, 0xD8...0xDD: true
            default: "AEIOUY".unicodeScalars.contains($0)
            }
        }
    }

    /// Nothing in it to read: "&", "–".
    private static func isOnlyMarks(_ text: String) -> Bool {
        !text.unicodeScalars.contains {
            switch $0.properties.generalCategory {
            case .decimalNumber, .letterNumber, .otherNumber, .otherSymbol: true
            default: isAlphabetic($0)
            }
        }
    }

    // MARK: Laid out

    private struct Size {
        var widths: [Double]
        var left, right, top, bottom: Double
        var isSupple, isSquare, isSmall: Bool
        var length: Int

        init(_ text: String, _ m: Measured) {
            widths = m.widths
            (left, right) = (m.left, m.right)
            isSupple = BigWords.isSupple(text)
            isSquare = text.contains(where: BigWords.isIdeograph)
            isSmall = BigWords.small.contains(text) || BigWords.isOnlyMarks(text)
            length = text.count
            // Capitals are all as tall as each other; accents and tails count when they're real.
            if isSquare {
                (top, bottom) = (0.85, 0.09)
            } else {
                top = isSupple && m.top < BigWords.cap + 0.04 ? BigWords.cap : max(m.top, BigWords.cap)
                bottom = isSupple && m.bottom < 0.05 ? 0 : max(m.bottom, 0)
            }
        }

        /// (Its edges get narrower as the letters do.)
        func edge(_ side: Double, at k: Int) -> Double { side * widths[k] / max(widths[1], 0.01) }
    }

    private struct Candidate {
        var from, to: Int
        var widths: [Double]
        var left = 0.0
        /// Ends in the middle of a word, with a hyphen or without.
        var isCut = false, isTorn = false
        /// How tall its ink is, the most of it over the baseline.
        var tall = 0.0, top = 0.0
        /// The size its letters are when it's as wide as the box.
        var natural = 0.0
        /// How much taller, and how much flatter, than that it may be.
        var tallest = 1.0, flattest = 1.0
        /// How much of it may go over the bottom edge.
        var over = 0.0
        /// What's wrong with it as one line of several.
        var fault = 0.0

        func size(_ by: Double) -> Double { natural * min(max(by, flattest), tallest) }
    }

    static func lay(_ text: String, _ shape: Shape, measure: (String) -> Measured) -> [Line] {
        let all = pieces(text, breaks: shape.breaks), count = all.count
        guard count > 0 else { return [] }
        let sizes = all.map { Size($0.text, measure($0.text)) }
        let space = measure(" ").widths, hyphen = measure("-").widths
        let isSpaced = all.dropFirst().contains { $0.joint == .space }

        var made: [Int: Candidate] = [:]
        func line(_ from: Int, _ to: Int) -> Candidate {
            if let one = made[from * 100 + to] { return one }
            var one = Candidate(from: from, to: to, widths: [])
            let first = sizes[from], last = sizes[to - 1], inside = sizes[from..<to]
            one.isCut = to < count && all[to].joint == .hyphen
            one.isTorn = to < count && isSpaced && all[to].joint == .none
            for k in 0..<3 {
                var wide = -first.edge(first.left, at: k)
                if !one.isCut { wide -= last.edge(last.right, at: k) }
                for i in from..<to {
                    wide += sizes[i].widths[k]
                    if i > from, all[i].joint == .space { wide += space[k] }
                }
                if one.isCut { wide += hyphen[k] }
                one.widths.append(max(wide, 0.05))
            }
            one.left = first.left
            one.top = inside.map(\.top).max() ?? 0
            one.tall = one.top + (inside.map(\.bottom).max() ?? 0)
            one.natural = 1 / one.widths[1]
            let isSupple = inside.allSatisfy(\.isSupple), limits = isSupple ? supple : stiff
            one.tallest = one.widths[1] / (min(one.widths[0], one.widths[1]) * limits.0)
            one.flattest = one.widths[1] / (max(one.widths[2], one.widths[1]) * limits.1)
            one.over = isSupple ? 0.13 : 0.1
            if inside.allSatisfy(\.isSmall) { one.fault += 0.7 } else if to < count, last.isSmall { one.fault += 0.35 } // ("for the" goes with what comes after)
            if to - from == 1, first.isSquare { one.fault += 1.3 }
            if !first.isSquare, inside.reduce(0, { $0 + $1.length }) < 3 { one.fault += 0.8 }
            if one.isCut { one.fault += 0.3 }
            if one.isTorn { one.fault += 0.15 }
            made[from * 100 + to] = one
            return one
        }

        /// All of them taller (or flatter) by as much, as far as each can go,
        /// to fill `goal`: by how much, and how tall they are then.
        func fill(_ some: [Candidate], _ goal: Double) -> (by: Double, tall: Double) {
            func tall(_ by: Double) -> Double { some.reduce(0) { $0 + $1.size(by) * $1.tall } }
            var low = 0.1, high = 10.0
            for _ in 0..<24 {
                let middle = (low * high).squareRoot()
                if tall(middle) < goal { low = middle } else { high = middle }
            }
            return ((low * high).squareRoot(), tall(high))
        }
        func goal(_ some: [Candidate], _ over: Double) -> Double { shape.height + over - gap * Double(some.count - 1) }

        var best: [Candidate] = [], least = Double.infinity
        func judge(_ some: [Candidate]) {
            let goal = goal(some, shape.height * shape.crop), tall = fill(some, goal).tall
            let talls = some.map { $0.natural * $0.tall }
            var cost = abs(log(goal / talls.reduce(0, +))) + 0.02 * Double(some.count)
            cost += 2 * max(goal - tall, 0) / shape.height
            cost += 5 * max(tall - goal, 0) / shape.height
            if some.count > 1 {
                for one in some { cost += one.fault }
                if (talls.max() ?? 0) > 5 * (talls.min() ?? 0) { cost += 0.5 }
            }
            if cost < least - 1e-9 { (least, best) = (cost, some) }
        }
        let whole = line(0, count).widths[1]
        func go(_ from: Int, _ some: [Candidate], _ left: Int) {
            guard left > 1 else { return judge(some + [line(from, count)]) }
            for to in stride(from: from + 1, through: count - left + 1, by: 1) {
                if count > 12 { // (too many ways to try them all: only lines about as long as each other)
                    let share = line(from, to).widths[1] * Double(some.count + left) / whole
                    if share > 1.5 { break }
                    if share < 0.6 { continue }
                }
                go(to, some + [line(from, to)], left - 1)
            }
        }
        for n in 1...min(shape.most, count) { go(0, [], n) }
        if best.isEmpty { judge([line(0, count)]) }

        // The last line goes a little over the edge, never by much of its own height.
        var over = shape.height * shape.crop, filled = (by: 1.0, tall: 1.0)
        let last = best[best.count - 1]
        for _ in 0..<3 {
            filled = fill(best, goal(best, over))
            over = min(shape.height * shape.crop, last.over * last.size(filled.by) * last.tall)
        }
        let shrink = min(goal(best, over) / filled.tall, 1)
        var y = shape.height + over - filled.tall * shrink - gap * Double(best.count - 1)
        return best.map { one in
            let size = one.size(filled.by) * shrink
            let past = min(0.005, 0.0125 * size), target = (1 + 2 * past) * shrink / size
            let narrow = one.widths[0], normal = one.widths[1], wide = one.widths[2]
            var width = 100.0
            if target < normal, narrow < normal { width = 62 + 38 * max((target - narrow) / (normal - narrow), 0) }
            if target > normal, wide > normal { width = 100 + 25 * min((target - normal) / (wide - normal), 1) }
            let now = width < 100 ? narrow + (normal - narrow) * (width - 62) / 38 : normal + (wide - normal) * (width - 100) / 25
            let stretch = target / now, left = one.left * now / normal
            var text = ""
            for i in one.from..<one.to { text += (i > one.from && all[i].joint == .space ? " " : "") + all[i].text }
            if one.isCut { text += "-" }
            defer { y += one.tall * size + gap }
            return Line(text: text, x: -past - left * size * stretch, y: y + one.top * size, size: size, width: width, stretch: stretch)
        }
    }
}

// MARK: - Drawn

/// Big words laid out with the real letters, to draw at any size.
@MainActor
final class BigWordsArt {
    let lines: [BigWords.Line]
    private let drawn: [CTLine]
    /// The size its letters are made at.
    private static let em: CGFloat = 100

    init(_ text: String, _ shape: BigWords.Shape, faces: GiftFaces = .shared) {
        func line(_ text: String, _ width: CGFloat) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: faces.font(Self.em, 900, width: width), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]))
        }
        lines = BigWords.lay(text, shape) { piece in
            let some = BigWords.widths.map { line(piece, $0) }
            var measured = BigWords.Measured(widths: some.map { CTLineGetTypographicBounds($0, nil, nil, nil) / Self.em })
            let ink = Self.ink(some[1])
            if !ink.isNull, !ink.isEmpty {
                measured.left = ink.minX / Self.em
                measured.right = measured.widths[1] - ink.maxX / Self.em
                (measured.top, measured.bottom) = (ink.maxY / Self.em, -ink.minY / Self.em)
            }
            return measured
        }
        drawn = lines.map { line($0.text, $0.width) }
    }

    private static func ink(_ line: CTLine) -> CGRect {
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard ink.isNull || ink.isEmpty || ink.height < 1 else { return ink }
        // Emoji are pictures, with no outline to go by.
        var all = CGRect.null
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let box = CTRunGetImageBounds(run, nil, CFRange())
            if !box.isNull, !box.isEmpty { all = all.union(box) }
        }
        return all
    }

    /// Laid out once for each text and shape.
    private struct Key: Hashable { var text: String; var shape: BigWords.Shape }
    private static var made: [Key: BigWordsArt] = [:]
    /// How many were laid out (for the tests).
    private(set) static var count = 0

    static func of(_ text: String, _ shape: BigWords.Shape) -> BigWordsArt {
        let key = Key(text: text, shape: shape)
        if let art = made[key] { return art }
        if made.count > 60 { made = [:] } // (typing makes a new one with each letter)
        count += 1
        let art = BigWordsArt(text, shape)
        made[key] = art
        return art
    }

    /// In `context`, counting from the top, the box `width` wide.
    func draw(in context: CGContext, width: CGFloat) {
        for (line, letters) in zip(lines, drawn) {
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: line.x * width, y: line.y * width)
            let scale = line.size * width / Self.em
            context.scaleBy(x: scale * line.stretch, y: -scale)
            context.textPosition = .zero
            CTLineDraw(letters, context)
            context.restoreGState()
        }
    }
}

/// Big words filling `width`, over as much of the height as `shape` says.
struct BigWordsView: View, @preconcurrency Equatable {
    let text: String
    let shape: BigWords.Shape
    let width: CGFloat
    var color = GiftInk.black

    init(_ text: String, width: CGFloat, height: CGFloat, most: Int = 6, crop: Double = 0.05, breaks: Bool = true, color: Color = GiftInk.black) {
        (self.text, self.width, self.color) = (text, width, color)
        // (Rounded: a window a hair taller isn't a new shape.)
        shape = BigWords.Shape(height: (Double(height / width) * 1000).rounded() / 1000, most: most, crop: crop, breaks: breaks)
    }

    var body: some View {
        let art = BigWordsArt.of(text, shape), width = width, color = color
        let height = width * shape.height, over = (width * 0.02).rounded(.up) // (round letters go a little over the top)
        Canvas { context, _ in
            context.withCGContext { context in
                context.setFillColor(NSColor(color).cgColor)
                context.translateBy(x: 0, y: over)
                art.draw(in: context, width: width)
            }
        }
        .frame(width: width, height: height + over)
        .clipped()
        .padding(.top, -over)
        .accessibilityHidden(true)
    }
}
