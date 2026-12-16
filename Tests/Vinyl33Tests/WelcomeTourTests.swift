import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

// MARK: - Who gets it

@MainActor
@Suite struct WelcomeTourMemoryTests {
    private let memory = WelcomeTourMemory(defaults: WhatsNewFiles.scratchDefaults())

    private func launch(usedBefore: Bool) -> WelcomeTour {
        let tour = WelcomeTour(state: PlayerState(), memory: memory)
        tour.start(usedBefore: usedBefore)
        return tour
    }

    @Test func someoneNewIsDueItUntilTheyveSeenIt() {
        #expect(launch(usedBefore: false).isDue)
        // They quit before their first song: by now the app has been used.
        #expect(launch(usedBefore: true).isDue)
        memory.keep(.seen)
        #expect(!launch(usedBefore: false).isDue)
    }

    @Test func someoneFromBeforeNeverGetsItByItself() {
        #expect(!launch(usedBefore: true).isDue)
        #expect(memory.status == .seen)
        #expect(!launch(usedBefore: false).isDue)
    }

    /// For everyone who's seen it, a launch is one look at the defaults.
    @Test func onceSeenNothingElseIsAsked() {
        memory.keep(.seen)
        var asked = false
        let tour = WelcomeTour(state: PlayerState(), memory: memory)
        tour.start(usedBefore: { asked = true; return false }())
        #expect(!asked && tour.isIdle)
    }

    @Test func theMenuItemIsByWhatsNew() throws {
        let app = try #require(MainMenu.build().main.items.first?.submenu)
        let item = try #require(app.items.firstIndex { $0.title == "Welcome Tour" })
        #expect(app.items[item - 1].title == "What's New")
        #expect(app.items[item].action == #selector(AppDelegate.showWelcomeTour(_:)))
    }

    /// Where the last note and Skip tour's tooltip say it is.
    @Test func itsWhereTheTourSaysItIs() throws {
        let menu = try #require(MainMenu.build().main.items.first), app = try #require(menu.submenu)
        #expect(menu.title == TourAgain.menu)
        #expect(app.items.contains { $0.title == TourAgain.item })
        let way = "See this tour again from the menu bar: Vinyl 33⅓ > Welcome Tour."
        #expect(TourAgain.plain == way)
        #expect(TourAgain.text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "**", with: "") == way)
    }
}

// MARK: - Where the note goes

@Suite struct TourNotePlaceTests {
    /// The tallest: the last one.
    private static let note = CGSize(width: 292, height: 225)
    static let windows = [(900, 580), (1000, 620), (1280, 720), (1280, 800), (1512, 945), (1920, 1080), (2560, 1440), (1000, 1300)]
        .map { CGSize(width: $0.0, height: $0.1) }

    /// Controls of every size, everywhere in the window.
    @Test(arguments: windows) func neverOnTheControlNorOutOfTheWindow(window: CGSize) {
        let room = CGRect(origin: .zero, size: window)
        // As big as the deck draws it.
        let sleeve = min(window.height * 0.7, window.width * 0.44)
        for size in [CGSize(width: 28, height: 28), CGSize(width: 280, height: 28), CGSize(width: 66, height: 66),
                     CGSize(width: sleeve, height: sleeve)] {
            for x in stride(from: 0, through: window.width - size.width, by: 37) {
                // (The big one is the sleeve: it's on the left.)
                if size.height > 300, x > window.width * 0.12 { continue }
                for y in stride(from: 0, through: window.height - size.height, by: 29) {
                    let box = CGRect(origin: CGPoint(x: x, y: y), size: size)
                    for side in [TourNotePlace.Side.right, .left, .above, .below] {
                        let note = TourNotePlace.frame(of: Self.note, beside: box, side: side, in: window)
                        guard room.contains(note), !note.intersects(box) else {
                            Issue.record("\(note) beside \(box) in \(window)")
                            return
                        }
                    }
                }
            }
        }
    }

    @Test(arguments: windows) func onTheWallItsClearOfTheSleeve(window: CGSize) {
        let wall = WallLayout(size: window)
        let side = WallLayout.centreSize * wall.scale
        let sleeve = CGRect(x: window.width / 2 - side / 2, y: window.height * 0.45 - side / 2, width: side, height: side)
        let note = TourNotePlace.onWall(Self.note, in: window)
        #expect(CGRect(origin: .zero, size: window).contains(note))
        #expect(!note.intersects(sleeve))
    }

