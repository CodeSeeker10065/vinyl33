import AppKit
import CoreText
import ImageIO
import SwiftUI

/// The pens a friend's record is written with: one for Latin, one for
/// Chinese, one for Korean, each a font that comes with the app
/// (`scripts/gift-fonts.py`). Read from the app's own files, as `GiftFaces`
/// says why. Without one of them the Mac's own font writes what it would have.
final class SleevePens: Handwriting.Pens, @unchecked Sendable {
    static let shared = SleevePens(folder: GiftFaces.folder)

    /// What letters are drawn at; they're made bigger and smaller from there.
    static let drawn: CGFloat = 256

    private let fonts: [Handwriting.Face: CTFont]
    private let lock = NSLock()
    private struct Key: Hashable { var face: Handwriting.Face, text: String }
    private var measures: [Key: Handwriting.Measure] = [:]
    private var outlines: [Key: CGPath] = [:]
    private var known: [Character: Handwriting.Face?] = [:]
    var isWhole: Bool { fonts.count == 3 }

    init(folder: URL?) {
        var fonts: [Handwriting.Face: CTFont] = [:]
        for (face, name) in [(Handwriting.Face.pen, "V33Pen"), (.han, "V33PenHan"), (.hangul, "V33PenHangul")] {
            guard let url = folder?.appendingPathComponent(name + ".ttf"),
                  let one = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first else { continue }
            fonts[face] = CTFontCreateWithFontDescriptor(one, Self.drawn, nil)
        }
        self.fonts = fonts
    }

    private static func glyph(_ text: String, in font: CTFont) -> CGGlyph? {
        let units = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) ? glyphs.first : nil
    }

    func has(_ letter: Character) -> Handwriting.Face? {
        lock.withLock {
            if let found = known[letter] { return found }
            var found: Handwriting.Face?
            if letter.unicodeScalars.count == 1 {
                found = [Handwriting.Face.pen, .han, .hangul].first { face in fonts[face].map { Self.glyph(String(letter), in: $0) != nil } ?? false }
            }
            if found == nil, Handwriting.isSign(letter) { found = .picture }
            known[letter] = .some(found)
            return found
        }
    }

    func measure(_ face: Handwriting.Face, _ text: String) -> Handwriting.Measure {
        let key = Key(face: face, text: text)
        return lock.withLock {
            if let known = measures[key] { return known }
            if measures.count > 4000 { (measures, outlines) = ([:], [:]) }
            let made = make(face, text)
            measures[key] = made
            return made
        }
    }

    private func make(_ face: Handwriting.Face, _ text: String) -> Handwriting.Measure {
        let em = Double(Self.drawn), box: CGRect, wide: Double
        if let font = fonts[face], var glyph = Self.glyph(text, in: font) {
            var advance = CGSize.zero
            wide = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            box = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)
        } else {
            let line = Self.line(text, face)
            wide = CTLineGetTypographicBounds(line, nil, nil, nil)
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            box = ink.isNull || ink.isEmpty ? CGRect(x: 0, y: -0.12 * em, width: wide, height: 0.92 * em) : ink
        }
        return .init(wide: wide / em, left: box.minX / em, right: box.maxX / em, top: box.maxY / em, bottom: -box.minY / em)
    }

    /// Other alphabets, emoji: in the Mac's own font.
    static func line(_ text: String, _ face: Handwriting.Face) -> CTLine {
        let font = NSFont.systemFont(ofSize: drawn, weight: face == .plain ? .semibold : .regular)
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
    }

    /// A letter's outline, or those of a whole stretch; nil where it's a picture.
    func outline(_ face: Handwriting.Face, _ text: String) -> CGPath? {
        let key = Key(face: face, text: text)
        return lock.withLock {
            if let known = outlines[key] { return known }
            let made: CGPath?
            if let font = fonts[face], let glyph = Self.glyph(text, in: font) {
                made = CTFontCreatePathForGlyph(font, glyph, nil) ?? CGMutablePath()
            } else {
                made = Self.outline(of: Self.line(text, face))
            }
            if let made { outlines[key] = made }
            return made
        }
    }

    private static func outline(of line: CTLine) -> CGPath? {
        let path = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let found = attributes[kCTFontAttributeName] else { return nil }
            let font = found as! CTFont
            if CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) { return nil }
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard let one = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                path.addPath(one, transform: CGAffineTransform(translationX: place.x, y: place.y))
            }
        }
        return path
    }
}

