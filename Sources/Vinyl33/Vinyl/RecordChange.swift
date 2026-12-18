import AppKit

enum RecordDirection {
    case next, previous

    var step: Int { self == .next ? 1 : -1 }
}

/// What was actually on the platter at lift-off. The live player may move
/// on while the old sleeve is still in view.
struct DeckRecord {
    let title: String
    let artist: String
    let artwork: NSImage?
    let written: GiftFace?
    let like: PlayerState.LikeStatus

    @MainActor init(_ state: PlayerState) {
        title = state.title
        artist = state.artist
        artwork = state.artwork
        written = state.written
        like = state.hasTrack ? state.likeStatus : .unavailable
    }

    init(_ item: QueueItem, artwork: NSImage) {
        title = item.title
        artist = item.artist
        self.artwork = artwork
        written = nil
        like = .unavailable
    }
}

/// A single clock for the sleeve, record and arm. At each change of stacking
/// order the vinyl is just clear of the sleeve, so the edge never jumps.
struct RecordChangePose {
    var lift: CGFloat
    var tucked: CGFloat
    var exchange: CGFloat

    init(seconds t: TimeInterval) {
        func ease(_ start: Double, _ end: Double) -> Double {
            let u = min(max((t - start) / (end - start), 0), 1)
            return u * u * (3 - 2 * u)
        }
        lift = ease(0, 0.20) - ease(1.10, 1.40)
        tucked = ease(0.20, 0.50) - ease(0.80, 1.10)
        exchange = ease(0.50, 0.80)
    }
}

@MainActor @Observable
final class RecordChange {
    let direction: RecordDirection
    let start: Date
    let outgoing: DeckRecord
    let offset: CGFloat
    private let oldTrack: String
    private let oldCover: URL?
    private(set) var preview: DeckRecord?
    private(set) var exchangeStart: Date?
    private(set) var returning = false
    private var cancelled = false

    init(_ direction: RecordDirection, state: PlayerState, offset: CGFloat, now: Date = .now) {
        self.direction = direction
        start = now
        outgoing = DeckRecord(state)
        oldTrack = state.trackID
        oldCover = state.artworkURL
        self.offset = offset
    }

    func seconds(at now: Date) -> TimeInterval {
        guard let exchangeStart else { return min(now.timeIntervalSince(start), 0.5) }
        return 0.5 + now.timeIntervalSince(exchangeStart)
    }

    /// Cue as the vinyl lands when a cover is available, otherwise send
    /// the command early and wait with the old sleeve closed.
    func prepare(_ item: QueueItem?) async {
        let loader = Task {
            guard let item, !item.artwork.isEmpty,
                  let url = URL(string: PlayerController.upgradedArtworkURL(item.artwork)),
                  let image = await ArtworkLoader.shared.image(for: url), !Task.isCancelled else { return }
            offer(DeckRecord(item, artwork: image))
        }
        defer { loader.cancel() }
        for delay in [0.45, 1.05] {
            let remaining = delay - Date.now.timeIntervalSince(start)
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            if Task.isCancelled || preview == nil { break }
        }
    }

    func cancel() { cancelled = true }

    /// Only use a preview we can show before the exchange.
    func offer(_ record: DeckRecord, at now: Date = .now) {
        if now.timeIntervalSince(start) < 0.45, exchangeStart == nil { preview = record }
    }

    /// When there's no cover in advance, leave the old record closed until
    /// the player answers. At the end of the queue take it back out again.
    func advance(at now: Date, state: PlayerState) -> Bool {
        if cancelled { return true }
        let elapsed = now.timeIntervalSince(start)
        let changed = state.hasTrack && state.trackID != oldTrack
        let loaded = state.artworkURL == oldCover || state.artwork !== outgoing.artwork
        if exchangeStart == nil, elapsed >= 0.5 {
            guard preview != nil || (changed && loaded) || elapsed >= 2 else { return false }
            returning = !changed && preview == nil
            exchangeStart = now
        }
        if changed && loaded { preview = nil }
        return seconds(at: now) >= 1.40 && (preview == nil || elapsed >= 2.5)
    }

    func record(at now: Date, state: PlayerState) -> DeckRecord {
        if seconds(at: now) < 0.50 || exchangeStart == nil { return outgoing }
        return preview ?? DeckRecord(state)
    }
}