    @Test func aTurnedSleeveKeepsItsShape() throws {
        let turn = CGAffineTransform(rotationAngle: -3.5 * .pi / 180)
        let spot = try #require(TourSpot(
            topLeft: CGPoint(x: -100, y: -100).applying(turn), topRight: CGPoint(x: 100, y: -100).applying(turn),
            bottomLeft: CGPoint(x: -100, y: 100).applying(turn), shape: .rounded(6)))
        #expect(abs(spot.size.width - 200) < 0.01 && abs(spot.size.height - 200) < 0.01)
        #expect(abs(spot.tilt * 180 / .pi + 3.5) < 0.01)
        #expect(spot.box.width > 200)
        #expect(spot.contains(CGPoint(x: -97, y: -90).applying(turn)))
        #expect(!spot.contains(CGPoint(x: spot.box.minX + 1, y: spot.box.minY + 1)))
    }

    /// One control's outline can turn into any other's.
    @Test func everyOutlineHasTheSamePieces() {
        func pieces(_ path: CGPath) -> [CGPathElementType] {
            var all: [CGPathElementType] = []
            path.applyWithBlock { all.append($0.pointee.type) }
            return all
        }
        let sleeve = TourSpot(center: .zero, size: CGSize(width: 400, height: 400), corner: 6, tilt: -0.06)
        let pill = TourSpot(center: .zero, size: CGSize(width: 28, height: 28), corner: 14)
        #expect(pieces(sleeve.outline(grown: 3)) == pieces(pill.outline(grown: 3)))
        #expect(pieces(sleeve.band(from: -11, to: 19)) == pieces(pill.band(from: -11, to: 19)))
    }
}

// MARK: - On the real deck

/// The whole window, never on screen (`TourRig`).
@MainActor
@Suite(.serialized) struct WelcomeTourTests {
    /// At the first stop, its note up.
    private func touring(_ rig: TourRig) async throws -> TourView {
        try await rig.play()
        rig.tour.begin()
        try await noteUp(rig)
        return try #require(rig.view)
    }

    private func noteUp(_ rig: TourRig) async throws {
        #expect(try await rig.wait { rig.tour.stop != nil && rig.view?.isNoteUp == true })
    }

    private func gone(_ rig: TourRig) async throws {
        #expect(try await rig.wait { rig.tour.isIdle && rig.view == nil })
    }

    /// Nothing comes, though it's had the time to.
    private func staysAway(_ rig: TourRig) async throws {
        try await rig.settle(WelcomeTour.Pace.settle + 1)
        #expect(!rig.tour.isShown)
    }

    // MARK: By itself

