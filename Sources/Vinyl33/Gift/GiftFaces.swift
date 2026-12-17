import AppKit
import SwiftUI

/// What a friend's record is printed with: black on orange, and two fonts.
enum GiftInk {
    static let orange = Color(red: 1, green: 0.49, blue: 0.149)
    static let black = Color(red: 0.043, green: 0.043, blue: 0.043)
    /// The parcel's tab: deeper than the orange it's on.
    static let red = Color(red: 0.769, green: 0.071, blue: 0.165)
    /// Small words on the dark.
    static let pale = Color.white.opacity(0.66)
}

/// The fonts of a friend's record: Archivo, whose letters come in any width,
/// and for the big Chinese words Noto Sans SC Black. (Small Chinese is in the
/// Mac's own font.) Both come with the app (`scripts/gift-fonts.py` cut them
/// down to what's used).
///
/// They're read from the app's own files, and neither installed nor looked
/// up by name: for a font that isn't there, `NSFont(name:)` may offer to
/// download it, and the app stands still meanwhile. If a file can't be read
/// the Mac's own font takes its place.
@MainActor
final class GiftFaces {
    static let shared = GiftFaces(folder: folder)

    static var folder: URL? {
        #if DEBUG
        // (The tests have no app around them.)
        if Bundle.main.bundleIdentifier != "com.tohjingwei.vinyl33" {
            return URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../Resources/Fonts").standardizedFileURL
        }
        #endif
        return Bundle.main.resourceURL?.appendingPathComponent("Fonts")
    }

    private let latin: CTFontDescriptor?
    private let chinese: CTFontDescriptor?
    /// Both are there.
    var isWhole: Bool { latin != nil && chinese != nil }

    init(folder: URL?) {
        func read(_ name: String) -> CTFontDescriptor? {
            guard let url = folder?.appendingPathComponent(name) else { return nil }
            return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
        }
        latin = read("V33Archivo.ttf")
        chinese = read("V33NotoSansSC-Black.ttf")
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
        guard let latin else {
            guard let chinese, isBig(size, weight) else { return own }
            let list = [chinese]
            let descriptor = CTFontDescriptorCreateCopyWithAttributes(own.fontDescriptor, [kCTFontCascadeListAttribute: list] as CFDictionary)
            return CTFontCreateWithFontDescriptor(descriptor, size, nil)
        }
        // What Archivo hasn't got: big Chinese from Noto, anything else from the Mac.
        var others: [CTFontDescriptor] = []
        if let chinese, isBig(size, weight) { others.append(chinese) }
        others.append(own.fontDescriptor)
        let design: [Int: CGFloat] = [Self.axis("wght"): weight, Self.axis("wdth"): width]
        let attributes: [CFString: Any] = [kCTFontVariationAttribute: design, kCTFontCascadeListAttribute: others]
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(latin, attributes as CFDictionary), size, nil)
    }

    /// Small, Chinese this heavy closes up: the Mac's own is clearer.
    private func isBig(_ size: CGFloat, _ weight: CGFloat) -> Bool { weight >= 800 && size >= 18 }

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

    /// One line at that size whatever's in it: its letters narrower when
    /// there's more, as far as they go.
    func narrowed(_ words: String, _ size: CGFloat, _ weight: CGFloat, fitting room: CGFloat) -> NSFont {
        func length(_ width: CGFloat) -> CGFloat { (words as NSString).size(withAttributes: [.font: font(size, weight, width: width)]).width }
        let normal = length(100)
        guard normal > room else { return font(size, weight) }
        let narrow = length(62), share = (room - narrow) / max(normal - narrow, 0.01)
        return font(size, weight, width: 62 + (38 * min(max(share, 0), 1)).rounded(.down))
    }

    /// The same for words that take as many lines as there's room for, with
    /// `spacing` more (or less) between them, in ems.
    func size(_ words: String, _ weight: CGFloat, fitting box: CGSize, upTo most: CGFloat, least: CGFloat = 6, spacing: CGFloat = 0) -> CGFloat {
        var size = most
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

/// A record pressed for a friend, as it looks: what was written on it, and
/// how many songs it has.
struct GiftFace: Equatable, Sendable {
    var card: GiftCard
    var songs: Int

    /// The big words: what it's called. One with no name says who it's from.
    var title: String { card.shelfTitle }
    var count: String { songs == 1 ? "1 song" : "\(songs) songs" }
    /// Along the top of its sleeve.
    var names: String {
        switch (card.from.isEmpty, card.to.isEmpty) {
        case (false, false): "\(card.from) for \(card.to)"
        case (false, true): "From \(card.from)"
        case (true, false): "For \(card.to)"
        case (true, true): "For you"
        }
    }
}

extension ShelfRecord {
    /// A friend's record as it looks; nil for any other.
    var face: GiftFace? { gift.map { GiftFace(card: $0, songs: songs.count) } }
}
