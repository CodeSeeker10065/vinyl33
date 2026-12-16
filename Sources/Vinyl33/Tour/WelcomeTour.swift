import AppKit
import Observation
import SwiftUI

/// What shows the tour over the deck (`TourView`).
@MainActor
protocol TourStage: AnyObject {
    /// On to `tour.stop`, from `was` (nil: the first one).
    func moved(from was: TourStop?)
    /// The same stop: its control moved, or the count changed.
    func refreshed()
    /// Over: it fades.
    func ended()
}

/// The welcome tour: who gets it and when, which stop it's on, which ones
/// there are to show, and what ends it. `TourView` draws it.
@MainActor
@Observable
final class WelcomeTour {
    /// Under way (or about to be): the deck under it takes no clicks, and
    /// its controls say where they are.
    private(set) var isOn = false
    /// Its layer is there: `isOn`, and while it fades after.
    private(set) var isShown = false
    /// Counts the times it was started: each one gets a layer of its own.
    private(set) var run = 0

    /// The stop it's on; nil until the first one shows.
    @ObservationIgnored private(set) var stop: TourStop?
    /// Where the controls are in the window.
    @ObservationIgnored private(set) var spots: [TourStop: TourSpot] = [:]
    @ObservationIgnored private var corners: [TourStop: [Int: CGPoint]] = [:]
    @ObservationIgnored private var shapes: [TourStop: TourShape] = [:]
    /// The window's size, as its layer tells it.
    @ObservationIgnored var size = CGSize.zero {
        didSet { if size != oldValue { changed() } }
    }
    @ObservationIgnored private(set) var reduceMotion = false
    @ObservationIgnored weak var stage: TourStage?

    enum Pace {
        /// The deck has been clear with a song on it this long before the
        /// tour starts by itself.
        static let settle = 1.5
        /// The light's glide from one control to the next.
        static let glide = 1.2
        /// One breath of the light.
        static let breath = 4.0
        static let lightFade = 0.6
        static let dimFade = 0.8
        static let noteLeaves = 0.2
        /// From Next to the new note fading in: towards the glide's end.
        static let noteDelay = 0.75
        /// The same with no glide (the first stop, the wall).
        static let noteDelayStill = 0.3
        static let noteFade = 0.5
        /// Everything gone after it ends.
        static let leave = 0.8
        /// The wall's suggestions are waited for this long, then counted on.
        static let patience = 1.5
    }

    @ObservationIgnored private let state: PlayerState
    @ObservationIgnored private let memory: WelcomeTourMemory
    /// The full player is on screen.
    @ObservationIgnored var isFullWindow: () -> Bool = { false }
    /// A dialog has the window, or What's New is over the deck.
    @ObservationIgnored var isInterrupted: () -> Bool = { false }
    /// Its layer is gone.
    @ObservationIgnored var onGone: () -> Void = {}
    @ObservationIgnored var prefersReducedMotion: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    @ObservationIgnored private weak var wall: AlbumWallModel?

    @ObservationIgnored private var isDeckUp = false
    @ObservationIgnored private var onDeck = WhatsNewModel.OnDeck()
    /// The sleeve's front isn't what's showing in its place (lyrics, or
    /// its back).
    @ObservationIgnored private var isCoverAway = false

    /// A new user's, still to come by itself.
    @ObservationIgnored private(set) var isDue = false
    @ObservationIgnored private var dueTask: Task<Void, Never>?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var leaveTask: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var changePending = false

    init(state: PlayerState, memory: WelcomeTourMemory = WelcomeTourMemory()) {
        self.state = state
        self.memory = memory
    }

    /// Nothing of it left running (for the tests).
    var isIdle: Bool {
        dueTask == nil && openTask == nil && leaveTask == nil && monitor == nil && spots.isEmpty && corners.isEmpty
            && stop == nil && !isOn && !isShown
    }

    // MARK: By itself, once

    /// At launch. Someone new gets it once their first song is on the deck;
    /// anyone who used the app before it had a tour never does by itself.
    func start(usedBefore: @autoclosure () -> Bool) {
        switch memory.status {
        case .seen: return
        case .due: isDue = true
        case nil:
            isDue = !usedBefore()
            memory.keep(isDue ? .due : .seen)
        }
    }