    @Test func comesByItselfOnceAfterTheFirstSong() async throws {
        let rig = TourRig(still: true, song: false)
        rig.tour.start(usedBefore: false)
        try await staysAway(rig) // YouTube Music is up, nothing has played
        (rig.state.title, rig.state.artist) = ("Slow Rotation", "Nova Lane")
        try await rig.play()
        #expect(try await rig.wait { rig.tour.isOn })
        // Seen once the first note is there, not before.
        if rig.tour.stop == nil { #expect(rig.memory.status == .due) }
        try await noteUp(rig)
        #expect(rig.memory.status == .seen)
        rig.tour.end()
        try await gone(rig)
        try await staysAway(rig)
    }

    @Test func neverByItselfForSomeoneFromBefore() async throws {
        let rig = TourRig(still: true)
        rig.tour.start(usedBefore: true)
        try await rig.play()
        try await staysAway(rig)
        // The menu still does.
        rig.tour.begin()
        try await noteUp(rig)
        rig.tour.closeAtOnce()
    }

    @Test func waitsForWhateverIsOpen() async throws {
        let rig = TourRig(still: true)
        rig.tour.start(usedBefore: false)
        rig.dialog = true
        try await rig.play()
        try await staysAway(rig)
        rig.dialog = false
        rig.tour.deckHas(.init(upNext: true), coverAway: false)
        try await staysAway(rig)
        rig.tour.deckHas(.init(slip: true), coverAway: false)
        try await staysAway(rig)
        rig.tour.deckHas(.init(), coverAway: true)
        try await staysAway(rig)
        rig.isFull = false
        rig.tour.deckHas(.init(), coverAway: false)
        try await staysAway(rig)
        rig.isFull = true
        rig.tour.evaluate()
        #expect(try await rig.wait { rig.tour.stop != nil })
        rig.tour.closeAtOnce()
    }

    @Test func waitsForTheWallAndWhatsNew() async throws {
        let rig = TourRig(still: true)
        rig.wall.bringUp()
        #expect(try await rig.wait { rig.wall.isShown })
        rig.tour.start(usedBefore: false)
        try await rig.play()
        if rig.wall.isShown { // (a song starting may send it away)
            try await staysAway(rig)
            rig.wall.sendAway()
        }
        var feature = WhatsNewFeature(version: "1.1.12", title: "Welcome tour", text: "")
        feature.action = .welcomeTour
        #expect(try await rig.wait { !rig.wall.isUp })
        rig.whatsNew.show([feature])
        try await staysAway(rig)
        // Its "Show me" starts it, once the crate is out of the way.
        rig.whatsNew.showMe()
        #expect(try await rig.wait { rig.tour.stop != nil })
        #expect(!rig.whatsNew.isShown)
        rig.tour.closeAtOnce()
    }

    // MARK: Its stops

    @Test func allOfThemInOrderThenTheDeckAgain() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        let before = (rig.state.isPlaying, rig.state.title, rig.state.position)
        #expect(TourStop.allCases == [.cover, .like, .lyrics, .upNext, .keep, .shelf, .looks, .sizes, .wall])
        for stop in TourStop.allCases {
            #expect(rig.tour.stop == stop)
            #expect(rig.tour.count == (stop.rawValue + 1, 9))
            #expect(rig.tour.isLast == (stop == .wall))
            #expect(LikeHeartDebug.shared.isPointedOut == (stop == .like))
            if stop == .wall {
                // The real one, with music playing.
                #expect(try await rig.wait { rig.wall.isShown })
                #expect(rig.state.isPlaying)
            } else {
                #expect(!rig.wall.isUp)
            }
            rig.tour.next()
        }
        #expect(!rig.tour.isOn)
        try await gone(rig)
        #expect(try await rig.wait { !rig.wall.isUp })
        #expect((rig.state.isPlaying, rig.state.title, rig.state.position) == before)
    }

    @Test func signedOutSkipsTheHeart() async throws {
        let rig = TourRig(still: true, like: .unavailable)
        _ = try await touring(rig)
        #expect(rig.tour.stops == [.cover, .lyrics, .upNext, .keep, .shelf, .looks, .sizes, .wall])
        rig.tour.next()
        #expect(rig.tour.stop == .lyrics && rig.tour.count == (2, 8))
        rig.tour.back()
        #expect(rig.tour.stop == .cover)
        // Signed in meanwhile: it's one of them again.
        rig.state.likeStatus = .indifferent
        #expect(try await rig.wait { rig.tour.count == (1, 9) })
        rig.tour.next()
        #expect(rig.tour.stop == .like)
        // And out again, on it: on to the next.
        rig.state.likeStatus = .unavailable
        #expect(try await rig.wait { rig.tour.stop == .lyrics })
        rig.tour.closeAtOnce()
    }

    @Test func tooFewCoversSkipsTheWall() async throws {
        let rig = TourRig(covers: 3, still: true)
        _ = try await touring(rig)
        #expect(rig.tour.count == (1, 8))
        while rig.tour.isOn, !rig.tour.isLast { rig.tour.next() }
        #expect(rig.tour.stop == .sizes)
        rig.tour.next()
        #expect(!rig.tour.isOn && !rig.wall.isUp)
    }

    /// The last note there is, and no other, says where the tour is.
    @Test(arguments: [36, 3]) func onlyTheLastNoteSaysWhereToFindItAgain(covers: Int) async throws {
        for size in [CGSize(width: 1280, height: 720), CGSize(width: 900, height: 580)] {
            let rig = TourRig(size: size, covers: covers, still: true)
            let view = try await touring(rig)
            let last: TourStop = covers == 3 ? .sizes : .wall
            #expect(rig.tour.stops.last == last)
            while rig.tour.isOn {
                try await noteUp(rig)
                let note = try #require(view.shown), stop = try #require(rig.tour.stop)
                #expect(note.stop == stop)
                #expect((note.again != nil) == (stop == last), "\(stop)")
                #expect(note.spoken.contains(TourAgain.spoken) == (stop == last), "\(stop)")
                #expect(view.paper.height < 225)
                try check(rig, view)
                rig.tour.next()
            }
        }
    }

