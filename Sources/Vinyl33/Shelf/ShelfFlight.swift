import AppKit
import SwiftUI

// Putting a song on the shelf: a copy of its cover lifts off the deck's
// sleeve (or a crate sleeve), flies on an arc down to the Shelf pill,
// turning edge-on as it goes, and slots in as a spine; the pill thunks.

/// Where flights start and land, reported by the deck's sleeve, the crate
/// sleeves and the Shelf pill, resolved over the whole deck (stage and
/// bottom bar alike).
struct ShelfAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Report this view's frame as a flight end (`sleeve`, `pill`, `crate|<id>`).
    func shelfAnchor(_ key: String) -> some View {
        anchorPreference(key: ShelfAnchorKey.self, value: .bounds) { [key: $0] }
    }
}

@MainActor
@Observable
final class ShelfFlight {
    static let shared = ShelfFlight()

    struct Flight: Identifiable {
        let id = UUID()
        let record: ShelfRecord
        /// The anchor it lifts off from.
        let source: String
        let artwork: NSImage?
        /// Reduce Motion: fade in place instead of flying.
        let crossfade: Bool
        var progress: Double = 0
    }

    private(set) var flight: Flight?
    /// Bumped when a record lands in the pill / is taken off the shelf.
    private(set) var thunks = 0
    private(set) var dips = 0
    /// The shelf overlay is open: new records slide into place there instead.
    var shelfOpen = false
    /// Records in the air (not on the shelf yet): a second click waits.
    private var inFlight: Set<String> = []

    static let duration = 1.35

    /// The deck's toggle and the crate's menu: on the shelf, or off it.
    func toggle(_ record: ShelfRecord, from source: String, artwork: NSImage?) {
        let store = ShelfStore.shared
        guard !inFlight.contains(record.id) else { return }
        if let shelved = store.record(title: record.title, artist: record.artist,
                                      videoId: record.videoId) {
            withAnimation(.easeInOut(duration: 0.3)) { store.remove(shelved) }
            dips += 1
            return
        }
        if shelfOpen {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { store.add(record) }
            thunks += 1
            return
        }
        let flight = Flight(record: record, source: source, artwork: artwork,
                            crossfade: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        self.flight = flight
        inFlight.insert(record.id)
        let duration = flight.crossfade ? 0.35 : Self.duration
        Task { @MainActor in
            // One frame where it sits on the sleeve, then off it goes.
            try? await Task.sleep(for: .milliseconds(20))
            // Linear on purpose: the path eases each of its beats itself.
            withAnimation(flight.crossfade ? .easeOut(duration: duration)
                          : .linear(duration: duration)) {
                self.flight?.progress = 1
            }
            try? await Task.sleep(for: .seconds(duration))
            self.inFlight.remove(record.id)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.add(record) }
            self.thunks += 1
            if self.flight?.id == flight.id { self.flight = nil }
        }
    }

    /// Snapshot/debug hook: a flight held still at `progress`.
    func freeze(_ record: ShelfRecord, artwork: NSImage?, at progress: Double) {
        var flight = Flight(record: record, source: "sleeve", artwork: artwork, crossfade: false)
        flight.progress = min(max(progress, 0), 1)
        self.flight = flight
    }
}

// MARK: - The record in the air

/// Drawn over the whole deck (stage and bottom bar), never catching clicks.
struct ShelfFlightLayer: View {
    let anchors: [String: Anchor<CGRect>]
    private var model: ShelfFlight { ShelfFlight.shared }