/// The pictures a record's written on, and what makes its ink ink: they come
/// with the app (`scripts/gift-card.py` made them). Without them the card's a
/// plain brown and the ink's even.
enum GiftPictures {
    static let card = read("card.jpg"), paper = read("paper.jpg"), grain = read("grain.png"), dry = read("dry.png")

    private static func read(_ name: String) -> CGImage? {
        guard let url = GiftFaces.folder?.deletingLastPathComponent().appendingPathComponent("Gift/" + name),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // (Unpacked here and now, not when it's first on the screen.)
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

/// Words in ink: a picture as big as they are, and where it goes, in shares
/// of what they're written on.
struct Inked: @unchecked Sendable {
    let image: CGImage
    let place: CGRect
}

/// Inks what's written, once for each thing at each size, and keeps it.
final class SleeveInk: @unchecked Sendable {
    static let shared = SleeveInk()
    static let black = CGColor(srgbRed: 0.086, green: 0.075, blue: 0.078, alpha: 1)

    enum What: Hashable, Sendable {
        case sleeve(Handwriting.Words), mailer(to: String, from: String), spine(String, from: String, thick: Double)

        fileprivate func page(_ pens: SleevePens) -> Handwriting.Page {
            switch self {
            case .sleeve(let words): Handwriting.sleeve(words, pens)
            case .mailer(let to, let from): Handwriting.mailer(to: to, from: from, pens)
            case .spine(let title, let from, let thick): Handwriting.spine(title, from: from, thick: thick, pens)
            }
        }
    }
    struct Key: Hashable, Sendable {
        let what: What, side: Int
        init(_ what: What, pixels: CGFloat) { (self.what, side) = (what, SleeveInk.side(pixels)) }
    }
    private final class Kept { let inked: Inked?; init(_ inked: Inked?) { self.inked = inked } }
    private final class Name: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ other: Any?) -> Bool { (other as? Name)?.key == key }
    }
    private let kept = NSCache<Name, Kept>()
    private let lock = NSLock()
    private var made = 0
    /// How many have been inked (for the tests).
    var count: Int { lock.withLock { made } }

    init() { kept.totalCostLimit = 96 << 20 }

    /// The sizes they're inked at: a window being resized doesn't ask for a new one at each step.
    static func side(_ pixels: CGFloat) -> Int {
        [160, 240, 360, 540, 800, 1200, 1800].first { CGFloat($0) >= pixels * 0.94 } ?? 2400
    }

    /// If it's been inked.
    func found(_ key: Key) -> Inked?? { kept.object(forKey: Name(key)).map(\.inked) }

    /// It takes a moment (a big sleeve with a long note, a few frames): not on
    /// the main thread where something moves.
    func inked(_ key: Key) -> Inked? {
        if let found = found(key) { return found }
        let inked = Self.ink(key.what.page(SleevePens.shared), side: CGFloat(key.side))
        lock.withLock { made += 1 }
        kept.setObject(Kept(inked), forKey: Name(key), cost: inked.map { $0.image.bytesPerRow * $0.image.height } ?? 1)
        return inked
    }

    /// How much broader the ink is in places, and narrower in others.
    private static func rough(_ role: Handwriting.Role) -> Double {
        switch role {
        case .title: 0.0005
        case .to, .from: 0.00025
        case .note: 0
        }
    }

