import AppKit
import CoreGraphics
import Observation
import SwiftUI

/// Where the wall's covers come from.
struct AlbumWallSources {
    /// YouTube Music's Home suggestions; nil when they couldn't be had.
    var home: @MainActor () async -> [WallItem]?
    /// The synced library's albums (the fallback).
    var library: @MainActor () -> [ShelfRecord]
    /// Recently played, newest first.
    var recents: @MainActor () -> [HistoryEntry]
}

/// The covers loaded while the wall is up (so tiles that scroll back in
/// never wait, whatever the shared cache has dropped). Emptied on hide.
@MainActor
final class WallImageStore {
    private(set) var images: [String: NSImage] = [:]

    func image(for artwork: String) -> NSImage? {
        images[artwork] ?? ArtworkLoader.shared.cachedImage(forArtwork: artwork)
    }

    func load(_ artwork: String) async -> NSImage? {
        if let image = image(for: artwork) { images[artwork] = image; return image }
        guard let url = URL(string: PlayerController.upgradedArtworkURL(artwork)),
              let image = await ArtworkLoader.shared.image(for: url, keep: false) else { return nil }
        images[artwork] = image
        return image
    }

    func put(_ image: NSImage, for artwork: String) { images[artwork] = image }
    func clear() { images.removeAll() }
}

/// The album wall that comes up when nothing has played for a while: when
/// it shows, what's on it, and what a click does.
@MainActor
@Observable
final class AlbumWallModel {
    private(set) var isShown = false
    private(set) var items: [WallItem] = []
    /// The centre sleeve: the song last spun.
    private(set) var lastSpun: WallItem?
    /// The record a click is starting (it takes the centre meanwhile).
    private(set) var cueing: WallItem?
    /// Starting takes a moment: say so.
    private(set) var cueingSlow = false
    /// Bumped when the deck should come back behind the wall.
    private(set) var deckRequests = 0
    /// The drift is timed from here.
    private(set) var shownAt = Date.now

    @ObservationIgnored let images = WallImageStore()
    /// Offscreen renders only: draw this cover as if the pointer were on it.
    @ObservationIgnored var previewHover: String?
    @ObservationIgnored private let state: PlayerState
    @ObservationIgnored private let sources: AlbumWallSources
    @ObservationIgnored var playItem: (WallItem) -> Void = { _ in }
    @ObservationIgnored var resume: (HistoryEntry?) -> Void = { _ in }
    /// Full window shown (not mini, pill or notch; not hidden).
    @ObservationIgnored var isFullWindow: () -> Bool = { false }
    /// Something else has the window (What's New): the wall stays away.
    @ObservationIgnored var isBlocked: () -> Bool = { false }
    /// Only by hand for now, not by itself (What's New is set aside).
    @ObservationIgnored var isHeldBack: () -> Bool = { false }
    /// The wall has faded out, or couldn't come up when asked for.
    @ObservationIgnored var onGone: () -> Void = {}
    /// The welcome tour is showing it: keys and the pointer are the tour's.
    @ObservationIgnored var isGuided: () -> Bool = { false }
    @ObservationIgnored var inputIdle: () -> TimeInterval = { AlbumWallModel.systemInputIdle() }
    /// The pointer is over the window (title bar included).
    @ObservationIgnored var pointerInWindow: () -> Bool = { true }
    /// A menu is open or the window is resizing: the pointer being outside
    /// doesn't count as leaving.
    @ObservationIgnored var pointerLeaveSuspended: () -> Bool = { false }
    /// Tests drive checkPointer(now:) themselves.
    @ObservationIgnored var watchesPointer = true
    @ObservationIgnored private var pointerTimer: Timer?
    /// Leaving only counts once the pointer has been over the wall (it's in
    /// the menu bar when Show Album Wall is chosen).
    @ObservationIgnored private(set) var pointerSeenInside = false
    @ObservationIgnored private var pointerAwaySince: Date?
    @ObservationIgnored private(set) var cache = WallSuggestionCache()
    @ObservationIgnored private var lastFailedFetch: Date?
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var showTask: Task<Void, Never>?
    @ObservationIgnored private var cueTask: Task<Void, Never>?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var keyMonitor: Any?
    /// Brought up by hand (View → Show Album Wall), music playing or not.
    @ObservationIgnored private(set) var forced = false
    @ObservationIgnored private var hiddenAt = Date.distantPast
    @ObservationIgnored private var isFading = false
    /// Counts the times it was asked for by hand; nil: not on its way up.
    @ObservationIgnored private var asked: Int?
    @ObservationIgnored private var asks = 0