    var body: some View {
        GeometryReader { proxy in
            if let flight = model.flight,
               let source = anchors[flight.source] ?? anchors["sleeve"],
               let target = anchors["pill"] {
                FlyingCover(flight: flight)
                    .modifier(FlightPath(progress: flight.progress, from: proxy[source],
                                         to: proxy[target], crossfade: flight.crossfade,
                                         // The deck's sleeve leans a little; crate sleeves don't.
                                         tilt: anchors[flight.source] == nil || flight.source == "sleeve"
                                             ? -3.5 : 0))
                    .id(flight.id)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct FlyingCover: View {
    let flight: ShelfFlight.Flight

    var body: some View {
        ZStack {
            if let artwork = flight.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(hue: flight.record.record.hue, saturation: 0.55, brightness: 0.62),
                                        Color(hue: flight.record.record.hue, saturation: 0.65, brightness: 0.30)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .frame(width: 100, height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.15), lineWidth: 1))
    }
}

/// Where the cover is at `progress`, in three overlapping beats so it
/// never stops dead between them: it lifts off the sleeve, glides over in
/// an arc to just above the Shelf pill (shrinking as it goes, still facing
/// you), then turns edge-on and drops down into the pill like a record
/// being filed.
private struct FlightPath: ViewModifier, @preconcurrency Animatable {
    var progress: Double
    let from: CGRect
    let to: CGRect
    let crossfade: Bool
    /// The source's own lean, straightened out on the way.
    let tilt: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// 0 before `start`, 1 after `end`, eased in between.
    private static func beat(_ p: Double, _ start: Double, _ end: Double) -> Double {
        let t = min(max((p - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }

    func body(content: Content) -> some View {
        let p = progress
        let start = CGPoint(x: from.midX, y: from.midY)
        let end = CGPoint(x: to.midX, y: to.midY)
        let startSize = max(min(from.width, from.height), 1)

        if crossfade {
            return AnyView(content
                .scaleEffect(startSize / 100)
                .rotationEffect(.degrees(tilt))
                .opacity(1 - p)
                .position(start))
        }

        let lift = Self.beat(p, 0, 0.2)
        let glide = Self.beat(p, 0.1, 0.78)
        let drop = Self.beat(p, 0.68, 1)

        // Hangs over the pill before it's filed, big enough to still see.
        let hoverSize = max(to.height * 2.2, 52)
        let endSize = to.height * 0.9
        let above = CGPoint(x: end.x, y: to.minY - hoverSize * 0.55)

        // The arc bows up and away from the straight line.
        let dx = above.x - start.x, dy = above.y - start.y
        let length = max(hypot(dx, dy), 1)
        var normal = CGPoint(x: dy / length, y: -dx / length)
        if normal.y > 0 { normal = CGPoint(x: -normal.x, y: -normal.y) }
        let control = CGPoint(x: (start.x + above.x) / 2 + normal.x * length * 0.28,
                              y: (start.y + above.y) / 2 + normal.y * length * 0.28)
        let u = 1 - glide
        var point = CGPoint(x: u * u * start.x + 2 * u * glide * control.x + glide * glide * above.x,
                            y: u * u * start.y + 2 * u * glide * control.y + glide * glide * above.y)
        point.y -= 18 * lift * (1 - glide)     // up off the sleeve
        point.y += (end.y - above.y) * drop    // down into the pill

        // Shrinks evenly (geometrically) over the glide, then to pill size.
        var size = startSize * pow(hoverSize / startSize, glide) * (1 + 0.05 * lift * (1 - glide))
        size *= pow(endSize / hoverSize, drop)

        let airborne = lift * (1 - drop)
        return AnyView(content
            .scaleEffect(size / 100)
            .rotationEffect(.degrees(tilt * (1 - glide)))
            .rotation3DEffect(.degrees(78 * drop), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .brightness(-0.3 * drop)
            .shadow(color: .black.opacity(0.5 * airborne),
                    radius: 16 * airborne * (1 - glide * 0.6), x: 0, y: 10 * airborne * (1 - glide * 0.6))
            // Slips into the pill.
            .opacity(drop > 0.75 ? (1 - drop) / 0.25 : 1)
            .position(point))
    }
}

// MARK: - The Shelf pill's thunk

/// The pill bumps (with a brief glow) when a record lands, and dips when
/// one is taken off.
struct ShelfPillThunk: ViewModifier {
    @State private var bump = false
    @State private var dip = false
    private var model: ShelfFlight { ShelfFlight.shared }

    func body(content: Content) -> some View {
        content
            .scaleEffect(bump ? 1.12 : dip ? 0.92 : 1)
            .shadow(color: .white.opacity(bump ? 0.55 : 0), radius: bump ? 10 : 0)
            .opacity(dip ? 0.7 : 1)
            .onChange(of: model.thunks) { pulse($bump, spring: .spring(response: 0.16, dampingFraction: 0.45)) }
            .onChange(of: model.dips) { pulse($dip, spring: .easeOut(duration: 0.15)) }
    }

    private func pulse(_ flag: Binding<Bool>, spring: Animation) {
        withAnimation(spring) { flag.wrappedValue = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(170))
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { flag.wrappedValue = false }
        }
    }
}

// MARK: - Bottom bar: the Shelf pill and ＋

/// The Shelf pill (styled like the bar's other pills; its label goes when
/// the bar is short of room) and, with a song on, the ＋ to put it on.
struct ShelfControls: View {
    let state: PlayerState
    @Binding var showShelf: Bool

    var body: some View {
        HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                pill(labeled: true)
                pill(labeled: false)
            }
            .help(showShelf ? "Put the shelf away" : "Your shelf: the songs you've kept")
            .shelfAnchor("pill") // where records fly to
            .modifier(ShelfPillThunk())
            if state.hasTrack {
                ShelfToggle(state: state)
            }
        }
    }

    private func pill(labeled: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.3)) { showShelf.toggle() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 10, weight: .bold))
                if labeled {
                    Text("Shelf")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .foregroundStyle(showShelf ? .black : .white.opacity(0.8))
            .padding(.horizontal, labeled ? 11 : 9)
            .frame(height: 28)
            .background(Capsule().fill(showShelf ? .white.opacity(0.85) : .white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

// MARK: - Putting the playing song on the shelf

/// Bottom bar, after the Shelf pill: ＋ when the song isn't on the shelf,
/// ✓ (filled) when it is. Icon-only to fit the bar at its narrowest.
struct ShelfToggle: View {
    let state: PlayerState
    private var store: ShelfStore { ShelfStore.shared }

    var body: some View {
        let shelved = store.record(title: state.title, artist: state.artist, videoId: state.videoId)
        let on = shelved != nil
        Button {
            ShelfFlight.shared.toggle(ShelfRecord(title: state.title, artist: state.artist,
                                                  videoId: state.videoId,
                                                  artworkURL: state.artworkURL?.absoluteString ?? "",
                                                  addedAt: .now),
                                      from: "sleeve", artwork: state.artwork)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: on ? "checkmark" : "plus")
                    .font(.system(size: 9, weight: .heavy))
                Image(systemName: "books.vertical")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(on ? .black : .white.opacity(0.8))
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Capsule().fill(on ? .white.opacity(0.85) : .white.opacity(0.08)))
            .animation(.easeInOut(duration: 0.2), value: on)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(on ? "On your shelf — click to take it off" : "Put this song on your shelf")
        // Saved before its video was known: fill it in once it is.
        .onChange(of: state.videoId) { _, videoId in
            if let videoId, let shelved, shelved.videoId == nil {
                store.setVideoId(videoId, for: shelved)
            }
        }
    }
}

/// Right-click a crate sleeve: put that song on the shelf (or take it off).
struct ShelfCrateMenuItem: View {
    let entry: HistoryEntry
    let artwork: NSImage?
    private var store: ShelfStore { ShelfStore.shared }

    var body: some View {
        let on = store.record(title: entry.title, artist: entry.artist, videoId: entry.videoId) != nil
        Button(on ? "Take off Shelf" : "Put on Shelf") {
            ShelfFlight.shared.toggle(ShelfRecord(title: entry.title, artist: entry.artist,
                                                  videoId: entry.videoId,
                                                  artworkURL: entry.artworkURL, addedAt: .now),
                                      from: "crate|" + entry.id, artwork: artwork)
        }
    }
}
