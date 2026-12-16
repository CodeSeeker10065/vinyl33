import AppKit
import SwiftUI

/// The record store wall: a tight grid of covers whose columns drift
/// slowly, one up and the next down, with the song last spun large in the
/// middle. Laid out for about 1440×900 and scaled with the window.
struct WallLayout {
    let size: CGSize
    let scale: CGFloat
    let cell: CGFloat
    let pitch: CGFloat
    let columns: Int
    let rows: Int
    let left: CGFloat

    /// The sleeve in the middle (at 1440×900).
    static let centreSize: CGFloat = 340

    /// Points per second (at 1440×900), one per column, all 14–22.
    static let speeds: [Double] = [17, 14, 20, 15.5, 22, 18, 14.5, 19, 16, 21, 15, 20.5]

    init(size: CGSize) {
        self.size = size
        scale = min(max(min(size.width / 1440, size.height / 900), 0.55), 2)
        cell = 148 * scale
        pitch = cell + 10 * scale
        columns = max(Int(ceil(size.width / pitch)) + 1, 1)
        // One hidden tile beyond each edge, so new ones load out of sight.
        rows = Int(ceil(size.height / pitch)) + 3
        left = (size.width - CGFloat(columns) * pitch) / 2 + pitch / 2
    }

    static func speed(column: Int) -> Double { speeds[column % speeds.count] }

    /// Odd columns (1st, 3rd …) drift up, even ones down.
    static func driftsUp(column: Int) -> Bool { column % 2 == 0 }

    /// How far the column has scrolled (up is positive).
    func offset(column: Int, at t: Double) -> Double {
        let direction: Double = Self.driftsUp(column: column) ? 1 : -1
        let phase = Double((column * 61) % 97) * 1.7 * Double(scale)
        return direction * Self.speed(column: column) * Double(scale) * t + phase
    }

    struct Slot: Identifiable {
        /// Which tile of the endless column this is (stable as it moves).
        let id: Int
        let center: CGPoint
    }

    /// The column's tiles at time t. The column is endless: a tile leaving
    /// one edge comes back in at the other as the next one, at exactly the
    /// same spacing, so there is no seam.
    func slots(column: Int, at t: Double) -> [Slot] {
        let o = offset(column: column, at: t)
        let p = Double(pitch)
        let first = Int(floor(o / p))
        let frac = o - Double(first) * p
        let x = left + CGFloat(column) * pitch
        return (0..<rows).map { k in
            Slot(id: first + k, center: CGPoint(x: x, y: CGFloat(Double(k - 1) * p - frac + p / 2)))
        }
    }

    /// How many covers a wall needs: `rows` per column so a column never
    /// shows one twice, twice that so neighbouring columns never share
    /// one, `rows × columns` for every column its own (1440×900: 9, 18, 99).
    var coversForNoRepeatInAColumn: Int { rows }
    var coversForNoSharedNeighbours: Int { rows * 2 }
    var coversForAllDifferent: Int { rows * columns }

    /// The item on a tile. The covers are dealt into groups, one per
    /// column while there are enough to go round (`rows` each), and a
    /// column only ever shows its own group: columns drift at different
    /// speeds, so two columns cycling one shared list would sooner or later
    /// line the same cover up side by side. With 2+ groups neighbours never
    /// share a group; a group of at least `rows` never shows a cover twice
    /// in a column at once.
    func itemIndex(column: Int, tile: Int, count: Int) -> Int {
        Self.itemIndex(column: column, tile: tile, count: count, rows: rows, columns: columns)
    }

    static func groups(count: Int, rows: Int, columns: Int) -> Int {
        max(1, min(columns, count / max(rows, 1)))
    }

    static func itemIndex(column: Int, tile: Int, count: Int, rows: Int, columns: Int) -> Int {
        guard count > 0 else { return 0 }
        let groups = groups(count: count, rows: rows, columns: columns)
        let group = column % groups
        let size = (count - group + groups - 1) / groups    // items group, group+groups, …
        // Columns sharing a group start at different covers.
        let raw = tile + (column / groups) * 7
        let k = ((raw % size) + size) % size
        return group + k * groups
    }
}

struct AlbumWallView: View {
    let model: AlbumWallModel
    /// Offscreen renders: a fixed moment instead of the clock.
    var fixedTime: Double? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let deckBrown = Color(red: 0.08, green: 0.06, blue: 0.06)

