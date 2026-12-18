import CoreGraphics
import Foundation

/// The welcome tour's stops, in order: one real control each, then the
/// album wall.
enum TourStop: Int, CaseIterable, Sendable {
    case cover, like, lyrics, upNext, keep, shelf, looks, sizes, wall

    var title: String {
        switch self {
        case .cover: "Turn the sleeve over"
        case .like: "Like a song"
        case .lyrics: "Read the lyrics"
        case .upNext: "See what's coming"
        case .keep: "Keep a favourite"
        case .shelf: "Open your shelf"
        case .looks: "Your vinyl, your deck"
        case .sizes: "Pick your size"
        case .wall: "And one hidden thing"
        }
    }

    /// `Keys` between backticks are drawn as caps, **bold** is bold.
    var text: String {
        switch self {
        case .cover: "Click the cover to flip it. The back lists every song on the album, and you can click one to play it."
        case .like: "Rest the pointer on the cover and a heart appears. Click it, or press `⌘L`."
        case .lyrics: "**Lyrics** take the sleeve's place, and many follow the song line by line. Scroll to read ahead."
        case .upNext: "**Up next** opens a crate of records to flip through. SHUFFLE and REPEAT stand at the back."
        case .keep: "This puts the song that's playing on your own shelf. The arrow beside it can keep the whole album."
        case .shelf: "Everything you've kept stands here. Pull a record out to play it, or switch to your YouTube Music library."
        case .looks: "17 pressings, picked to match each cover. Choose the ones you like here, and click the turntable beside it for another deck."
        case .sizes: "A full deck, a mini player, a pill, or tucked into the notch. `⌘1` to `⌘4` switch too."
        case .wall: "Stop the music for a minute and your covers drift in like this. Press `⇧⌘W` to see it any time."
        }
    }

    /// The text as VoiceOver says it.
    var spoken: String {
        text.replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "⇧", with: "Shift ").replacingOccurrences(of: "⌘", with: "Command ")
    }

    /// Where its note would rather be.
    var side: TourNotePlace.Side {
        switch self {
        case .cover, .like: .right
        case .lyrics, .upNext, .keep, .shelf: .above
        case .looks, .sizes: .below
        case .wall: .right
        }
    }

    /// How far its note leans, in degrees: one way, then the other.
    var lean: Double { rawValue % 2 == 0 ? -0.8 : 0.7 }
}

/// Where the tour is once it's over (`MainMenu`): on its last note, and
/// on "Skip tour".
enum TourAgain {
    static let menu = "Vinyl 33⅓", item = "Welcome Tour"

    /// As it's drawn: the way there in bold, kept on one line.
    static var text: String {
        "See this tour again from the menu bar: **" + "\(menu) > \(item)".replacingOccurrences(of: " ", with: "\u{00A0}") + "**."
    }

    /// For the tooltip.
    static var plain: String { "See this tour again from the menu bar: \(menu) > \(item)." }
    /// For VoiceOver.
    static var spoken: String { "See this tour again from the menu bar: \(menu), \(item)." }
}

/// The shape of a lit control.
enum TourShape: Equatable, Sendable {
    case rounded(CGFloat)
    case capsule
    /// A circle round it (the heart).
    case around
}

/// A lit control, as it lies in the window (from its top left): where its
/// middle is, its size, its corners and how far it's turned.
struct TourSpot: Equatable, Sendable {
    var center: CGPoint
    var size: CGSize
    var corner: CGFloat
    /// Radians, clockwise.
    var tilt: CGFloat = 0

    init(center: CGPoint, size: CGSize, corner: CGFloat, tilt: CGFloat = 0) {
        (self.center, self.size, self.corner, self.tilt) = (center, size, corner, tilt)
    }

    /// From three of its corners in the window, however it's been turned
    /// on the way there. Nil when it has no size.
    init?(topLeft: CGPoint, topRight: CGPoint, bottomLeft: CGPoint, shape: TourShape) {
        let width = hypot(topRight.x - topLeft.x, topRight.y - topLeft.y)
        let height = hypot(bottomLeft.x - topLeft.x, bottomLeft.y - topLeft.y)
        guard width > 1, height > 1 else { return nil }
        center = CGPoint(x: (topRight.x + bottomLeft.x) / 2, y: (topRight.y + bottomLeft.y) / 2)
        tilt = atan2(topRight.y - topLeft.y, topRight.x - topLeft.x)
        switch shape {
        case .rounded(let radius): (size, corner) = (CGSize(width: width, height: height), radius)
        case .capsule: (size, corner) = (CGSize(width: width, height: height), min(width, height) / 2)
        case .around:
            let across = hypot(width, height)
            (size, corner, tilt) = (CGSize(width: across, height: across), across / 2, 0)
        }
    }

    /// The upright box round it.
    var box: CGRect {
        let (c, s) = (abs(cos(tilt)), abs(sin(tilt)))
        let w = size.width * c + size.height * s, h = size.width * s + size.height * c
        return CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
    }

