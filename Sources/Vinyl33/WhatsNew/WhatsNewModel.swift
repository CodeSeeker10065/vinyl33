import AppKit
import Observation
import SwiftUI

/// The What's New crate: when it opens (by itself once, after the version
/// goes up; from the menu any time), which record is open, and how it
/// comes and goes. "Show me" only sets it aside: once the feature it opened
/// is closed it slides back in, on the next record not looked at yet.
@MainActor
@Observable
final class WhatsNewModel {
    private(set) var isShown = false
    /// On its way out (it's gone once `isShown` turns false).
    private(set) var isLeaving = false
    /// Leaving for this feature ("Show me"), not just closed.
    private(set) var leavingFor: WhatsNewAction?
    private(set) var features: [WhatsNewFeature] = []
    /// The open record.
    private(set) var index = 0

    /// "Show me", once the crate is out of the way. `id` tells two presses
    /// of the same one apart.
    struct Request: Equatable {
        let id: Int
        let action: WhatsNewAction
    }

    private(set) var request: Request?

    /// Set aside by "Show me": what it comes back with, and on which record.
    struct Aside: Equatable {
        let features: [WhatsNewFeature]
        let index: Int
    }

    @ObservationIgnored private(set) var aside: Aside?
    var isAside: Bool { aside != nil }
    /// This time it came back from being set aside.
    @ObservationIgnored private(set) var cameBack = false
    /// The records that have been the open one.
    @ObservationIgnored private var looked: Set<String> = []

    /// What's open on the deck, as its view tells it.
    struct OnDeck: Equatable {
        var upNext = false
        var shelf = false
        /// The vinyl looks' picker.
        var looks = false
        /// A record from Up next on its way onto the turntable.
        var landing = false
        /// What's in an update, on the Update pill's slip.
        var slip = false
    }

    @ObservationIgnored private(set) var onDeck = OnDeck()
    /// The deck is the face showing (not YouTube Music).
    @ObservationIgnored private var isDeckUp = false

    // How far each thing has come in (0 = not yet, 1 = there). `arrive` and
    // `leave` run evenly; the crate's slide eases them (`CrateSlide`).
    private(set) var scrim = 0.0
    private(set) var arrive = 0.0
    private(set) var leave = 0.0
    private(set) var text = 0.0
    private(set) var hint = 0.0
    /// When the ring round the version starts being drawn; nil: not yet.
    private(set) var ringStart: Date?
    /// The ring's done (nothing left to animate).
    private(set) var ringDrawn = false
    private(set) var reduceMotion = false

    /// Offscreen renders: everything held at one moment.
    struct Still {
        var arrive = 1.0
        var text = 1.0
        /// Seconds into drawing the ring.
        var ring = 10.0
        /// Part-way from one record to another.
        var flip: (from: Int, to: Int, t: Double)?
    }

    private(set) var still: Still?

    enum Pace {
        /// The window's up this long before the crate comes in by itself.
        static let launch = 1.2
        static let scrim = 0.9
        static let slideDelay = 0.25
        static let slide = 1.9
        static let textDelay = 1.5
        static let text = 0.8
        static let hintDelay = 2.3
        static let hint = 0.7
        /// The pen starts once the crate has settled.
        static let ringDelay = 2.35
        static let flip = 0.9
        static let leave = 1.2
        static let leaveFade = 0.8
        /// Set aside: the deck has had nothing on it this long before the
        /// crate comes back.
        static let settle = 0.6
        /// Reduce Motion: every one of these is a plain fade.
        static let fade = 0.4
    }

