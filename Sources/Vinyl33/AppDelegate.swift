import AppKit
import SwiftUI
import WebKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let state = PlayerState()
    private let history = HistoryStore()
    private var webView: WKWebView!
    private var bridge: WebBridge!
    private var controller: PlayerController!
    private var window: NSWindow!
    private var modes: DisplayModeController?
    private var wall: AlbumWallModel?
    private var wallWatch: WallWindowWatch?
    private var whatsNew: WhatsNewModel?
    private var tour: WelcomeTour?
    private let gifts = GiftPost()
    private var windowObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Headless debug renderer: writes a PNG of the deck view and exits.
        if let snapshotPath = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT"] {
            renderDeckSnapshot(to: snapshotPath)
            return
        }

        // Asked first, while only earlier launches can have left anything.
        let usedBefore = WhatsNewMemory.usedBefore()
        Settings.shared.migrateVinylStyle()
        webView = PlayerWebView.make()
        bridge = WebBridge(webView: webView)
        controller = PlayerController(state: state, bridge: bridge, history: history)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Vinyl 33⅓"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 900, height: 580)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.center()
        let modes = DisplayModeController(state: state, commands: controller, mainWindow: window)
        self.modes = modes
        let wall = makeAlbumWall(window: window, modes: modes)
        self.wall = wall
        let tour = WelcomeTour(state: state)
        self.tour = tour
        let whatsNew = makeWhatsNew(window: window, modes: modes, wall: wall, tour: tour)
        self.whatsNew = whatsNew
        gifts.takeTurns(wall: wall, whatsNew: whatsNew, tour: tour) { [weak window] in
            NSApp.modalWindow != nil || window?.attachedSheet != nil
        }
        gifts.play = { [weak controller] in controller?.playFromShelf($0) }
        window.contentView = NSHostingView(rootView: RootView(
            state: state, history: history, commands: controller, webView: webView, wall: wall,
            whatsNew: whatsNew, tour: tour, gifts: gifts, onChangeMode: { [weak modes] in modes?.switchTo($0) }
        ))
        window.makeKeyAndOrderFront(nil)
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        controller.start()
        wall.start()
        // (Asked before What's New notes this version down.)
        tour.start(usedBefore: usedBefore || WhatsNewMemory().seen != nil)
        whatsNew.start(usedBefore: usedBefore)
        gifts.start()
        UpdateChecker.shared.start()
        DemoScript.runIfAsked(state: state, controller: controller, webView: webView, history: history)
    }

    /// The album wall: Home suggestions (else the library's albums), then
    /// recently played; up only in the full window.
    private func makeAlbumWall(window: NSWindow, modes: DisplayModeController) -> AlbumWallModel {
        let wall = AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { [bridge] in await bridge?.fetchHomeFeed() },
            library: { ShelfStore.shared.library },
            recents: { [history] in history.entries }
        ))
        wall.playItem = { [weak controller] in controller?.playWallItem($0) }
        wall.resume = { [weak controller] in controller?.resumeLastSpun($0) }
        wall.isFullWindow = { [weak modes, weak window] in
            guard let modes, let window else { return false }
            return modes.mode == .full && window.isVisible && !window.isMiniaturized
        }
        let watch = WallWindowWatch(window: window)
        wallWatch = watch
        wall.pointerInWindow = { [weak watch] in watch?.pointerInside ?? true }
        wall.pointerLeaveSuspended = { [weak watch] in watch?.isSuspended() ?? true }
        return wall
    }

    /// The What's New crate: over the deck in the full window, never at the
    /// same time as the album wall. One that's waiting, or set aside by
    /// "Show me" (the app was small or put away), comes when the full
    /// window is back. The welcome tour takes its turn with them.
    private func makeWhatsNew(window: NSWindow, modes: DisplayModeController,
                              wall: AlbumWallModel, tour: WelcomeTour) -> WhatsNewModel {
        let whatsNew = WhatsNewModel()
        whatsNew.isFullWindow = wall.isFullWindow
        let hasDialog = { [weak window] in NSApp.modalWindow != nil || window?.attachedSheet != nil }
        whatsNew.isInterrupted = { [weak tour] in hasDialog() || tour?.isShown == true }
        whatsNew.takeTurns(with: wall)
        tour.isFullWindow = wall.isFullWindow
        tour.isInterrupted = { [weak whatsNew] in hasDialog() || whatsNew?.isShown == true }
        tour.takeTurns(with: wall)
        tour.onGone = { [weak whatsNew] in whatsNew?.comeBackIfClear() }
        // Asked for during the tour, What's New ends it first.
        let clearStage = whatsNew.clearStage
        whatsNew.clearStage = { [weak tour] in
            tour?.end()
            return clearStage() && tour?.isShown != true
        }
        // The slip on the Update pill: in the full player only.
        let slip = UpdateChecker.shared.slip
        slip.isFullWindow = wall.isFullWindow
        slip.holdsBack(wall)
        modes.onSwitched = { [weak whatsNew, weak tour] mode in
            if mode == .full {
                whatsNew?.fullPlayerShown()
            } else {
                whatsNew?.closeAtOnce()
                slip.closeAtOnce()
                tour?.closeAtOnce()
            }
            tour?.evaluate()
        }
        windowObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willMiniaturizeNotification, object: window, queue: .main
        ) { _ in
            MainActor.assumeIsolated { slip.closeAtOnce() }
        })
        for name in [NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(
                forName: name, object: window, queue: .main
            ) { [weak whatsNew, weak tour] _ in
                MainActor.assumeIsolated {
                    whatsNew?.fullPlayerShown()
                    tour?.evaluate()
                }
            })
        }
        return whatsNew
    }

    /// A friend's record: its link was opened (which may have opened the
    /// app). It lands on the deck in the full player when it's its turn.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard gifts.receive(urls), let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        modes?.switchTo(.full)
    }

    func applicationWillTerminate(_ notification: Notification) {
        modes?.savePanelPosition()
    }

    // MARK: Display modes (View menu: ⌘1 / ⌘2 / ⌘3 / ⌘4)

    @objc func showFullPlayer(_ sender: Any?) { modes?.switchTo(.full) }
    @objc func showMiniPlayer(_ sender: Any?) { modes?.switchTo(.mini) }
    @objc func showDockPill(_ sender: Any?) { modes?.switchTo(.pill) }
    @objc func showNotchIsland(_ sender: Any?) { modes?.switchTo(.notch) }

    /// View → Show Album Wall (⇧⌘W): the wall now, playing or not, back in
    /// the full window if need be.
    @objc func showAlbumWall(_ sender: Any?) {
        if window?.isMiniaturized == true { window.deminiaturize(nil) }
        modes?.switchTo(.full)
        // One at a time: What's New is set aside, then the wall comes up.
        if let whatsNew, whatsNew.isShown { whatsNew.close(for: .albumWall) } else { wall?.forceShow() }
    }

    /// Vinyl 33⅓ → What's New: the crate of new features again, back in the
    /// full window if need be.
    @objc func showWhatsNew(_ sender: Any?) {
        if window?.isMiniaturized == true { window.deminiaturize(nil) }
        modes?.switchTo(.full)
        whatsNew?.reopen()
    }

    /// Vinyl 33⅓ → Welcome Tour: from its first stop, back in the full
    /// window if need be (`RootView` brings the deck up).
    @objc func showWelcomeTour(_ sender: Any?) {
        if window?.isMiniaturized == true { window.deminiaturize(nil) }
        modes?.switchTo(.full)
        // One at a time: What's New is set aside, the wall goes.
        if let whatsNew, whatsNew.isShown { whatsNew.close(for: .welcomeTour); return }
        wall?.sendAway()
        tour?.begin()
    }

    /// View → Synced Lyrics (LRCLIB): the off switch for asking lrclib.net.
    @objc func toggleSyncedLyrics(_ sender: Any?) { modes?.toggleSyncedLyrics() }

    @objc func toggleRecordSounds(_ sender: Any?) {
        Settings.shared.recordSounds.toggle()
        if !Settings.shared.recordSounds { RecordSound.shared.stop() }
    }

    // MARK: Liking (Song menu: ⌘L)

    /// File → Export Shelf… / Import Shelf….
    @objc func exportShelf(_ sender: Any?) { ShelfTransfer.exportFromMenu() }
    @objc func importShelf(_ sender: Any?) { ShelfTransfer.importFromMenu() }

    @objc func likeSong(_ sender: Any?) { toggleLike(.like) }
    @objc func dislikeSong(_ sender: Any?) { toggleLike(.dislike) }

    private func toggleLike(_ thumb: PlayerState.LikeStatus) {
        guard let controller, state.hasTrack, state.likeStatus != .unavailable else { return }
        LikeActions.toggle(thumb, state: state, commands: controller)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let thumb: PlayerState.LikeStatus? = switch item.action {
        case #selector(likeSong(_:)): .like
        case #selector(dislikeSong(_:)): .dislike
        default: nil
        }
        if let thumb {
            item.state = state.likeStatus == thumb ? .on : .off
            return controller != nil && state.hasTrack && state.likeStatus != .unavailable
        }
        let target: DisplayMode? = switch item.action {
        case #selector(showFullPlayer(_:)): .full
        case #selector(showMiniPlayer(_:)): .mini
        case #selector(showDockPill(_:)): .pill
        case #selector(showNotchIsland(_:)): .notch
        default: nil
        }
        let overDeck = [#selector(showAlbumWall(_:)), #selector(showWhatsNew(_:)), #selector(showWelcomeTour(_:))]
        if let action = item.action, overDeck.contains(action), gifts.isShown { return false } // one at a time
        if item.action == #selector(toggleSyncedLyrics(_:)) {
            item.state = state.syncedLyricsPreferred ? .on : .off
            return modes != nil
        }
        if item.action == #selector(toggleRecordSounds(_:)) {
            item.state = Settings.shared.recordSounds ? .on : .off
            return true
        }
        if item.action == #selector(showAlbumWall(_:)) { return wall != nil && modes != nil }
        if item.action == #selector(showWhatsNew(_:)) { return whatsNew?.canReopen == true && modes != nil }
        if item.action == #selector(showWelcomeTour(_:)) { return tour?.isOn == false && modes != nil }
        if item.action == #selector(exportShelf(_:)) { return !ShelfStore.shared.records.isEmpty || !ShelfStore.shared.friends.isEmpty }
        guard let target else { return true }
        item.state = modes?.mode == target ? .on : .off
        return modes != nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // It's a music player: closing the window stops the music. But AppKit
        // also runs this check when the main window is merely hidden for the
        // mini player / dock pill (panels don't count as windows) — not a quit.
        (modes?.mode ?? .full) == .full
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        // Clicking the Dock icon while shrunk brings the full player back.
        if let modes, modes.mode != .full {
            modes.switchTo(.full)
        } else if !flag {
            window?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    // MARK: Headless snapshot (debug)

    private func renderDeckSnapshot(to path: String) {
        if ColoredVinylDebug.renderGalleryIfAsked(to: path) { return }
        if VinylLooksPicker.renderIfAsked(to: path) { return }
        let fakeState = PlayerState()
        fakeState.isReady = true
        fakeState.title = "Less than a Lover"
        fakeState.artist = "JENNIE"
        fakeState.isPlaying = true
        fakeState.position = 291
        fakeState.duration = 332
        fakeState.fetchedAt = .now
        fakeState.lyricsSource = "LRCLIB · synced"
        fakeState.lyricsLines = [
            LyricLine(time: 270, text: "I don't need a ring, I don't need the roses"),
            LyricLine(time: 278, text: "Just stay a little while, the night is young"),
            LyricLine(time: 285, text: "Spin it back, let the needle drop"),
            LyricLine(time: 289, text: "Less than a lover, more than a friend"),
            LyricLine(time: 296, text: "Turn the record over, play it again"),
            LyricLine(time: 303, text: ""),
            LyricLine(time: 310, text: "Less than a lover"),
        ]
        fakeState.lyricsText = fakeState.lyricsLines.map(\.text).joined(separator: "\n")
        fakeState.lyricsTrackID = fakeState.trackID
        fakeState.lyricsStatus = .loaded
        fakeState.artwork = NSImage(size: NSSize(width: 544, height: 544),
                                    flipped: false) { rect in
            NSGradient(colors: [.systemTeal, .systemIndigo, .black])?
                .draw(in: rect, angle: 45)
            return true
        }
        let fakeWebView = PlayerWebView.make()
        let fakeBridge = WebBridge(webView: fakeWebView)
        let fakeController = PlayerController(state: fakeState, bridge: fakeBridge,
                                              history: history)
        fakeState.syncedLyricsPreferred = true
        let fakeQueue: [(String, String, String)] = [
            ("Golden Hour", "JVKE", "3:29"), ("Less than a Lover", "JENNIE", "5:32"),
            ("Midnight City", "M83", "4:03"), ("Electric Feel", "MGMT", "3:49"),
            ("Dreams", "Fleetwood Mac", "4:14"), ("Redbone", "Childish Gambino", "5:26"),
            ("Nights", "Frank Ocean", "5:07"), ("Kids", "MGMT", "5:02"),
            ("Pink + White", "Frank Ocean", "3:04"), ("The Less I Know the Better", "Tame Impala", "3:36"),
            ("Sunflower", "Rex Orange County", "4:12"),
        ]
        // VINYL33_SNAPSHOT_QUEUE = how many records (a radio's ~50; default 11).
        let queueLength = Int(ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_QUEUE"] ?? "") ?? fakeQueue.count
        fakeState.queue = (0..<queueLength).map { index in
            let song = fakeQueue[index % fakeQueue.count]
            let round = index / fakeQueue.count
            return QueueItem(key: "fakevideo\(index)#1", videoId: "fakevideo\(index)",
                             title: round == 0 ? song.0 : "\(song.0) (Take \(round + 1))", artist: song.1,
                             duration: song.2, artwork: "", current: index == 1, autoplay: index > 4)
        }
        fakeState.queueCurrentIndex = 1
        fakeState.queueLoaded = true
        // VINYL33_SNAPSHOT_SHUFFLE = on | off (default) | none (no button)
        // VINYL33_SNAPSHOT_REPEAT = all | one | off (default) | none
        let env = ProcessInfo.processInfo.environment
        fakeState.shuffleMode = switch env["VINYL33_SNAPSHOT_SHUFFLE"] {
        case "on": .on
        case "none": .unavailable
        default: .off
        }
        fakeState.repeatMode = switch env["VINYL33_SNAPSHOT_REPEAT"] {
        case "all": .all
        case "one": .one
        case "none": .unavailable
        default: .off
        }
        ColoredVinylDebug.prepare(fakeState)

        // The back of the sleeve, with its album filled in (no network).
        fakeState.videoId = "fakeLover01"
        // VINYL33_SNAPSHOT_LIKE = like | dislike | none (default) | off (signed out)
        fakeState.likeStatus = switch ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_LIKE"] {
        case "like": .like
        case "dislike": .dislike
        case "off": .unavailable
        default: .indifferent
        }
        // VINYL33_SNAPSHOT_PEN = drawn,rub[,lift] (0…1 each): every pen mark held
        // at that point of its drawing (pen in hand until drawn = 1, then lifting
        // away by `lift`) / rub-out, for frame strips.
        if let raw = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_PEN"] {
            let parts = raw.split(separator: ",").compactMap { Double($0) }
            if parts.count >= 2 {
                LikeHeartDebug.shared.pose = (parts[0], parts[1], parts.count > 2 ? parts[2] : 1)
            }
        }
        // VINYL33_SNAPSHOT_HOVER = sleeve | sleeve-first | heart: the deck sleeve's
        // heart as with the pointer on the sleeve (first time) / on the heart.
        LikeHeartDebug.shared.hover = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_HOVER"]
            .flatMap(LikeHeartDebug.Hover.init(rawValue:))
        let fakeAlbumBack = AlbumBackModel()
        let fakeTracks = [
            ("Intro: Pressing Play", "1:12"), ("Midnight Static", "3:41"),
            ("Less than a Lover", "5:32"), ("Ribbon", "2:58"),
            ("Glass Houses (2004 Remaster)", "3:20"),
            ("Everything I Said on the Way Home Tonight", "4:47"),
            ("Satellite", "3:05"), ("Slow Burn", "3:33"), ("Velvet", "2:41"),
            ("Cherry Wine", "3:58"), ("Flip Side", "4:02"), ("Paper Moon", "3:16"),
            ("Afterglow", "4:25"), ("Outro: Run-out Groove", "1:48"),
        ]
        fakeAlbumBack.preset(Album(
            id: "MPREb_7kQx2LmZp9R", title: "Midnight Pressings", artist: "JENNIE",
            meta: ["Album", "2025", "14 songs", "48 minutes"],
            tracks: fakeTracks.enumerated().map { index, track in
                AlbumTrack(title: track.0, duration: track.1,
                           videoId: index == 2 ? "fakeLover01" : "fakeTrack\(index)")
            }), for: "fakeLover01")
        fakeAlbumBack.preset(nil, for: "fakeSingle01")

        // VINYL33_SNAPSHOT_VIEW = deck (default) | deck-back | deck-back-single | queue | queue-out | queue-move | drop | drop-placed | mini | mini-lyrics | pill | notch | notch-open
        //   | shelf | shelf-out | shelf-recent | shelf-empty | deck-shelved | deck-shelf-flight
        //   (deck-shelf-flight: VINYL33_SNAPSHOT_SHELF_FLIGHT = 0…1, the flight held at that point)
        let view = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_VIEW"] ?? "deck"
        if view == "deck-back-single" { fakeState.videoId = "fakeSingle01" }
        // Every view gets a made-up shelf (the real one is never touched).
        let shelfPull = ShelfStore.stageSnapshot(view, title: fakeState.title, artist: fakeState.artist)
        let fakeModes = DisplayModeController(state: fakeState, commands: fakeController,
                                              mainWindow: nil,
                                              miniShowsLyrics: view == "mini-lyrics")
        // The bin is drawn with 3D projections, which the window capture
        // below ignores: render those views with SwiftUI's own renderer.
        if view.hasPrefix("queue") || view.hasPrefix("drop") || view == "deck-shelf-flight" {
            renderProjectedSnapshot(view: view, state: fakeState, controller: fakeController,
                                    to: path)
            return
        }

        let root: AnyView
        var size: CGSize
        // VINYL33_SNAPSHOT_SCALE = size scale for mini / pill / notch (default 1)
        let scale = CGFloat(Double(ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SCALE"] ?? "") ?? 1)
        switch view {
        case "pill":
            root = fakeModes.makePanelRoot(for: .pill)
            size = CGSize(width: DisplayModeController.pillSize.width * scale,
                          height: DisplayModeController.pillSize.height * scale)
        case "notch", "notch-open":
            let metrics = NotchMetrics(hasNotch: true, notchWidth: 185, notchHeight: 32,
                                       scale: scale)
            let model = NotchIslandModel()
            model.isExpanded = view == "notch-open"
            root = AnyView(NotchView(state: fakeState, model: model, metrics: metrics,
                                     commands: fakeController, onSwitch: { _ in })
                .background(Color(white: 0.85)))
            size = metrics.panelSize
        case "mini", "mini-lyrics":
            root = fakeModes.makePanelRoot(for: .mini)
            size = CGSize(width: DisplayModeController.miniWidth * scale,
                          height: (DisplayModeController.miniCompactHeight
                              + (view == "mini" ? 0 : DisplayModeController.miniLyricsHeight)) * scale)
        default:
            root = AnyView(VinylView(state: fakeState, history: history,
                                     commands: fakeController, onBrowse: {},
                                     onChangeMode: { _ in },
                                     initialShowQueue: view.hasPrefix("queue"),
                                     initialQueuePull: view == "queue-out" ? .out
                                         : view == "queue-move" ? .holding : .none,
                                     initialSleeveFlipped: view.hasPrefix("deck-back"),
                                     initialAlbumBack: fakeAlbumBack,
                                     initialShowShelf: view.hasPrefix("shelf"),
                                     initialShelfPull: shelfPull))
            size = CGSize(width: 1120, height: 700)
        }
        let hosting = NSHostingView(rootView: root)
        if view.hasPrefix("deck") || view.hasPrefix("queue") || view.hasPrefix("shelf"), let raw = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SIZE"] {
            let parts = raw.split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { size = CGSize(width: parts[0], height: parts[1]) }
        }
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(contentRect: hosting.frame,
                              styleMask: [.titled, .closable, .miniaturizable,
                                          .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front — stays invisible
        hosting.layoutSubtreeIfNeeded()

        // The shelf's covers and spine colours load from disk first.
        DispatchQueue.main.asyncAfter(deadline: .now() + (view.hasPrefix("shelf") ? 2.5 : 0.8)) {
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }

    /// queue | queue-out | queue-move: the deck with the queue bin over its
    /// stage; drop: a record from the bin landed on the turntable.
    private func renderProjectedSnapshot(view: String, state: PlayerState,
                                         controller: PlayerController, to path: String) {
        var size = CGSize(width: 1120, height: 700)
        if let raw = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SIZE"] {
            let parts = raw.split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { size = CGSize(width: parts[0], height: parts[1]) }
        }
        let dropped = state.queue.count > 3
            ? RecordDrop(item: state.queue[3], origin: RecordDropOrigin(
                vinylCenter: .zero, vinylDiameter: 0, sleeveCenter: .zero, sleeveSize: 0,
                sleeveSpin: 0), previousTitle: state.title,
                stage: view == "drop-placed" ? .placed : .pulled)
            : nil
        let pull: CrateModel.Pull = view == "queue-out" ? .out : view == "queue-move" ? .holding : .none
        if view == "deck-shelf-flight" {
            let progress = Double(ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SHELF_FLIGHT"] ?? "") ?? 0.5
            ShelfFlight.shared.freeze(ShelfRecord(title: state.title, artist: state.artist, videoId: nil,
                                                  artworkURL: "", addedAt: .now),
                                      artwork: state.artwork, at: progress)
        }
        func render(to path: String) {
            let content = ZStack(alignment: .top) {
                VinylView(state: state, history: history, commands: controller, onBrowse: {},
                          onChangeMode: { _ in }, initialDrop: view.hasPrefix("drop") ? dropped : nil)
                if view.hasPrefix("queue") {
                    QueueCrateView(state: state, commands: controller, initialPull: pull,
                                   onClose: {}, onPlay: { _, _ in })
                        .frame(width: size.width, height: size.height - 88) // above the bottom bar
                }
            }
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            if let cg = renderer.cgImage {
                try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: path))
            }
        }
        // VINYL33_SNAPSHOT_FILM = a folder: the crate's trick (VINYL33_SNAPSHOT_TRICK =
        // shuffle | loop | unloop | clip | unclip) as 30 fps frames.
        let env = ProcessInfo.processInfo.environment
        if let folder = env["VINYL33_SNAPSHOT_FILM"], view.hasPrefix("queue") {
            let end = CrateModel.debugFilmLength(env["VINYL33_SNAPSHOT_TRICK"] ?? "shuffle")
            var frame = 0
            var time = -0.2
            while time <= end {
                CrateModel.debugClock = max(time, 0)
                render(to: (folder as NSString).appendingPathComponent(String(format: "f%03d.png", frame)))
                frame += 1
                time += 1.0 / 30
            }
        } else {
            render(to: path)
        }
        NSApp.terminate(nil)
    }
}