    /// Something on the way changed (the deck, the song, what's open):
    /// starts by itself when it's due and the deck has been clear a while.
    func evaluate() {
        guard isDue else { return }
        guard canStartItself else {
            dueTask?.cancel()
            dueTask = nil
            return
        }
        guard dueTask == nil else { return }
        dueTask = Task { [weak self] in
            // The wall's covers, meanwhile: the count is right from the start.
            Task { [weak wall = self?.wall] in await wall?.prefetch() }
            try? await Task.sleep(for: .seconds(Pace.settle))
            guard !Task.isCancelled, let self else { return }
            self.dueTask = nil
            if self.canStartItself { self.begin() }
        }
    }

    private var canStartItself: Bool {
        !isShown && state.hasTrack && state.isPlaying && isDeckClear && !isCoverAway
    }

    /// The deck in the full window with nothing open on it or over it.
    private var isDeckClear: Bool {
        isFullWindow() && isDeckUp && onDeck == WhatsNewModel.OnDeck() && wall?.isUp != true && !isInterrupted()
    }

    // MARK: Starting

    /// From the start (by itself, the menu, What's New's "Show me"). The
    /// deck clears itself for it; nothing shows until it has.
    func begin() {
        guard !isOn else { return }
        leaveTask?.cancel()
        leaveTask = nil
        dueTask?.cancel()
        dueTask = nil
        reduceMotion = prefersReducedMotion()
        stop = nil
        run += 1
        isOn = true
        isShown = true
        installMonitor()
        openTask = Task { [weak self] in
            Task { [weak self] in
                await self?.wall?.prefetch()
                self?.changed()
            }
            let asked = Date.now
            var before: [TourStop: TourSpot] = [:]
            // The window may be coming back, the wall leaving, a panel closing.
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self else { return }
                let ready = self.isDeckClear && !self.isCoverAway && self.spots == before && !self.stops.isEmpty
                before = self.spots
                let countIsKnown = self.wall == nil || self.wall?.canFill(self.size) != nil
                    || Date.now.timeIntervalSince(asked) > Pace.patience
                guard ready, countIsKnown else { continue }
                self.openTask = nil
                self.go(to: self.stops[0])
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.openTask = nil
            self.closeAtOnce()
        }
    }

    // MARK: Its stops

    /// The ones that can be shown now.
    var stops: [TourStop] { TourStop.allCases.filter(canShow) }

    private func canShow(_ stop: TourStop) -> Bool {
        if stop == .wall { return wall.map { $0.canFill(size) != false } ?? false }
        guard let spot = spots[stop] else { return false }
        return CGRect(origin: .zero, size: size).contains(spot.box.insetBy(dx: 1, dy: 1))
    }

    /// "3 of 7".
    var count: (index: Int, of: Int) {
        let stops = stops
        return ((stop.flatMap(stops.firstIndex) ?? 0) + 1, stops.count)
    }

    var isLast: Bool { stop == stops.last }
    var spot: TourSpot? { stop.flatMap { spots[$0] } }

    func next() {
        guard isOn, let stop else { return }
        if let next = stops.first(where: { $0.rawValue > stop.rawValue }) { go(to: next) } else { end() }
    }

    func back() {
        guard isOn, let stop, let before = stops.last(where: { $0.rawValue < stop.rawValue }) else { return }
        go(to: before)
    }

    private func go(to next: TourStop) {
        let was = stop
        stop = next
        if was == nil { seen() }
        LikeHeartDebug.shared.pointOut(next == .like)
        if next == .wall { wall?.bringUp() } else if was == .wall { wall?.sendAway() }
        stage?.moved(from: was)
    }

    private func seen() {
        isDue = false
        memory.keep(.seen)
    }

    // MARK: Where the controls are

    /// One corner of a control (0: top left, 1: top right, 2: bottom left).
    func corner(_ index: Int, of stop: TourStop, shape: TourShape, at point: CGPoint) {
        guard isOn else { return }
        shapes[stop] = shape
        corners[stop, default: [:]][index] = point
        changed()
    }

    /// The control isn't there any more.
    func gone(_ stop: TourStop) {
        guard isOn, corners.removeValue(forKey: stop) != nil else { return }
        changed()
    }