    /// Up, on its way up by hand, or still fading out.
    var isUp: Bool { isShown || isFading || asked != nil }

    static let fadeIn: TimeInterval = 1.8
    static let fadeOut: TimeInterval = 1.5
    /// The pointer must stay out of the window this long to close the wall.
    static let leaveDelay: TimeInterval = 1.0

    init(state: PlayerState, sources: AlbumWallSources) {
        self.state = state
        self.sources = sources
    }

    /// Checks every few seconds whether the wall should come up.
    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func evaluate(now: Date = .now) {
        // Once up, the wall stays until it's sent away (a key, a click
        // between covers, ⇧⌘W, the pointer leaving, a small window mode, a
        // record picked): the idle and playback rules aren't asked again.
        guard !isShown else { return }
        if AlbumWallIdle.shouldPrefetch(isPlaying: state.isPlaying, pausedSince: state.pausedSince, now: now) {
            refreshIfStale(now: now)
        }
        guard showTask == nil, shouldShow(now: now) else { return }
        showTask = Task { [weak self] in
            await self?.prepareAndShow()
            self?.showTask = nil
        }
    }

    private func shouldShow(now: Date) -> Bool {
        !isBlocked() && !isHeldBack() && AlbumWallIdle.shouldShow(fullWindow: isFullWindow(), isPlaying: state.isPlaying,
                                 pausedSince: state.pausedSince, inputIdle: inputIdle(), now: now)
    }

    /// Brings the wall up right away, idle or not, even while music plays
    /// (View → Show Album Wall, for trying it out). Closes as usual.
    func forceShow() {
        // Chosen again while up: close it.
        if isShown { dismiss(); return }
        // ⇧⌘W again: the key monitor has just closed it; don't reopen.
        guard Date.now.timeIntervalSince(hiddenAt) > 0.5 else { return }
        bringUp()
    }

    /// On its way up by hand, whatever is playing.
    func bringUp() {
        guard !isShown else { return }
        showTask?.cancel()
        asks += 1
        let ask = asks
        asked = ask
        showTask = Task { [weak self] in
            await self?.prepareAndShow(forced: true)
            self?.showTask = nil
            // (Asked for again meanwhile: that one's still on its way.)
            guard let self, self.asked == ask else { return }
            self.asked = nil
            if !self.isShown { self.onGone() }
        }
    }

    /// Suggestions asked for ahead, if there are none to hand; back once
    /// they're in (or couldn't be had).
    func prefetch() async {
        refreshIfStale(now: .now)
        await fetchTask?.value
    }

    /// Covers enough for a wall this size with no record beside itself.
    /// Nil: too few so far, with suggestions still on their way.
    func canFill(_ size: CGSize) -> Bool? {
        let recents = sources.recents()
        let covers = AlbumWallContent.merge(home: cache.items.isEmpty ? nil : cache.items, library: sources.library(),
                                            recents: recents, excluding: centreItem(recents: recents)).count
        if covers >= WallLayout(size: size).coversForNoSharedNeighbours { return true }
        return fetchTask == nil ? false : nil
    }

