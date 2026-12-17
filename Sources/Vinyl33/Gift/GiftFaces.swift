import AppKit
import SwiftUI

/// What goes with a friend's record: orange for its label and what to press,
/// and one font. (What's written on it is in `SleevePens`.)
enum GiftInk {
    static let orange = Color(red: 1, green: 0.49, blue: 0.149)
    static let black = Color(red: 0.043, green: 0.043, blue: 0.043)
    /// The parcel's tab.
    static let red = Color(red: 0.769, green: 0.071, blue: 0.165)
    /// Small words on the dark.
    static let pale = Color.white.opacity(0.66)
}

/// The font of a friend's record: Archivo, for what's printed. It comes with
/// the app (`scripts/gift-fonts.py` cut it down to what's used); what it
/// hasn't got, Chinese say, is in the Mac's own font.
///
/// It's read from the app's own file, and neither installed nor looked
/// up by name: for a font that isn't there, `NSFont(name:)` may offer to
/// download it, and the app stands still meanwhile. If the file can't be read
/// the Mac's own font takes its place.
@MainActor
final class GiftFaces {
    static let shared = GiftFaces(folder: folder)

    nonisolated static var folder: URL? {
        #if DEBUG
        // (The tests have no app around them.)
        if Bundle.main.bundleIdentifier != "com.tohjingwei.vinyl33" {
            return URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../Resources/Fonts").standardizedFileURL
        }
        #endif
        return Bundle.main.resourceURL?.appendingPathComponent("Fonts")
    }

    private let latin: CTFontDescriptor?
    var isWhole: Bool { latin != nil }

    init(folder: URL?) {
        let url = folder?.appendingPathComponent("V33Archivo.ttf")
        latin = url.flatMap { (CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor])?.first }
    }

    private struct Key: Hashable { var size, weight, width: CGFloat }
    private var made: [Key: NSFont] = [:]

    /// `weight` from 500 to 900, `width` from 62 to 125 (%).
    func font(_ size: CGFloat, _ weight: CGFloat = 600, width: CGFloat = 100) -> NSFont {
        let key = Key(size: size, weight: weight, width: width)
        if let font = made[key] { return font }
        if made.count > 200 { made = [:] } // (a window being resized asks for every size)
        let font = make(size, weight, width)
        made[key] = font
        return font
    }

    private func make(_ size: CGFloat, _ weight: CGFloat, _ width: CGFloat) -> NSFont {
        let own = Self.system(size, weight, width)
        guard let latin else { return own }
        let design: [Int: CGFloat] = [Self.axis("wght"): weight, Self.axis("wdth"): width]
        let attributes: [CFString: Any] = [kCTFontVariationAttribute: design, kCTFontCascadeListAttribute: [own.fontDescriptor]]
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(latin, attributes as CFDictionary), size, nil)
    }

    private static func axis(_ name: String) -> Int { name.utf8.reduce(0) { $0 << 8 | Int($1) } }

    private static func system(_ size: CGFloat, _ weight: CGFloat, _ width: CGFloat) -> NSFont {
        let heavy: NSFont.Weight = weight >= 850 ? .black : weight >= 750 ? .heavy : weight >= 650 ? .bold : weight >= 550 ? .semibold : .medium
        let wide: NSFont.Width = width < 75 ? .compressed : width < 92 ? .condensed : width > 112 ? .expanded : .standard
        return .systemFont(ofSize: size, weight: heavy, width: wide)
    }

    // MARK: Making it fit

    /// The size to write one line at so it fits: smaller when there's more.
    func size(_ words: String, _ weight: CGFloat, fitting width: CGFloat, upTo most: CGFloat) -> CGFloat {
        let needed = (words as NSString).size(withAttributes: [.font: font(most, weight)]).width
        return needed > width ? most * width / needed : most
    }

    /// The same for words that take as many lines as there's room for, with
    /// `spacing` more (or less) between them, in ems. `whole`: small enough
    /// for its longest word to stay on one line.
    func size(_ words: String, _ weight: CGFloat, fitting box: CGSize, upTo most: CGFloat, least: CGFloat = 6, spacing: CGFloat = 0, whole: Bool = false) -> CGFloat {
        var size = most
        if whole {
            for word in words.split(separator: " ").map(String.init) where !Handwriting.isHan(word) {
                size = min(size, self.size(word, weight, fitting: box.width, upTo: most))
            }
        }
        while size > least {
            let font = font(size, weight)
            var needed = (words as NSString).boundingRect(
                with: CGSize(width: box.width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]).size
            let lines = (needed.height / (font.ascender - font.descender + font.leading)).rounded()
            needed.height += max(lines - 1, 0) * spacing * size
            if needed.height <= box.height, needed.width <= box.width + 0.5 { break }
            size = max(size - max(most / 48, 0.25), least)
        }
        return size
    }
}

extension Font {
    /// Of a friend's record (`GiftFaces`).
    @MainActor static func gift(_ size: CGFloat, _ weight: CGFloat = 600) -> Font { Font(GiftFaces.shared.font(size, weight)) }
}

/// A record pressed for a friend, as it looks: what was written on it, how
/// many songs it has, and which shade its card is.
struct GiftFace: Equatable, Sendable {
    var card: GiftCard
    var songs: Int
    var shade = 0

    /// What it's called. One with no name says who it's from.
    var title: String { card.shelfTitle }
    var count: String { songs == 1 ? "1 song" : "\(songs) songs" }
    var words: Handwriting.Words { .init(title: title, to: card.to, from: card.from, note: card.note) }

    /// What VoiceOver reads of it, in the order it's written.
    var spoken: String {
        let to = card.to.isEmpty ? "" : "for \(card.to)", from = card.from.isEmpty ? "" : "from \(card.from)"
        return [title, to, card.note, from, count].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension GiftFace {
    init(card: GiftCard, songs: [String]) {
        self.init(card: card, songs: songs.count, shade: Handwriting.shade(songs.first ?? ""))
    }
}

extension ShelfRecord {
    /// A friend's record as it looks; nil for any other.
    var face: GiftFace? { gift.map { GiftFace(card: $0, songs: songs.map { $0.videoId ?? "" }) } }
}