    /// Corners come one by one: taken in together, once they're all in.
    private func changed() {
        guard isOn, !changePending else { return }
        changePending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.takeIn() }
        }
    }

    private func takeIn() {
        changePending = false
        guard isOn else { return }
        spots = corners.reduce(into: [:]) { spots, entry in
            guard let a = entry.value[0], let b = entry.value[1], let c = entry.value[2],
                  let shape = shapes[entry.key] else { return }
            spots[entry.key] = TourSpot(topLeft: a, topRight: b, bottomLeft: c, shape: shape)
        }
        guard let stop else { return }
        // The one it's on can't be shown any more: the nearest that can.
        let stops = stops
        if stops.contains(stop) {
            stage?.refreshed()
        } else if let other = stops.first(where: { $0.rawValue > stop.rawValue }) ?? stops.last {
            go(to: other)
        } else {
            end()
        }
    }

    // MARK: What's around it

    /// The deck came up, or made way for YouTube Music.
    func deckIsUp(_ up: Bool) {
        isDeckUp = up
        if !up, stop != nil { closeAtOnce() }
        evaluate()
    }

    /// Something opened or closed on the deck.
    func deckHas(_ open: WhatsNewModel.OnDeck, coverAway: Bool) {
        (onDeck, isCoverAway) = (open, coverAway)
        if stop != nil, open != WhatsNewModel.OnDeck() || coverAway { end() }
        evaluate()
    }

    /// The album wall came up or went.
    func wallIsUp(_ up: Bool) {
        // By hand (⇧⌘W), not by the tour (which may have sent it away and
        // asked for it again by now).
        if isOn, stop != nil, up != (stop == .wall), wall?.isComing != true { end() }
        evaluate()
    }

    /// The tour and the wall: the tour brings it up at the last stop and
    /// has the keys meanwhile; it doesn't come up by itself during it.
    func takeTurns(with wall: AlbumWallModel) {
        self.wall = wall
        let (others, gone) = (wall.isHeldBack, wall.onGone)
        wall.isHeldBack = { [weak self] in others() || self?.isShown == true }
        wall.isGuided = { [weak self] in self?.stop == .wall }
        wall.onGone = { [weak self] in
            gone()
            guard let self else { return }
            // It couldn't come up after all.
            if self.stop == .wall, self.wall?.isUp != true { self.end() }
            self.evaluate()
        }
    }

    // MARK: Ending

    /// Skip tour, Esc, the last note's button, or something else taking the
    /// deck: it fades. At the wall, the deck comes back.
    func end() {
        guard isOn else { return }
        let atWall = stop == .wall
        stop = nil
        isOn = false
        openTask?.cancel()
        openTask = nil
        removeMonitor()
        (spots, corners, shapes) = ([:], [:], [:])
        LikeHeartDebug.shared.pointOut(false)
        if atWall { wall?.sendAway() }
        stage?.ended()
        leaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Pace.leave))
            guard !Task.isCancelled else { return }
            self?.leave()
        }
    }

    /// Shrunk to the mini player, pill or notch, or YouTube Music is up:
    /// gone at once.
    func closeAtOnce() {
        end()
        guard isShown else { return }
        leave()
    }

    private func leave() {
        leaveTask?.cancel()
        leaveTask = nil
        isShown = false
        onGone()
        evaluate()
    }

    // MARK: Keys

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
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

    private func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isVisible, !(window is NSPanel), window.attachedSheet == nil else { return false }
        return press(event.keyCode, modifiers: event.modifierFlags, isRepeat: event.isARepeat)
    }

    /// True when the tour used the key. Shortcuts go on to the menus, Tab
    /// and space to the note's buttons; the rest stop here (the web player
    /// under the deck pauses on some of them).
    func press(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false) -> Bool {
        guard isOn, modifiers.isDisjoint(with: [.command, .control, .option]) else { return false }
        if keyCode == 48 || keyCode == 49 { return false }
        guard !isRepeat else { return true }
        switch keyCode {
        case 36, 76, 124: next() // return, enter, →
        case 123: back()         // ←
        case 53: end()           // esc
        default: break
        }
        return true
    }
}

/// Whether the tour is still to come, between launches.
struct WelcomeTourMemory {
    static let key = "welcomeTour"

    enum Status: String {
        /// New here, and no song on the deck yet.
        case due
        /// Seen, or used the app before there was a tour.
        case seen
    }

    var defaults: UserDefaults = .standard

    var status: Status? { defaults.string(forKey: Self.key).flatMap(Status.init) }
    func keep(_ status: Status) { defaults.set(status.rawValue, forKey: Self.key) }
}
