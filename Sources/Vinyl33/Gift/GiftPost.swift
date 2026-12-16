import AppKit
import Observation
import SwiftUI

/// Records for friends, going out and coming in: the pressing screen, and
/// what a link opened in the app brings. One that comes in waits its turn
/// behind the welcome tour and What's New, then lands on the dimmed deck.
/// It's on the shelf, under From friends, from the moment it came.
/// `GiftLayer` draws them.
@MainActor
@Observable
final class GiftPost {
    /// The record being written on, on the pressing screen.
    private(set) var pressing: GiftPress?
    /// What came in, on the deck now.
    private(set) var arrival: GiftArrival?
    /// The last one is on the turntable now.
    @ObservationIgnored private(set) var wasPlayed = false

    /// Something of it is over the deck: the rest takes its turn.
    var isShown: Bool { pressing != nil || arrival != nil }

    /// Come in and not shown yet, oldest first.
    @ObservationIgnored private(set) var waiting: [GiftArrival.Parcel] = []
    /// (A page full of links can't pile up.)
    static let mostWaiting = 5
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var turnTask: Task<Void, Never>?
    @ObservationIgnored private var leaveTask: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?

    /// The full player is on screen.
    @ObservationIgnored var isFullWindow: () -> Bool = { false }
    /// The tour, What's New or a dialog has the window.
    @ObservationIgnored var isInterrupted: () -> Bool = { false }
    /// Sends away what's over the deck (the album wall); false: not yet.
    @ObservationIgnored var clearStage: () -> Bool = { true }
    @ObservationIgnored var play: (ShelfRecord) -> Void = { _ in }
    /// Its screen is gone.
    @ObservationIgnored var onGone: () -> Void = {}
    @ObservationIgnored var prefersReducedMotion: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    @ObservationIgnored private let store: ShelfStore
    /// How a song saved without its video is found.
    @ObservationIgnored var findSong: @Sendable (String, String) async -> String? = {
        await AlbumLookup.songVersion(title: $0, artist: $1)
    }

    enum Pace {
        /// How often it's asked whether it's a waiting one's turn.
        static let ask = 0.3
        static let screen = 0.35
    }

    init(store: ShelfStore? = nil) {
        self.store = store ?? .shared
    }

    /// Nothing of it left running (for the tests).
    var isIdle: Bool { !isShown && waiting.isEmpty && turnTask == nil && leaveTask == nil && monitor == nil }

    // MARK: Going out

    /// "Send to a Friend": on a record pulled out of the shelf, or for what's
    /// playing (the keep button's menu).
    func press(_ record: ShelfRecord) {
        guard !record.songs.isEmpty, !isShown else { return }
        press(GiftPress(record))
    }

    func press(_ press: GiftPress) {
        guard !isShown else { return }
        withAnimation(.easeInOut(duration: Pace.screen)) { pressing = press }
        installMonitor()
        Task { [findSong] in await press.findMissing(findSong) }
    }

    // MARK: Coming in

    /// Links opened with the app. False: none of them is a record.
    @discardableResult
    func receive(_ urls: [URL]) -> Bool {
        let parcels = urls.compactMap { GiftLink.read($0).map(GiftArrival.Parcel.init) }
        for parcel in parcels where parcel != arrival?.parcel && !waiting.contains(parcel) && waiting.count < Self.mostWaiting {
            // (At once, not when it lands: the app may be quit while it waits.)
            if let gift = parcel.gift { store.receive(gift) }
            waiting.append(parcel)
        }
        waitForTurn()
        return !parcels.isEmpty
    }

    /// One of a friend's on the shelf: its parcel lands again, still sealed
    /// or not.
    func open(_ record: ShelfRecord) {
        guard !isShown, let gift = Gift(record) else { return }
        var parcel = GiftArrival.Parcel(.success(gift))
        parcel.isFromShelf = true
        waiting.removeAll { $0 == parcel }
        waiting.insert(parcel, at: 0)
        bringIfClear()
        waitForTurn()
    }

    /// The window's up: what came in before it was (the link opened the app)
    /// can take its turn.
    func start() {
        isReady = true
        waitForTurn()
    }

    private func waitForTurn() {
        guard isReady, turnTask == nil, !waiting.isEmpty else { return }
        turnTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.waiting.isEmpty {
                self.bringIfClear()
                try? await Task.sleep(for: .seconds(Pace.ask))
            }
            self?.turnTask = nil
        }
    }

    private func bringIfClear() {
        guard !isShown, leaveTask == nil, isFullWindow(), !isInterrupted(), clearStage(), !waiting.isEmpty else { return }
        let arrival = GiftArrival(waiting.removeFirst(), reduceMotion: prefersReducedMotion())
        if let gift = arrival.gift {
            arrival.isSaved = store.receive(gift)
            arrival.onOpened = { [store] in store.opened(gift) }
        }
        wasPlayed = false
        self.arrival = arrival
        installMonitor()
    }

    // MARK: What's done with it

    /// Its songs in order, from the first. Until this, whatever's playing plays on.
    func playArrival() {
        guard let arrival, let gift = arrival.gift, arrival.stage == .open else { return }
        wasPlayed = true
        play(gift.record())
        close()
    }

    // MARK: Closing

    func close() {
        guard isShown, leaveTask == nil else { return }
        removeMonitor()
        if let arrival {
            arrival.leave()
            leaveTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(GiftArrival.Pace.leave))
                self?.gone()
            }
        } else {
            withAnimation(.easeInOut(duration: Pace.screen)) { pressing = nil }
            leaveTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Pace.screen))
                self?.gone()
            }
        }
    }

    private func gone() {
        leaveTask = nil
        arrival = nil
        onGone()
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
        // Choosing a word with an input method: its keys are its own.
        if let typing = window.firstResponder as? NSTextView, typing.hasMarkedText() { return false }
        return press(event.keyCode, modifiers: event.modifierFlags, isRepeat: event.isARepeat)
    }

    /// True when it used the key. While a record is on the deck the rest
    /// stop here (the web player under it pauses on some of them), but not
    /// shortcuts, and Tab and space, which are for the buttons.
    func press(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false) -> Bool {
        guard isShown, modifiers.isDisjoint(with: [.command, .control, .option]) else { return false }
        if keyCode == 53 { // esc
            if !isRepeat { close() }
            return true
        }
        guard let arrival, keyCode != 48 else { return false }
        switch keyCode {
        case 36, 76: // return, enter
            guard !isRepeat else { break }
            if arrival.gift == nil { close() } else if arrival.stage == .open { playArrival() } else { arrival.pull() }
        case 49 where arrival.stage == .open: return false
        default: break
        }
        return true
    }
}