    private func prepareAndShow(forced: Bool = false) async {
        refreshIfStale(now: .now)
        // Suggestions are usually in already (fetched ahead). The window may
        // still be coming back to full size when forced.
        for _ in 0..<24 where fetchTask != nil || (forced && !isFullWindow()) {
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard !Task.isCancelled, !isShown else { return }
        if forced {
            guard isFullWindow(), !isBlocked() else { return }
        } else {
            guard shouldShow(now: .now) else { return }
        }
        let home = cache.items.isEmpty ? nil : cache.items
        let recents = sources.recents()
        let centre = centreItem(recents: recents)
        let list = AlbumWallContent.merge(home: home, library: sources.library(), recents: recents, excluding: centre)
        guard !list.isEmpty || centre != nil else { return }
        stage(items: list, lastSpun: centre)
        self.forced = forced
        show()
    }

    /// The song still loaded (paused), else the newest recently played.
    private func centreItem(recents: [HistoryEntry]) -> WallItem? {
        if state.hasTrack {
            return WallItem(kind: .song, title: state.title, subtitle: state.artist,
                            artworkURL: state.artworkURL?.absoluteString ?? recents.first?.artworkURL ?? "",
                            videoId: state.videoId)
        }
        return recents.first.map {
            WallItem(kind: .song, title: $0.title, subtitle: $0.artist, artworkURL: $0.artworkURL, videoId: $0.videoId)
        }
    }

    /// Fills the wall without showing it (also for offscreen renders).
    func stage(items: [WallItem], lastSpun: WallItem?) {
        self.items = items
        self.lastSpun = lastSpun
    }

    func show() {
        cueing = nil
        cueingSlow = false
        shownAt = .now
        pointerSeenInside = false
        pointerAwaySince = nil
        isFading = false
        withAnimation(.easeInOut(duration: Self.fadeIn)) { isShown = true }
        installKeyMonitor()
        startPointerWatch()
    }

    /// On its way up by hand.
    var isComing: Bool { asked != nil && !isShown }

    /// Sent away, or called off when it's still on its way up by hand.
    func sendAway() {
        guard isComing else { dismiss(); return }
        showTask?.cancel()
        showTask = nil
        asked = nil
    }

    /// Back to what was there, playing nothing.
    func dismiss() {
        guard isShown, cueing == nil else { return }
        hide()
    }

    private func hide() {
        forced = false
        let hidden = Date.now
        hiddenAt = hidden
        isFading = true
        removeKeyMonitor()
        pointerTimer?.invalidate()
        pointerTimer = nil
        pointerSeenInside = false
        pointerAwaySince = nil
        cueTask?.cancel()
        cueTask = nil
        withAnimation(.easeInOut(duration: Self.fadeOut)) { isShown = false }
        Task { [weak self] in
            // Keep the covers through the fade, then let them go.
            try? await Task.sleep(for: .seconds(Self.fadeOut))
            guard let self, !self.isShown, self.hiddenAt == hidden else { return }
            self.isFading = false
            self.onGone()
            try? await Task.sleep(for: .seconds(0.2))
            guard !self.isShown else { return }
            self.cueing = nil
            self.cueingSlow = false
            self.images.clear()
        }
    }

    // MARK: Clicks

    func choose(_ item: WallItem) {
        guard isShown, cueing == nil else { return }
        cue(item) { $0.playItem(item) }
    }

    func chooseLastSpun() {
        guard isShown, cueing == nil, let lastSpun else { return }
        // Forced up over the song that's playing: it's already spinning.
        if state.isPlaying, lastSpun.videoId == nil || lastSpun.videoId == state.videoId {
            deckRequests += 1
            hide()
            return
        }
        let last = sources.recents().first
        cue(lastSpun) { $0.resume(last) }
    }

    /// The record takes the centre and the deck comes back behind the
    /// wall; once it plays (or after a while regardless) the wall fades.
    private func cue(_ item: WallItem, start: (AlbumWallModel) -> Void) {
        withAnimation(.easeInOut(duration: 0.8)) { cueing = item }
        deckRequests += 1
        // Forced up while playing: wait for the new song, not the old one.
        let before = state.isPlaying ? state.videoId : nil
        start(self)
        cueTask = Task { [weak self] in
            let begun = Date.now
            while let self, !Task.isCancelled {
                let id = self.state.videoId
                if self.state.isPlaying, before == nil || (id != nil && id != before) { break }
                let waited = Date.now.timeIntervalSince(begun)
                if waited > 10 { break }
                if waited > 0.6, !self.cueingSlow {
                    withAnimation(.easeInOut(duration: 0.8)) { self.cueingSlow = true }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let self, !Task.isCancelled else { return }
            self.hide()
        }
    }

    // MARK: Suggestions

    private func refreshIfStale(now: Date) {
        guard fetchTask == nil, cache.isStale(at: now) else { return }
        if let failed = lastFailedFetch, now.timeIntervalSince(failed) < 5 * 60 { return }
        fetchTask = Task { [weak self] in
            guard let self else { return }
            let fetched = await self.sources.home()
            if let fetched, !fetched.isEmpty {
                self.cache = WallSuggestionCache(items: fetched, fetchedAt: .now)
                self.lastFailedFetch = nil
            } else {
                self.lastFailedFetch = .now
            }
            self.fetchTask = nil
        }
    }

    // MARK: Input

    /// What the wall does with an event while it's up.
    enum InputReaction: Equatable {
        /// Not the wall's business.
        case pass
        /// Close the wall; the event goes on (⌘ shortcuts: ⌘Q mustn't need
        /// pressing twice).
        case dismissAndPass
        /// Close the wall and drop the event (it mustn't also pause or skip).
        case dismissAndSwallow
        /// Drop it, nothing else (scrolling: a trackpad touch mustn't close
        /// the wall, nor scroll what's under it).
        case swallow
    }

    nonisolated static func reaction(to type: NSEvent.EventType, isRepeat: Bool,
                                     modifiers: NSEvent.ModifierFlags) -> InputReaction {
        switch type {
        case .keyDown:
            // A key still held from before the wall came up (⇧⌘W repeating).
            if isRepeat { return .swallow }
            return modifiers.contains(.command) ? .dismissAndPass : .dismissAndSwallow
        case .scrollWheel:
            return .swallow
        default:
            return .pass
        }
    }

    /// Any key takes the wall away; scrolling does nothing.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            // Local monitors run on the main thread; only the verdict
            // crosses the isolation boundary (NSEvent isn't Sendable).
            let reaction = AlbumWallModel.reaction(to: event.type, isRepeat: event.type == .keyDown && event.isARepeat,
                                                   modifiers: event.modifierFlags)
            let shown = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.isShown, !self.isGuided() else { return false }
                if reaction == .dismissAndPass || reaction == .dismissAndSwallow { self.dismiss() }
                return true
            }
            guard shown else { return event }
            return reaction == .pass || reaction == .dismissAndPass ? event : nil
        }
    }