    /// Inks a page on something `side` pixels big. (The web page's sleeve.js does the same.)
    static func ink(_ page: Handwriting.Page, side: CGFloat) -> Inked? {
        guard let box = page.box else { return nil }
        let ink = CGRect(x: box.left * side, y: box.top * side, width: (box.right - box.left) * side, height: (box.bottom - box.top) * side)
        let frame = ink.insetBy(dx: -3 - side * 0.004, dy: -3 - side * 0.012).integral
        guard frame.width > 0, frame.height > 0, frame.width < 6000, frame.height < 6000,
              let context = CGContext(data: nil, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.setFillColor(black)
        context.setStrokeColor(black)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.interpolationQuality = .medium

        /// A picture in rows from the top left corner of what's written on.
        func lay(_ picture: CGImage, _ share: CGFloat, _ mode: CGBlendMode, _ strength: CGFloat = 1) {
            let tile = side * share
            context.saveGState()
            context.setBlendMode(mode)
            context.setAlpha(strength)
            context.draw(picture, in: CGRect(x: -frame.minX, y: frame.maxY - tile, width: tile, height: tile), byTiling: true)
            context.restoreGState()
        }
        func write(_ more: Double) {
            for unit in page.units where more <= 0 || rough(unit.role) > 0 {
                let em = CGFloat(unit.size) * side, scale = em / SleevePens.drawn
                context.saveGState()
                context.translateBy(x: CGFloat(unit.x) * side - frame.minX, y: frame.maxY - CGFloat(unit.y) * side)
                context.rotate(by: -CGFloat(unit.turn))
                context.concatenate(CGAffineTransform(a: CGFloat(unit.across), b: 0, c: CGFloat(unit.lean * unit.tall), d: CGFloat(unit.tall), tx: 0, ty: 0))
                context.translateBy(x: -CGFloat(unit.half) * em, y: 0)
                context.scaleBy(x: scale, y: scale)
                if let outline = SleevePens.shared.outline(unit.face, unit.text) {
                    let nib = unit.nib > 0 ? unit.nib + more * rough(unit.role) : 0
                    context.addPath(outline)
                    if nib > 0 { context.setLineWidth(2 * CGFloat(nib) * side / scale) }
                    context.drawPath(using: nib > 0 ? .fillStroke : .fill)
                } else {
                    context.textPosition = .zero
                    CTLineDraw(SleevePens.line(unit.text, unit.face), context)
                }
                context.restoreGState()
            }
        }
        if let grain = GiftPictures.grain {
            write(1) // only here and there as broad as this…
            lay(grain, 0.25, .destinationIn)
            write(-1) // …everywhere as this
            lay(grain, 0.35, .destinationOut, 0.035)
        } else {
            write(0)
        }
        if let dry = GiftPictures.dry, page.units.contains(where: { $0.role == .title }) {
            // The marker runs dry, the pen doesn't.
            let names = page.lines.first { $0.role != .title }, ends = CGFloat(names.map { $0.y - $0.size } ?? 1) * side
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: frame.maxY - ends, width: frame.width, height: ends))
            lay(dry, 1, .destinationOut)
            context.restoreGState()
        }
        guard let image = context.makeImage() else { return nil }
        return Inked(image: image, place: CGRect(x: frame.minX / side, y: frame.minY / side, width: frame.width / side, height: frame.height / side))
    }
}

extension EnvironmentValues {
    /// Drawn into a picture here and now: its ink can't come a moment later.
    @Entry var inksAtOnce = false
}

/// Ink where it was put, on something `side` big. What hasn't been inked yet
/// is, off the main thread: what was there stays until it's done, so nothing
/// blinks as it's typed, and the first of it comes up softly. (Its words are
/// said by what it's on.)
struct InkView: View {
    let key: SleeveInk.Key
    let side: CGFloat

    @Environment(\.inksAtOnce) private var atOnce
    @State private var last: Inked?
    @State private var isIn = false

    init(_ what: SleeveInk.What, side: CGFloat, pixels: CGFloat) { (key, self.side) = (.init(what, pixels: pixels), side) }

    var body: some View {
        let found = atOnce ? .some(SleeveInk.shared.inked(key)) : SleeveInk.shared.found(key)
        ZStack(alignment: .topLeading) {
            if let inked = found ?? last {
                Image(decorative: inked.image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: inked.place.width * side, height: inked.place.height * side)
                    .offset(x: inked.place.minX * side, y: inked.place.minY * side)
                    .opacity(0.95) // the card shows through a little
                    .opacity(isIn || found != nil ? 1 : 0)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .task(id: key) {
            guard !atOnce else { return }
            let key = key
            let inked = await Task.detached(priority: .userInitiated) { SleeveInk.shared.inked(key) }.value
            guard !Task.isCancelled else { return }
            last = inked
            if !isIn { withAnimation(.easeOut(duration: 0.15)) { isIn = true } }
        }
    }
}