// MARK: - Taking turns

extension GiftPost {
    /// With the wall, What's New and the tour: one of them over the deck at
    /// a time. A record waits for the last two; the wall makes way for it.
    func takeTurns(wall: AlbumWallModel, whatsNew: WhatsNewModel, tour: WelcomeTour,
                   hasDialog: @escaping () -> Bool) {
        isFullWindow = wall.isFullWindow
        isInterrupted = { [weak whatsNew, weak tour] in
            hasDialog() || tour?.isShown == true || whatsNew?.isShown == true || whatsNew?.isComing == true
        }
        clearStage = { [weak wall] in
            if wall?.isUp == true { wall?.sendAway() }
            return wall?.isUp != true
        }
        let blocked = wall.isBlocked
        wall.isBlocked = { [weak self] in blocked() || self?.isShown == true }
        let clear = whatsNew.clearStage, busy = whatsNew.isInterrupted
        whatsNew.clearStage = { [weak self] in self?.isShown != true && clear() }
        whatsNew.isInterrupted = { [weak self] in self?.isShown == true || busy() }
        let held = tour.isInterrupted
        tour.isInterrupted = { [weak self] in self?.isShown == true || held() }
        onGone = { [weak whatsNew, weak tour] in
            whatsNew?.fullPlayerShown()
            tour?.evaluate()
        }
    }
}

// MARK: - What came in

/// One that came in: a record in its mailer, or a link that couldn't be
/// read. Which stage it's at; `MailerView` moves it.
@MainActor
@Observable
final class GiftArrival {
    struct Parcel: Equatable {
        var gift: Gift?
        var failure: GiftLink.Failure?
        /// Opened from the shelf, not by its link: it goes back there.
        var isFromShelf = false

        /// The same record is the same parcel, wherever it's opened from.
        static func == (a: Parcel, b: Parcel) -> Bool { a.gift == b.gift && a.failure == b.failure }

        init(_ result: Result<Gift, GiftLink.Failure>) {
            switch result {
            case .success(let gift): self.gift = gift
            case .failure(let failure): self.failure = failure
            }
        }
    }

    enum Stage { case landing, sealed, opening, open, leaving }

    enum Pace {
        static let dim = 0.8
        static let land = 1.2
        /// The strip pulled off, from the right end to the left.
        static let tear = 1.4
        /// It drops away, and the top lifts off.
        static let fall = 0.8
        /// …the mailer setting off this long after the strip's off.
        static let lift = 0.4
        /// The mailer sinks away from the record, which slides over, its
        /// vinyl part way out, the note beside it.
        static let out = 1.9
        /// …that second half setting off this long after the mailer.
        static let spread = 0.75
        static let buttons = 0.7
        static let leave = 0.8
        /// Reduce Motion: plain fades.
        static let fade = 0.4
    }

    let parcel: Parcel
    var gift: Gift? { parcel.gift }
    let reduceMotion: Bool
    private(set) var stage = Stage.landing
    /// It's in the shelf's file (it may not be: no room on the disk, say).
    @ObservationIgnored var isSaved = true
    /// The strip's coming off: it isn't sealed any more.
    @ObservationIgnored var onOpened: () -> Void = {}
    /// The tab was pulled (or Return pressed): `MailerView` opens it.
    @ObservationIgnored var onPull: () -> Void = {}
    /// Closed: it fades it away.
    @ObservationIgnored var onLeave: () -> Void = {}

    init(_ parcel: Parcel, reduceMotion: Bool = false) {
        self.parcel = parcel
        self.reduceMotion = reduceMotion
    }

    /// Landed: the tab can be pulled.
    func landed() { if stage == .landing { stage = .sealed } }

    func pull() {
        guard stage == .sealed, gift != nil else { return }
        stage = .opening
        onOpened()
        onPull()
    }

    /// The record and the note are out.
    func opened() { if stage == .opening { stage = .open } }

    func leave() {
        guard stage != .leaving else { return }
        stage = .leaving
        onLeave()
    }
}

extension GiftLink.Failure {
    var title: String {
        self == .newer ? "Pressed by a newer Vinyl 33⅓" : "Lost in the post"
    }

    var told: String {
        switch self {
        case .newer: "Update the app, then open the link again and the record will be here."
        case .broken: "A record was meant for you, but its link got damaged on the way. Ask for it to be sent again."
        }
    }
}