    @Test func aControlOutOfTheWindowIsSkipped() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        rig.tour.corner(0, of: .looks, shape: .capsule, at: CGPoint(x: 1270, y: 40))
        rig.tour.corner(1, of: .looks, shape: .capsule, at: CGPoint(x: 1306, y: 40))
        rig.tour.corner(2, of: .looks, shape: .capsule, at: CGPoint(x: 1270, y: 76))
        #expect(try await rig.wait { rig.tour.count == (1, 8) })
        #expect(!rig.tour.stops.contains(.looks))
        rig.tour.closeAtOnce()
    }

    /// The bar's own pills too, and one of them going while it's lit.
    @Test func lyricsAndTheShelfAreSkippedWhenTheyreNotThere() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        rig.tour.gone(.lyrics)
        #expect(try await rig.wait { rig.tour.count == (1, 8) })
        rig.tour.next()
        rig.tour.next()
        #expect(rig.tour.stop == .upNext && rig.tour.count == (3, 8))
        rig.tour.next()
        rig.tour.next()
        #expect(rig.tour.stop == .shelf && rig.tour.count == (5, 8))
        rig.tour.gone(.shelf)
        #expect(try await rig.wait { rig.tour.stop == .looks && rig.tour.count == (5, 7) })
        rig.tour.closeAtOnce()
    }

    /// From the menu with nothing playing: the empty deck comes up for it.
    @Test func withNoSongItShowsWhatTheresToShow() async throws {
        let rig = TourRig(still: true, song: false)
        try await rig.settle(0.1)
        rig.tour.begin()
        try await noteUp(rig)
        #expect(rig.tour.stops.contains(.cover) && rig.tour.stops.contains(.sizes))
        rig.tour.end()
        try await gone(rig)
    }

    // MARK: Keys and clicks

    @Test func keys() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        let tour = rig.tour
        #expect(tour.press(36) && tour.stop == .like)   // return
        #expect(tour.press(124) && tour.stop == .lyrics) // →
        #expect(tour.press(123) && tour.stop == .like)  // ←
        #expect(tour.press(124, isRepeat: true) && tour.stop == .like) // held down: one step
        #expect(!tour.press(37, modifiers: .command))   // ⌘L goes to its menu
        #expect(!tour.press(124, modifiers: .command) && tour.stop == .like)
        #expect(!tour.press(48) && !tour.press(49))     // tab and space: the note's buttons
        #expect(tour.press(11) && tour.stop == .like)   // a letter goes nowhere
        #expect(tour.press(123) && tour.press(123) && tour.stop == .cover) // no further back
        #expect(tour.press(53) && !tour.isOn)           // esc
        #expect(!tour.press(36))                        // over: the keys are the deck's again
        try await gone(rig)
    }

    @Test func clicks() async throws {
        let rig = TourRig(still: true)
        let view = try await touring(rig)
        let spot = try #require(rig.tour.spot)
        // The dimmed deck: taken, and nothing comes of it.
        for point in [CGPoint(x: 5, y: 300), CGPoint(x: 60, y: 680), CGPoint(x: 470, y: 25), CGPoint(x: 1260, y: 700)] {
            #expect(view.hitTest(point) === view)
            view.clicked(point)
            #expect(rig.tour.stop == .cover)
        }
        // The note's margins too, and its buttons are its own.
        #expect(view.hitTest(CGPoint(x: view.paper.minX + 40, y: view.paper.maxY - 30)) !== nil)
        view.clicked(CGPoint(x: view.paper.midX, y: view.paper.minY + 10))
        #expect(rig.tour.stop == .cover)
        // The lit control goes on.
        #expect(view.hitTest(spot.center) === view)
        view.clicked(spot.center)
        #expect(rig.tour.stop == .like)
        // Over: clicks go through.
        rig.tour.end()
        #expect(view.hitTest(spot.center) == nil)
        try await gone(rig)
    }

    // MARK: Where things are

    /// The thin line round the control, as it lies in the window's layers.
    private func line(in view: TourView) -> CAShapeLayer? {
        func find(_ layer: CALayer) -> CAShapeLayer? {
            if let shape = layer as? CAShapeLayer, shape.strokeColor != nil { return shape }
            return (layer.sublayers ?? []).lazy.compactMap { find($0) }.first
        }
        return view.subviews.compactMap(\.layer).lazy.compactMap { find($0) }.first
    }

    private func check(_ rig: TourRig, _ view: TourView) throws {
        let window = CGRect(origin: .zero, size: rig.hosting.bounds.size)
        #expect(view.frame.size == window.size)
        #expect(window.contains(view.paper), "\(String(describing: rig.tour.stop)) \(window.size)")
        guard let spot = rig.tour.spot else { return }
        #expect(!view.paper.intersects(spot.box), "\(String(describing: rig.tour.stop)) \(window.size)")
        // The light lies on the control: the same way up and in the same place.
        let drawnLine = try #require(line(in: view)), box = try #require(drawnLine.path?.boundingBoxOfPath)
        let layer = try #require(rig.hosting.layer)
        let drawn = drawnLine.convert(box, to: layer)
        let wanted = rig.hosting.convertToLayer(spot.outline(grown: 3).boundingBoxOfPath)
        for (a, b) in [(drawn.minX, wanted.minX), (drawn.minY, wanted.minY), (drawn.maxX, wanted.maxX), (drawn.maxY, wanted.maxY)] {
            #expect(abs(a - b) < 0.5, "\(drawn) \(wanted)")
        }
    }

    @Test(arguments: [CGSize(width: 900, height: 580), CGSize(width: 1280, height: 720), CGSize(width: 1512, height: 945),
                      CGSize(width: 1000, height: 1200), CGSize(width: 2560, height: 1440)])
    func noteAndLightAtEverySize(size: CGSize) async throws {
        let rig = TourRig(size: size, still: true)
        let view = try await touring(rig)
        #expect(rig.tour.count.of == 9)
        while rig.tour.isOn {
            try await noteUp(rig)
            try check(rig, view)
            rig.tour.next()
        }
    }

    @Test func followsTheWindowAsItsResized() async throws {
        let rig = TourRig(still: true)
        let view = try await touring(rig)
        for size in [CGSize(width: 900, height: 580), CGSize(width: 1600, height: 1000), CGSize(width: 1280, height: 720)] {
            let before = rig.tour.spot
            rig.resize(to: size)
            #expect(try await rig.wait { rig.tour.size == size && rig.tour.spot != before })
            try await rig.settle(0.2)
            #expect(rig.tour.stop == .cover)
            try check(rig, view)
        }
        rig.tour.closeAtOnce()
    }

    /// The bar's pills shift, and the shelf's gains its label, with the width.
    @Test func thePillsAtEveryWidth() async throws {
        let rig = TourRig(size: CGSize(width: 900, height: 580), still: true)
        let view = try await touring(rig)
        var shelves: Set<Int> = []
        for stop in [TourStop.lyrics, .upNext, .keep, .shelf] {
            while rig.tour.isOn, rig.tour.stop != stop { rig.tour.next() }
            try await noteUp(rig)
            for width in stride(from: 900.0, through: 2500, by: 200) {
                let size = CGSize(width: width, height: max(580, (width * 0.6).rounded()))
                rig.resize(to: size)
                #expect(try await rig.wait { rig.tour.size == size })
                try await rig.settle(0.15)
                #expect(rig.tour.stop == stop)
                try check(rig, view)
                if stop == .shelf { shelves.insert(Int(rig.tour.spot?.size.width ?? 0)) }
            }
        }
        #expect(shelves.count == 2, "\(shelves)") // with its label and without
        rig.tour.closeAtOnce()
    }

    // MARK: Ending

    @Test func shrunkOrFlippedAwayItsGoneAtOnce() async throws {
        for flip in [false, true] {
            let rig = TourRig(still: true)
            _ = try await touring(rig)
            // The mini player, pill and notch; YouTube Music.
            if flip { rig.tour.deckIsUp(false) } else { rig.tour.closeAtOnce() }
            #expect(rig.tour.isIdle)
            #expect(rig.state.isPlaying)
            try await gone(rig)
        }
    }

    @Test func aPanelOrTheWallOpeningEndsIt() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        rig.tour.deckHas(.init(upNext: true), coverAway: false)
        #expect(!rig.tour.isOn)
        rig.tour.deckHas(.init(), coverAway: false)
        try await gone(rig)
        rig.tour.begin()
        try await noteUp(rig)
        rig.wall.forceShow() // ⇧⌘W
        #expect(try await rig.wait { rig.wall.isShown && !rig.tour.isOn })
        rig.wall.sendAway()
        try await gone(rig)
    }

    @Test func leavingInTheMiddleOfTheWallTakesItAlong() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        while rig.tour.isOn, rig.tour.stop != .wall { rig.tour.next() }
        rig.tour.end() // still on its way up
        #expect(try await rig.wait { !rig.wall.isUp })
        try await gone(rig)
        #expect(!rig.wall.isShown)
    }

    @Test func backFromTheWallAndOnAgain() async throws {
        let rig = TourRig(still: true)
        _ = try await touring(rig)
        while rig.tour.isOn, rig.tour.stop != .wall { rig.tour.next() }
        #expect(try await rig.wait { rig.wall.isShown })
        rig.tour.back()
        #expect(rig.tour.stop == .sizes)
        #expect(try await rig.wait { !rig.wall.isShown })
        #expect(rig.tour.isOn)
        rig.tour.next()
        #expect(try await rig.wait { rig.wall.isShown })
        #expect(rig.tour.isOn && rig.tour.stop == .wall)
        rig.tour.end()
        #expect(try await rig.wait { !rig.wall.isUp })
    }

    /// No view, layer, animation, task, key monitor or record of where
    /// things were.
    @Test func nothingStaysBehind() async throws {
        let rig = TourRig()
        try await rig.play()
        try await rig.settle(1)
        let layers = rig.layerCount(), views = rig.hosting.subviews.count
        weak var view: TourView?
        rig.tour.begin()
        try await noteUp(rig)
        view = rig.view
        #expect(view != nil && rig.layerCount() > layers)
        rig.tour.next() // in the middle of a glide
        rig.tour.end()
        try await gone(rig)
        #expect(try await rig.wait { view == nil })
        #expect(try await rig.wait { rig.layerCount() == layers && rig.hosting.subviews.count == views })
        #expect(rig.tour.spots.isEmpty && rig.tour.stage == nil)
        #expect(!LikeHeartDebug.shared.isPointedOut)
        // And again, from the start.
        rig.tour.begin()
        try await noteUp(rig)
        #expect(rig.tour.stop == .cover)
        rig.tour.closeAtOnce()
        try await gone(rig)
    }

    /// Closed, the deck is drawn as if there were no tour at all.
    @Test func closedItChangesNoPixel() async throws {
        let state = PlayerState()
        (state.title, state.artist, state.isPlaying, state.likeStatus) = ("Slow Rotation", "Nova Lane", false, .indifferent)
        // Paused and run out: nothing moves between two draws.
        (state.position, state.duration, state.fetchedAt) = (332, 332, .distantPast)
        state.artwork = WhatsNewRenderTests.cover
        let history = HistoryStore()
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)), history: history)
        func draw(_ tour: WelcomeTour?) throws -> Data {
            var deck = VinylView(state: state, history: history, commands: controller, onBrowse: {}, onChangeMode: { _ in })
            deck.tour = tour
            let renderer = ImageRenderer(content: deck.frame(width: 1280, height: 720).environment(\.colorScheme, .dark))
            // (As a picture: the raw rows have leftovers between them.)
            return try #require(renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        }
        _ = try draw(nil) // the pressing's texture settles
        try await Task.sleep(for: .milliseconds(700))
        // (The first draws differ by a shade here and there, tour or no tour.)
        var without = try draw(nil)
        for _ in 0..<10 {
            let again = try draw(nil)
            if again == without { break }
            without = again
        }
        #expect(try draw(nil) == without)
        #expect(try draw(WelcomeTour(state: state, memory: WelcomeTourMemory(defaults: WhatsNewFiles.scratchDefaults()))) == without)
    }

    // MARK: Moving

    private func animations(in view: TourView) -> [String: CAAnimation] {
        var all: [String: CAAnimation] = [:]
        func look(_ layer: CALayer) {
            for key in layer.animationKeys() ?? [] { all[key] = layer.animation(forKey: key) }
            if let mask = layer.mask { look(mask) }
            (layer.sublayers ?? []).forEach(look)
        }
        view.subviews.compactMap(\.layer).forEach(look)
        return all
    }

    @Test func breathesAndGlides() async throws {
        let rig = TourRig()
        let view = try await touring(rig)
        let breath = try #require(animations(in: view)["breath"] as? CABasicAnimation)
        #expect(breath.repeatCount == .infinity && breath.autoreverses)
        rig.tour.next()
        let gliding = animations(in: view)
        for key in ["path", "shadowPath", "breath"] { #expect(gliding[key] != nil, "\(key)") }
        rig.tour.closeAtOnce()
    }

    @Test func withReduceMotionItDoesNeither() async throws {
        let rig = TourRig(still: true)
        let view = try await touring(rig)
        for _ in 0..<3 {
            for key in animations(in: view).keys { #expect(key == "note", "\(key)") } // its fade
            rig.tour.next()
        }
        rig.tour.closeAtOnce()
    }
}