    // MARK: Pointer

    private func startPointerWatch() {
        guard watchesPointer, pointerTimer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
    }

    /// The pointer having left the window for a second closes the wall
    /// (not while a menu is open or the window is resizing, and only once
    /// it has been over the wall); a small window mode closes it at once.
    func checkPointer(now: Date = .now) {
        guard isShown else { return }
        if !isFullWindow() { hide(); return }
        if isGuided() { pointerAwaySince = nil; return }
        if pointerLeaveSuspended() {
            // Count again from scratch once the menu or the resize is over.
            pointerSeenInside = false
            pointerAwaySince = nil
            return
        }
        if pointerInWindow() {
            pointerSeenInside = true
            pointerAwaySince = nil
            return
        }
        guard pointerSeenInside else { return }
        guard let since = pointerAwaySince else { pointerAwaySince = now; return }
        if now.timeIntervalSince(since) >= Self.leaveDelay { dismiss() }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Seconds since the last mouse or keyboard input anywhere (no
    /// permission needed).
    nonisolated static func systemInputIdle() -> TimeInterval {
        if let any = CGEventType(rawValue: ~0) {
            return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
        }
        let types: [CGEventType] = [.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown,
                                    .otherMouseDown, .scrollWheel, .leftMouseDragged, .flagsChanged]
        return types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? 0
    }
}