    @ObservationIgnored let version: String
    @ObservationIgnored private let notes: WhatsNewNotes
    @ObservationIgnored private let memory: WhatsNewMemory
    @ObservationIgnored private let folder: URL?
    /// The full player is on screen (not mini, pill or notch; not hidden).
    @ObservationIgnored var isFullWindow: () -> Bool = { false }
    /// Sends away what's over the deck (the album wall); false: not yet.
    @ObservationIgnored var clearStage: () -> Bool = { true }
    /// The album wall is up, on its way up or still fading.
    @ObservationIgnored var isWallUp: () -> Bool = { false }
    /// A dialog has the window.
    @ObservationIgnored var isInterrupted: () -> Bool = { false }
    /// Waiting for the full player, to open by itself.
    @ObservationIgnored private(set) var pending: [WhatsNewFeature]?
    @ObservationIgnored private var launched = false
    @ObservationIgnored private(set) var pictures: [String: NSImage] = [:]
    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var ringTask: Task<Void, Never>?
    @ObservationIgnored private var leaveTask: Task<Void, Never>?
    @ObservationIgnored private var backTask: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?

    init(version: String = UpdateChecker.currentVersion, notes: WhatsNewNotes = .bundled(),
         memory: WhatsNewMemory = WhatsNewMemory(), folder: URL? = WhatsNewNotes.folder) {
        self.version = version
        self.notes = notes
        self.memory = memory
        self.folder = folder
    }

    var open: WhatsNewFeature? { features.indices.contains(index) ? features[index] : nil }

    // MARK: Opening