    var body: some View {
        GeometryReader { geo in
            let layout = WallLayout(size: geo.size)
            ZStack {
                Self.deckBrown
                    .contentShape(Rectangle())
                    .onTapGesture { model.dismiss() }
                drift(layout)
                    .opacity(model.cueing == nil ? 0.62 : 0.38)
                    .animation(.easeInOut(duration: 0.8), value: model.cueing == nil)
                RadialGradient(colors: [.black.opacity(0.78), .black.opacity(0.35), .clear],
                               center: UnitPoint(x: 0.5, y: 0.46), startRadius: 60 * layout.scale,
                               endRadius: 520 * layout.scale)
                    .allowsHitTesting(false)
                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, .black.opacity(0.5)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
                centre(layout)
                hint(layout)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        // The pointer leaving the window is watched by the model (debounced,
        // from the real pointer position): SwiftUI hover reports a stale
        // position after a menu closes.
        .ignoresSafeArea()
    }

    @ViewBuilder private func drift(_ layout: WallLayout) -> some View {
        if let fixedTime {
            WallGrid(model: model, layout: layout, t: fixedTime)
        } else if reduceMotion {
            WallGrid(model: model, layout: layout, t: 0)
        } else {
            TimelineView(.animation) { context in
                WallGrid(model: model, layout: layout,
                         t: context.date.timeIntervalSince(model.shownAt))
            }
        }
    }

    @ViewBuilder private func centre(_ layout: WallLayout) -> some View {
        if let item = model.cueing ?? model.lastSpun {
            let size = WallLayout.centreSize * layout.scale
            let y = layout.size.height * 0.44
            ZStack {
                WallCover(artwork: item.artworkURL, size: size * 1.35, corner: 0, store: model.images)
                    .blur(radius: 70 * layout.scale)
                    .opacity(0.8)
                    .allowsHitTesting(false)
                    .position(x: layout.size.width / 2, y: y + 10 * layout.scale)
                WallCover(artwork: item.artworkURL, size: size, corner: 6, store: model.images)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.10), lineWidth: 1))
                    .rotationEffect(.degrees(-2))
                    .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
                    .onTapGesture { model.chooseLastSpun() }
                    .position(x: layout.size.width / 2, y: y)
                VStack(spacing: 6 * layout.scale) {
                    Text(item.title)
                        .font(.system(size: 22 * layout.scale, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    Text(item.subtitle)
                        .font(.system(size: 14 * layout.scale, design: .serif))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(model.cueing == nil ? "LAST SPUN" : (model.cueingSlow ? "CUEING IT UP…" : " "))
                        .font(.system(size: 10 * layout.scale, weight: .semibold, design: .monospaced))
                        .kerning(2)
                        .foregroundStyle(.white.opacity(0.35))
                        .padding(.top, 6 * layout.scale)
                }
                .lineLimit(1)
                .frame(maxWidth: size * 1.6)
                .allowsHitTesting(false)
                .position(x: layout.size.width / 2, y: y + size / 2 + 66 * layout.scale)
            }
            .id(item.id)
            .transition(.opacity)
        }
    }

    private func hint(_ layout: WallLayout) -> some View {
        Text("PICK A RECORD  ·  ANY KEY TO GO BACK")
            .font(.system(size: 10 * layout.scale, weight: .semibold, design: .monospaced))
            .kerning(2)
            .foregroundStyle(.white.opacity(model.cueing == nil ? 0.3 : 0))
            .allowsHitTesting(false)
            .position(x: layout.size.width / 2, y: layout.size.height - 30 * layout.scale)
    }
}

/// The drifting columns at one moment.
private struct WallGrid: View {
    let model: AlbumWallModel
    let layout: WallLayout
    let t: Double

    var body: some View {
        let items = model.items
        ZStack(alignment: .topLeading) {
            if !items.isEmpty {
                ForEach(0..<layout.columns, id: \.self) { column in
                    ForEach(layout.slots(column: column, at: t)) { slot in
                        let item = items[layout.itemIndex(column: column, tile: slot.id, count: items.count)]
                        WallTile(item: item, size: layout.cell, store: model.images,
                                 preview: model.previewHover == item.id && slot.id == 2) {
                            model.choose(item)
                        }
                        .position(slot.center)
                    }
                }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .allowsHitTesting(model.cueing == nil)
    }
}

/// A cover on the wall: lifts a little under the pointer and shows what
/// it is.
private struct WallTile: View {
    let item: WallItem
    let size: CGFloat
    let store: WallImageStore
    var preview = false
    let onTap: () -> Void

    @State private var pointerOn = false
    private var hovered: Bool { pointerOn || preview }

    var body: some View {
        WallCover(artwork: item.artworkURL, size: size, corner: 3, store: store)
            .overlay(alignment: .bottomLeading) {
                if hovered { caption.transition(.opacity) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .scaleEffect(hovered ? 1.03 : 1)
            .shadow(color: .black.opacity(hovered ? 0.5 : 0), radius: 10, y: 6)
            .animation(.easeInOut(duration: 0.4), value: hovered)
            .contentShape(Rectangle())
            .onHover { pointerOn = $0 }
            .onTapGesture(perform: onTap)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(.system(size: max(size * 0.085, 10), weight: .bold, design: .serif))
                .foregroundStyle(.white)
            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.system(size: max(size * 0.07, 9), design: .serif))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.top, 18)
        .padding(.bottom, 7)
        .frame(width: size, alignment: .leading)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom))
    }
}

/// A cover image, from the wall's store (loaded once), with a quiet
/// placeholder until it's in.
struct WallCover: View {
    let artwork: String
    let size: CGFloat
    var corner: CGFloat = 3
    let store: WallImageStore

    @State private var loaded: NSImage?

    var body: some View {
        let image = loaded ?? store.image(for: artwork)
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFill()
            } else {
                LinearGradient(colors: [Color(white: 0.16), Color(white: 0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.16))
                    .foregroundStyle(.white.opacity(0.18))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).stroke(.white.opacity(0.06), lineWidth: 1))
        .task(id: artwork) {
            guard loaded == nil, !artwork.isEmpty else { return }
            loaded = await store.load(artwork)
        }
    }
}
