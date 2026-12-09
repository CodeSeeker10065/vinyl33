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

    static let duration = 0.85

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
            withAnimation(flight.crossfade ? .easeOut(duration: duration)
                          : .timingCurve(0.4, 0, 0.2, 1, duration: duration)) {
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

/// Where the cover is at `progress`: lifted off the sleeve (the first
/// 18%), then along an arc to the pill, shrinking to pill height and
/// turning edge-on so it lands as a spine.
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

    private static let lift = 0.18

    func body(content: Content) -> some View {
        let p = progress
        let start = CGPoint(x: from.midX, y: from.midY)
        let end = CGPoint(x: to.midX, y: to.midY)
        let startSize = max(min(from.width, from.height), 1)
        let endSize = to.height * 0.95

        if crossfade {
            return AnyView(content
                .scaleEffect(startSize / 100)
                .rotationEffect(.degrees(tilt))
                .opacity(1 - p)
                .position(start))
        }

        let lifted = min(p / Self.lift, 1)
        let t = max((p - Self.lift) / (1 - Self.lift), 0) // along the arc
        // The arc bows away from the straight line, up rather than down.
        let dx = end.x - start.x, dy = end.y - start.y
        let length = max(hypot(dx, dy), 1)
        var normal = CGPoint(x: dy / length, y: -dx / length)
        if normal.y > 0 { normal = CGPoint(x: -normal.x, y: -normal.y) }
        let control = CGPoint(x: (start.x + end.x) / 2 + normal.x * length * 0.35,
                              y: (start.y + end.y) / 2 + normal.y * length * 0.35)
        let u = 1 - t
        let point = CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                            y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
        // Shrinks fast once it's away (geometrically, so a big sleeve
        // doesn't lumber across the deck), then settles to pill height.
        let shrink = 1 - (1 - t) * (1 - t)
        let size = startSize * pow(endSize / startSize, shrink) * (1 + 0.06 * lifted * (1 - t))
        // Edge-on over the middle of the flight.
        let turn = min(max((t - 0.2) / 0.6, 0), 1)
        let eased = turn * turn * (3 - 2 * turn)
        return AnyView(content
            .scaleEffect(size / 100)
            .rotationEffect(.degrees(tilt * (1 - t)))
            .rotation3DEffect(.degrees(80 * eased), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .brightness(-0.25 * eased)
            .shadow(color: .black.opacity(0.55 * lifted * (1 - t * 0.7)),
                    radius: 18 * lifted * (1 - t), x: 0, y: 12 * lifted * (1 - t))
            // Slots into the pill.
            .opacity(t > 0.92 ? (1 - t) / 0.08 : 1)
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