    /// At launch: opens by itself if the version went up, once the full
    /// player has been on screen for a moment.
    func start(usedBefore: Bool) {
        switch notes.atLaunch(seen: memory.seen, current: version, usedBefore: usedBefore) {
        case .nothing: break
        case .markSeen: memory.markSeen(version)
        case .show(let features):
            pending = features
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Pace.launch))
                self?.launched = true
                self?.fullPlayerShown()
            }
        }
    }

    /// The full player came (back) on screen: a crate still waiting opens,
    /// one set aside may come back.
    func fullPlayerShown() {
        if launched, let pending, openTask == nil, !isShown, isFullWindow() { bring(pending) }
        comeBackIfClear()
    }

    /// Vinyl 33⅓ ▸ What's New.
    func reopen() {
        guard !isShown else { return }
        openTask?.cancel()
        stopComingBack()
        // Set aside: back at once, where it would have come back.
        if let aside {
            bring(aside.features, at: aside.index, back: true)
        } else {
            bring(pending ?? notes.featuresToReopen(current: version, updatedFrom: memory.updatedFrom))
        }
    }

    var canReopen: Bool {
        pending != nil || !notes.featuresToReopen(current: version, updatedFrom: memory.updatedFrom).isEmpty
    }

    /// Not here yet, but on its way: just launched into a new version, or
    /// waiting for the stage.
    var isComing: Bool { openTask != nil || (pending != nil && !launched) }

    private func bring(_ features: [WhatsNewFeature], at index: Int = 0, back: Bool = false) {
        openTask = Task { [weak self] in
            await self?.load(features)
            // The window may still be coming back, or the wall leaving.
            for _ in 0..<24 {
                guard !Task.isCancelled, let self else { return }
                if self.isFullWindow(), self.clearStage() {
                    self.show(features, at: index, back: back)
                    break
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard !Task.isCancelled else { return }
            self?.openTask = nil
            self?.comeBackIfClear()
        }
    }

    func show(_ features: [WhatsNewFeature], at index: Int = 0, back: Bool = false) {
        guard features.indices.contains(index), !isShown else { return }
        self.features = features
        self.index = index
        if !back { looked = [] }
        looked.insert(features[index].id)
        cameBack = back
        stopComingBack()
        aside = nil
        pending = nil
        isLeaving = false
        leavingFor = nil
        (scrim, arrive, leave, text, hint) = (0, 0, 0, 0, 0)
        ringStart = nil
        ringDrawn = false
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isShown = true
        memory.markSeen(version)
        installMonitor()
    }

    /// The view is up: in it all comes.
    func comeIn() {
        guard isShown, !isLeaving, arrive == 0, still == nil else { return }
        if reduceMotion {
            ringDrawn = true
            arrive = 1
            withAnimation(.easeInOut(duration: Pace.fade)) { (scrim, text, hint) = (1, 1, 1) }
            return
        }
        withAnimation(.easeInOut(duration: Pace.scrim)) { scrim = 1 }
        withAnimation(.linear(duration: Pace.slide).delay(Pace.slideDelay)) { arrive = 1 }
        withAnimation(.easeInOut(duration: Pace.text).delay(Pace.textDelay)) { text = 1 }
        withAnimation(.easeInOut(duration: Pace.hint).delay(Pace.hintDelay)) { hint = 1 }
        drawRing(after: Pace.ringDelay)
    }

    private func drawRing(after delay: Double) {
        ringDrawn = false
        ringStart = .now.addingTimeInterval(delay)
        ringTask?.cancel()
        ringTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay + PenTiming.total + 0.1))
            guard !Task.isCancelled else { return }
            self?.ringDrawn = true
        }
    }

    // MARK: Flipping

    /// On to the next record, round to the first after the last.
    func next() { flip(to: (index + 1) % max(features.count, 1)) }
    func previous() { flip(to: (index + features.count - 1) % max(features.count, 1)) }

    func flip(to target: Int) {
        guard isShown, !isLeaving, features.indices.contains(target), target != index else { return }
        let sameVersion = features[target].version == features[index].version
        looked.insert(features[target].id)
        withAnimation(reduceMotion ? .easeInOut(duration: Pace.fade)
                                   : .spring(duration: Pace.flip, bounce: 0.12)) { index = target }
        // Another version on the tab: the pen rings that one too.
        if !sameVersion, !reduceMotion {
            drawRing(after: max(Pace.flip * 0.5, ringStart?.timeIntervalSinceNow ?? 0))
        }
    }

    /// A click in the crate: the open record shows the next one, another
    /// one in view is flipped to.
    func tapped(_ target: Int?) {
        guard let target else { return }
        if target == index { next() } else { flip(to: target) }
    }

    // MARK: Leaving

    /// "Show me": the crate is set aside and the feature opens.
    func showMe() {
        guard let action = open?.action else { return }
        close(for: action)
    }

    func close(for action: WhatsNewAction? = nil) {
        guard isShown, !isLeaving else { return }
        leavingFor = action
        isLeaving = true
        removeMonitor()
        let length = reduceMotion ? Pace.fade : Pace.leave
        if reduceMotion {
            withAnimation(.easeInOut(duration: Pace.fade)) { (scrim, text, hint) = (0, 0, 0) }
        } else {
            withAnimation(.linear(duration: Pace.leave)) { leave = 1 }
            withAnimation(.easeInOut(duration: Pace.leaveFade).delay(0.2)) { (scrim, text, hint) = (0, 0, 0) }
        }
        leaveTask?.cancel()
        leaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(length))
            guard let self, !Task.isCancelled else { return }
            self.setAside()
            self.gone()
            guard let action else { return }
            self.request = Request(id: (self.request?.id ?? 0) + 1, action: action)
            // Nothing opened after all (no covers for the wall): back it comes.
            self.comeBackIfClear()
        }
    }

    /// Shrunk to the mini player, pill or notch: gone at once (or set aside,
    /// when it was leaving for a feature).
    func closeAtOnce() {
        guard isShown else { return }
        leaveTask?.cancel()
        setAside()
        gone()
    }

    private func gone() {
        removeMonitor()
        ringTask?.cancel()
        isShown = false
        isLeaving = false
        pictures = [:]
    }

    // MARK: Set aside, and back

    /// The next record in order that hasn't been the open one, going round.
    private var nextToLookAt: Int? {
        (1..<max(features.count, 1)).map { (index + $0) % features.count }
            .first { !looked.contains(features[$0].id) }
    }

    /// Leaving for a feature, with records still to look at.
    var willComeBack: Bool { leavingFor != nil && nextToLookAt != nil }

    private func setAside() {
        guard leavingFor != nil, let next = nextToLookAt else { return }
        aside = Aside(features: features, index: next)
    }

    /// The deck came up, or made way for YouTube Music.
    func deckIsUp(_ up: Bool) {
        isDeckUp = up
        comeBackIfClear()
    }

    /// Something opened or closed on the deck.
    func deckHas(_ open: OnDeck) {
        onDeck = open
        comeBackIfClear()
    }

    /// The deck in the full window with nothing on it, and no record on its
    /// way to the turntable.
    private var isClear: Bool {
        isFullWindow() && isDeckUp && onDeck == OnDeck() && !isWallUp() && !isInterrupted()
    }

    /// Called whenever something closes (or opens) while the crate is set
    /// aside: it comes back once the deck has been clear for a moment.
    func comeBackIfClear() {
        guard aside != nil, !isShown, openTask == nil, isClear else { stopComingBack(); return }
        guard backTask == nil else { return }
        backTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Pace.settle))
            guard !Task.isCancelled, let self, let aside = self.aside, self.isClear else {
                if !Task.isCancelled { self?.backTask = nil }
                return
            }
            await self.load(aside.features)
            guard !Task.isCancelled else { return }
            self.backTask = nil
            guard self.isClear else { self.pictures = [:]; return }
            self.show(aside.features, at: aside.index, back: true)
        }
    }

    private func stopComingBack() {
        backTask?.cancel()
        backTask = nil
    }

    /// The crate and the album wall: one at a time, and the wall doesn't
    /// come up by itself while the crate is set aside (by hand it does).
    func takeTurns(with wall: AlbumWallModel) {
        clearStage = { [weak wall] in
            wall?.dismiss()
            return wall?.isShown != true
        }
        isWallUp = { [weak wall] in wall?.isUp == true }
        wall.isBlocked = { [weak self] in self?.isShown == true }
        wall.isHeldBack = { [weak self] in self?.isAside == true }
        wall.onGone = { [weak self] in self?.comeBackIfClear() }
    }

    // MARK: Pictures

    /// Decoded before the crate comes in, so nothing waits on them mid-slide.
    private func load(_ features: [WhatsNewFeature]) async {
        guard let folder else { return }
        let names = Set(features.compactMap(\.picture))
        let loaded = await Task.detached { Self.decode(names, in: folder) }.value
        pictures = loaded.mapValues { NSImage(cgImage: $0, size: .zero) }
    }

    private nonisolated static func decode(_ names: Set<String>, in folder: URL) -> [String: CGImage] {
        var out: [String: CGImage] = [:]
        for name in names {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { continue }
            out[name] = ArtworkLoader.decode(data)
        }
        return out
    }

    // MARK: Offscreen renders

    /// Held still, pictures in, for a render.
    func stage(_ features: [WhatsNewFeature], index: Int = 0, still: Still = Still()) {
        self.features = features
        self.index = index
        self.still = still
        if let folder {
            pictures = Self.decode(Set(features.compactMap(\.picture)), in: folder)
                .mapValues { NSImage(cgImage: $0, size: .zero) }
        }
        (scrim, arrive, text, hint) = (1, still.arrive, still.text, still.text)
    }

    // MARK: Keys

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            // Local monitors run on the main thread. Only the verdict
            // crosses the isolation boundary (NSEvent isn't Sendable).
            nonisolated(unsafe) let unsafeEvent = event
            let used = MainActor.assumeIsolated { self?.handle(unsafeEvent) ?? false }
            return used ? nil : event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// True when the crate used the event.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isVisible, !(window is NSPanel) else { return false }
        // Scrolling mustn't move what's under the crate.
        if event.type == .scrollWheel { return true }
        return press(event.keyCode)
    }

    func press(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 125, 124: next()     // ↓ →
        case 126, 123: previous() // ↑ ←
        case 53: close()          // esc
        default: return false
        }
        return true
    }
}