    /// Inside it, or within `margin` of it.
    func contains(_ point: CGPoint, margin: CGFloat = 0) -> Bool {
        outline(grown: margin).contains(point)
    }

    /// Its outline `grown` points further out. Always the same pieces (four
    /// sides, four corners), so one can be animated into another.
    func outline(grown: CGFloat) -> CGPath {
        let path = CGMutablePath()
        add(to: path, grown: grown)
        return path
    }

    /// The band from `inner` to `outer` points outside its edge (the hole
    /// wound the other way: shadow paths have no even-odd rule).
    func band(from inner: CGFloat, to outer: CGFloat) -> CGPath {
        let path = CGMutablePath()
        add(to: path, grown: outer)
        add(to: path, grown: inner, reversed: true)
        return path
    }

    func add(to path: CGMutablePath, grown: CGFloat, reversed: Bool = false) {
        let w = max(size.width / 2 + grown, 0), h = max(size.height / 2 + grown, 0)
        let r = min(max(corner + grown, 0), w, h)
        let k = r * 0.5523 // a quarter circle's handles
        let turn = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt)
        // Mirrored, it runs the other way round.
        let m: CGFloat = reversed ? -1 : 1
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * m, y: y).applying(turn) }
        path.move(to: p(-w + r, -h))
        path.addLine(to: p(w - r, -h))
        path.addCurve(to: p(w, -h + r), control1: p(w - r + k, -h), control2: p(w, -h + r - k))
        path.addLine(to: p(w, h - r))
        path.addCurve(to: p(w - r, h), control1: p(w, h - r + k), control2: p(w - r + k, h))
        path.addLine(to: p(-w + r, h))
        path.addCurve(to: p(-w, h - r), control1: p(-w + r - k, h), control2: p(-w, h - r + k))
        path.addLine(to: p(-w, -h + r))
        path.addCurve(to: p(-w + r, -h), control1: p(-w, -h + r - k), control2: p(-w + r - k, -h))
        path.closeSubpath()
    }
}

/// Where a note goes: beside its control, clear of it and inside the window.
enum TourNotePlace {
    enum Side: Sendable { case right, left, above, below }

    static let gap: CGFloat = 34
    /// The least room between the control and the note (the light's in it).
    static let leastGap: CGFloat = 14
    /// The least room to the window's edge; the note leans a little.
    static let margin: CGFloat = 12
    /// Along the edge it would rather keep this much.
    static let easyMargin: CGFloat = 40

    /// The note's frame. The side asked for if it fits, else another one,
    /// a little closer if it must; failing all of them, the corner that
    /// covers least of the control.
    static func frame(of note: CGSize, beside box: CGRect, side: Side, in window: CGSize) -> CGRect {
        let order = [side] + [Side.right, .left, .above, .below].filter { $0 != side }
        let room = CGRect(origin: .zero, size: window).insetBy(dx: margin, dy: margin)
        for gap in [gap, (gap + leastGap) / 2, leastGap] {
            for side in order {
                let frame = beside(box, note, side, gap: gap, in: window)
                if room.contains(frame) { return frame }
            }
        }
        let corners = [(room.minX, room.minY), (room.maxX - note.width, room.minY),
                       (room.minX, room.maxY - note.height), (room.maxX - note.width, room.maxY - note.height)]
            .map { CGRect(origin: CGPoint(x: $0.0, y: $0.1), size: note) }
        func covered(_ frame: CGRect) -> CGFloat {
            let shared = frame.intersection(box)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return corners.min { covered($0) < covered($1) } ?? CGRect(origin: room.origin, size: note)
    }

    private static func beside(_ box: CGRect, _ note: CGSize, _ side: Side, gap: CGFloat, in window: CGSize) -> CGRect {
        /// Centred on the control, kept off the window's edges.
        func along(_ middle: CGFloat, _ length: CGFloat, _ all: CGFloat) -> CGFloat {
            let edge = min(easyMargin, max((all - length) / 2, 0))
            return min(max(middle - length / 2, edge), all - length - edge)
        }
        let origin = switch side {
        case .right: CGPoint(x: box.maxX + gap, y: along(box.midY, note.height, window.height))
        case .left: CGPoint(x: box.minX - gap - note.width, y: along(box.midY, note.height, window.height))
        case .above: CGPoint(x: along(box.midX, note.width, window.width), y: box.minY - gap - note.height)
        case .below: CGPoint(x: along(box.midX, note.width, window.width), y: box.maxY + gap)
        }
        return CGRect(origin: origin, size: note)
    }

    /// On the album wall: low on the right, clear of the sleeve in its middle.
    static func onWall(_ note: CGSize, in window: CGSize) -> CGRect {
        let wall = WallLayout(size: window)
        let sleeve = window.width / 2 + WallLayout.centreSize * wall.scale / 2
        let x = min(max(window.width * 0.664, sleeve + gap), window.width - note.width - margin * 2)
        let y = min(window.height * 0.628, window.height - note.height - margin * 2)
        return CGRect(origin: CGPoint(x: max(x, margin), y: max(y, margin)), size: note)
    }
}
