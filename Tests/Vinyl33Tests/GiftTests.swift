import AppKit
import Testing
import WebKit
@testable import Vinyl33

// MARK: - Pressing one

@MainActor @Suite struct GiftPressTests {
    @Test func startsWithTheMixtapesNameAndWhoSentTheLastOne() {
        let defaults = WhatsNewFiles.scratchDefaults(), clipboard = GiftSamples.clipboard()
        let first = GiftSamples.press(GiftSamples.mei, defaults: defaults, clipboard: clipboard)
        #expect(first.label == "Songs for the night bus" && first.to.isEmpty && first.from.isEmpty && first.note.isEmpty)
        first.from = "Lena"
        #expect(GiftSamples.press(GiftSamples.mei, defaults: defaults).from.isEmpty) // not until one's pressed
        first.press()
        #expect(GiftSamples.press(GiftSamples.mei, defaults: defaults).from == "Lena")
    }

    @Test func pressingCopiesTheLink() throws {
        let clipboard = GiftSamples.clipboard()
        let press = GiftSamples.press(GiftSamples.mei, clipboard: clipboard)
        (press.to, press.from, press.note) = ("Mei", "Lena", GiftSamples.mei.card.note)
        #expect(press.canPress && !press.isCopied && press.told == "All 8 songs go with it")
        #expect(GiftSamples.press(GiftSamples.chinese).told == "Both songs go with it")
        press.press()
        #expect(press.isCopied)
        let link = try #require(clipboard.string(forType: .string).flatMap(URL.init))
        #expect(GiftLink.read(link) == .success(GiftSamples.mei))
        // Changed afterwards: that link isn't it any more.
        press.to = "May"
        #expect(!press.isCopied)
    }

    @Test func whatsWrittenStopsWhereTheRoomDoes() {
        let press = GiftSamples.press(GiftSamples.mei)
        press.label = String(repeating: "a", count: 99)
        press.to = String(repeating: "b", count: 99)
        press.from = String(repeating: "c", count: 99)
        press.note = String(repeating: "d", count: 999)
        #expect(press.label.count == Gift.Room.label && press.to.count == Gift.Room.name)
        #expect(press.from.count == Gift.Room.name && press.note.count == Gift.Room.note)
    }

    @Test func tellsHowManySongsGo() async {
        #expect(GiftSamples.press(GiftSamples.long(1)).told == "1 song goes with it")
        let long = GiftSamples.press(GiftSamples.long(38))
        #expect(long.told == "Only the first 30 of its 38 songs fit in a link.")
        #expect(long.gift.songs.count == 30)
        let gaps = GiftSamples.press(GiftSamples.long(10), missing: [2, 7])
        #expect(gaps.told == "2 of its 10 songs couldn't be found on YouTube Music, so 8 go.")
        let both = GiftSamples.press(GiftSamples.long(38), missing: [2])
        #expect(both.told == "Only the first 30 of its 38 songs fit in a link. 1 of those couldn't be found on YouTube Music, so 29 go.")
        // Long names take room from the songs: it still adds up, and one that
        // isn't found past the last that fits isn't counted.
        var wordy = GiftSamples.long(38)
        for index in wordy.songs.indices { wordy.songs[index].title = GiftSamples.han(12, index) }
        let names = GiftSamples.press(wordy, missing: [2, 29])
        let before = names.gift.songs.count
        (names.to, names.from, names.note) = (GiftSamples.han(60, 101), GiftSamples.han(60, 102), GiftSamples.han(140, 103))
        let going = names.gift.songs.count, all = wordy.songs
        #expect(before == 28 && going > 3 && going < 28)
        #expect(names.gift.songs.last == all[going]) // (one before it wasn't found)
        #expect(names.told == "Only the first \(going + 1) of its 38 songs fit in a link. 1 of those couldn't be found on YouTube Music, so \(going) go.")
        (names.to, names.from, names.note) = ("", "", "")
        #expect(names.gift.songs.count == before && names.notFound == 2)
        let none = GiftSamples.press(GiftSamples.long(2), missing: [0, 1])
        #expect(!none.canPress)
        none.press()
        #expect(!none.isCopied)
    }

    @Test func looksUpSongsSavedWithoutTheirVideo() async {
        let press = GiftSamples.press(GiftSamples.long(6), missing: [1, 4])
        #expect(press.notFound == 2)
        let song = GiftSamples.long(6).songs[1]
        await press.findMissing { title, _ in title == song.title ? "foundfound1" : nil }
        #expect(!press.isLooking && press.notFound == 1)
        #expect(press.gift.songs.map(\.title) == GiftSamples.long(6).songs.enumerated().filter { $0.offset != 4 }.map(\.element.title))
        #expect(press.gift.songs[1].videoId == "foundfound1")
    }

    @Test func aSongAndAnAlbumGoTheSameWay() async throws {
        let song = GiftSamples.press(GiftSamples.song())
        #expect(song.label == "Night Bus Home" && song.told == "1 song goes with it" && song.canPress)
        #expect(song.gift.songs == [GiftSamples.mei.songs[1]])
        let album = GiftSamples.press(GiftSamples.album(GiftSamples.long(12)))
        #expect(album.label == "Last Stop" && album.told == "All 12 songs go with it")
        // Missing their videos: looked up, else left out and said so.
        let lost = GiftSamples.press(GiftSamples.song(missing: true))
        await lost.findMissing { _, _ in nil }
        #expect(lost.told == "This song couldn't be found on YouTube Music, so there's nothing to press." && !lost.canPress)
        await lost.findMissing { _, _ in "foundfound1" }
        #expect(lost.told == "1 song goes with it" && lost.gift.songs.map(\.videoId) == ["foundfound1"])
        #expect(GiftSamples.press(GiftSamples.album(GiftSamples.long(10), missing: [2, 7])).told
            == "2 of its 10 songs couldn't be found on YouTube Music, so 8 go.")
    }

    @Test func aLongNameIsShortenedWhereItMakesSense() {
        #expect(Gift.named("Paper Lanterns (2011 Remastered Version)") == "Paper Lanterns")
        #expect(Gift.named("Paper Lanterns - Live at the Harbour Hall") == "Paper Lanterns")
        #expect(Gift.named("Low Tide (Demo)") == "Low Tide (Demo)") // there's room
        #expect(Gift.named("The very last night bus home from town") == "The very last night bus home")
        #expect(Gift.named("深夜巴士") == "深夜巴士")
        #expect(Gift.named(String(repeating: "a", count: 99)).count == Gift.Room.label)
    }

    /// What search gives back is checked like anything else.
    @Test func aBadFindIsLeftOut() async {
        let press = GiftSamples.press(GiftSamples.long(3), missing: [0])
        await press.findMissing { _, _ in "');alert(1)" }
        #expect(press.notFound == 1 && press.gift.songs.count == 2)
    }
}

// MARK: - Coming in

@MainActor @Suite(.serialized) struct GiftPostTests {
    private func url(_ gift: Gift) throws -> URL { try #require(URL(string: GiftLink.appLink(for: gift))) }

    private func rig() async throws -> TourRig {
        let rig = TourRig(size: CGSize(width: 900, height: 580), covers: 4, still: true)
        rig.state.isPlaying = true
        return rig
    }

    @Test func oneThatOpenedTheAppWaitsForTheWindow() async throws {
        let rig = try await rig()
        #expect(rig.gifts.receive([try url(GiftSamples.mei)]))
        #expect(rig.gifts.arrival == nil && rig.gifts.waiting.count == 1)
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        #expect(rig.gifts.arrival?.gift == GiftSamples.mei)
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle && rig.mailer == nil })
    }

    @Test func itWaitsItsTurnBehindTheTourADialogAndASmallWindow() async throws {
        let rig = try await rig()
        rig.gifts.start()
        rig.tour.begin()
        #expect(try await rig.wait { rig.tour.isShown })
        rig.gifts.receive([try url(GiftSamples.mei)])
        try await rig.settle(0.8)
        #expect(rig.gifts.arrival == nil)
        rig.dialog = true
        rig.tour.closeAtOnce()
        try await rig.settle(0.8)
        #expect(rig.gifts.arrival == nil)
        (rig.dialog, rig.isFull) = (false, false)
        try await rig.settle(0.8)
        #expect(rig.gifts.arrival == nil)
        rig.isFull = true
        #expect(try await rig.wait { rig.gifts.arrival != nil })
        // And now they wait for it.
        #expect(rig.tour.isInterrupted() && rig.whatsNew.isInterrupted() && rig.wall.isBlocked())
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle })
        #expect(!rig.tour.isInterrupted() && !rig.wall.isBlocked())
    }

    @Test func itWaitsItsTurnBehindWhatsNew() async throws {
        let rig = try await rig()
        rig.whatsNew.deckIsUp(true)
        rig.whatsNew.show([WhatsNewFeature(version: "1.1.12", title: "Something", text: "Something new.")])
        #expect(try await rig.wait { rig.whatsNew.isShown })
        rig.gifts.start()
        rig.gifts.receive([try url(GiftSamples.mei)])
        try await rig.settle(0.8)
        #expect(rig.gifts.arrival == nil && rig.whatsNew.isShown)
        rig.whatsNew.close()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        #expect(!rig.whatsNew.isShown)
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle })
    }

    @Test func nothingPlaysUntilPlayIsPressed() async throws {
        let rig = try await rig()
        var played: [ShelfRecord] = []
        rig.gifts.play = { played.append($0) }
        rig.gifts.receive([try url(GiftSamples.mei)])
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        rig.gifts.playArrival() // still in its mailer
        #expect(played.isEmpty && rig.state.isPlaying)
        // Return pulls the tab, then plays.
        #expect(rig.gifts.press(36))
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
        #expect(played.isEmpty)
        #expect(rig.gifts.press(36))
        #expect(played.map(\.title) == ["Songs for the night bus"] && played.first?.gift == GiftSamples.mei.card)
        #expect(rig.gifts.wasPlayed)
        #expect(try await rig.wait { rig.gifts.isIdle })
    }

    /// Saved before anything is done with it, whatever is done with it then.
    @Test func savedTheMomentItLandsAndOnlyOnce() async throws {
        let rig = try await rig()
        rig.gifts.start()
        for round in 0..<3 {
            rig.gifts.receive([try url(GiftSamples.mei)])
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
            #expect(rig.shelf.friends.map(\.gift) == [GiftSamples.mei.card] && rig.shelf.records.isEmpty)
            #expect(rig.gifts.arrival?.isSaved == true)
            #expect(rig.shelf.friends.first?.sealed == (round < 2 ? true : nil)) // closed before it was opened: still sealed
            if round == 1 {
                rig.gifts.arrival?.pull()
                #expect(rig.shelf.friends.first?.sealed == nil) // closed half way through, it's open
            }
            #expect(rig.gifts.press(53)) // esc
            #expect(try await rig.wait { rig.gifts.isIdle })
        }
        #expect(rig.shelf.friends.count == 1)
    }

    /// The app can be quit while one waits its turn.
    @Test func savedWhileItStillWaits() throws {
        let store = ShelfStore(folder: nil, checksAlbums: false), gifts = GiftPost(store: store)
        gifts.receive([try url(GiftSamples.mei), try url(GiftSamples.chinese), try url(GiftSamples.mei)])
        #expect(gifts.arrival == nil && store.friends.map(\.title) == ["Songs for the night bus", "深夜巴士"])
        #expect(store.friends.allSatisfy { $0.sealed == true })
    }

    /// "Open the parcel again", or a sealed one clicked on the shelf.
    @Test func itsParcelIsOpenedFromTheShelf() async throws {
        let rig = try await rig()
        rig.gifts.start()
        rig.shelf.receive(GiftSamples.mei)
        let record = try #require(rig.shelf.friends.first)
        for sealed in [true, nil] {
            #expect(rig.shelf.friends.first?.sealed == sealed)
            rig.gifts.open(record)
            #expect(rig.gifts.arrival?.gift == GiftSamples.mei && rig.gifts.arrival?.parcel.isFromShelf == true)
            rig.gifts.open(record) // twice
            rig.gifts.receive([try url(GiftSamples.mei)]) // and its link
            #expect(rig.gifts.waiting.isEmpty)
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
            rig.gifts.arrival?.pull()
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
            rig.gifts.close()
            #expect(try await rig.wait { rig.gifts.isIdle })
        }
        #expect(rig.shelf.friends.count == 1 && rig.shelf.friends.first?.addedAt == record.addedAt)
        rig.gifts.open(GiftSamples.mixtape(GiftSamples.mei)) // the listener's own: no parcel
        #expect(rig.gifts.arrival == nil && rig.gifts.waiting.isEmpty)
    }

    @Test func brokenAndNewerOnesSaySoAndOthersAreNotOurs() async throws {
        let rig = try await rig()
        rig.gifts.start()
        #expect(!rig.gifts.receive([try #require(URL(string: "https://example.com/#1.a.b"))]))
        #expect(rig.gifts.waiting.isEmpty)
        for (link, failure) in [("vinyl33://gift#1.zzz", GiftLink.Failure.broken), ("vinyl33://gift#2.a.b", .newer)] {
            #expect(rig.gifts.receive([try #require(URL(string: link))]))
            #expect(try await rig.wait { rig.gifts.arrival != nil })
            #expect(rig.gifts.arrival?.parcel.failure == failure && rig.gifts.arrival?.gift == nil && rig.mailer == nil)
            rig.gifts.playArrival()
            #expect(rig.shelf.friends.isEmpty)
            #expect(rig.gifts.press(36)) // Return: OK
            #expect(try await rig.wait { rig.gifts.isIdle })
        }
    }

    @Test func aFloodOfThemIsCutShort() throws {
        let gifts = GiftPost(store: ShelfStore(folder: nil, checksAlbums: false))
        gifts.receive(try (1...30).map { try url(GiftSamples.long($0)) })
        #expect(gifts.waiting.count == GiftPost.mostWaiting)
        gifts.receive([try url(GiftSamples.long(1))]) // the same again
        #expect(gifts.waiting.count == GiftPost.mostWaiting)
    }

    @Test func anyRecordIsPressedOneAtATime() async throws {
        let rig = try await rig()
        var unknown = GiftSamples.album(GiftSamples.mei)
        unknown.tracks = nil // its songs aren't known yet
        rig.gifts.press(unknown)
        #expect(rig.gifts.pressing == nil)
        for record in [GiftSamples.song(), GiftSamples.album(GiftSamples.mei), GiftSamples.mixtape(GiftSamples.mei)] {
            rig.gifts.press(record)
            #expect(rig.gifts.pressing?.record == record)
            rig.gifts.press(GiftSamples.song(3))
            #expect(rig.gifts.pressing?.record == record)
            rig.gifts.close()
            #expect(try await rig.wait { rig.gifts.isIdle })
        }
        rig.gifts.press(GiftSamples.press(GiftSamples.mei))
        #expect(rig.gifts.pressing != nil)
        #expect(!rig.gifts.press(0)) // letters are for writing
        #expect(!rig.gifts.press(36))
        // One that comes in meanwhile waits.
        rig.gifts.start()
        rig.gifts.receive([try url(GiftSamples.mei)])
        try await rig.settle(0.6)
        #expect(rig.gifts.arrival == nil)
        #expect(rig.gifts.press(53))
        #expect(rig.gifts.pressing == nil)
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle })
    }

    /// Once it's gone nothing of it is left: no view, layer, animation, task
    /// or key monitor.
    @Test func nothingIsLeftRunning() async throws {
        let rig = try await rig()
        try await rig.settle(0.3)
        let layers = rig.layerCount()
        weak var view: MailerView?
        rig.gifts.receive([try url(GiftSamples.mei)])
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        do {
            let mailer = try #require(rig.mailer)
            view = mailer
            #expect(Self.animations(mailer.root) == 0) // it only lies there
            rig.gifts.arrival?.pull()
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
        }
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle && rig.mailer == nil })
        #expect(view == nil || view?.root.sublayers?.isEmpty != false)
        #expect(try await rig.wait { rig.layerCount() <= layers })
    }

    private static func animations(_ layer: CALayer) -> Int {
        (layer.animationKeys()?.count ?? 0) + (layer.sublayers ?? []).map(animations).reduce(0, +)
    }

    /// The tab goes left all the way, the fold behind it: the strip still lies
    /// to the left of it, and the opening is to the right.
    @Test func theStripComesOffFromTheRight() {
        let half = MailerCard.side / 2
        let poses = (0...50).map { StripPose(torn: CGFloat($0) / 50) }
        #expect(poses[0].tab == MailerCard.tabCentre.x - half && abs(poses[0].fold - half) < 0.01)
        for (before, after) in zip(poses, poses.dropFirst()) {
            #expect(after.tab < before.tab && after.fold < before.fold && after.tab < after.fold)
            // No more hangs loose than has come off.
            #expect(after.loose <= max(half - after.fold, MailerCard.tabSize.width / 2))
        }
        #expect(abs(poses[50].fold + half) < 0.01 && poses[50].tab < -half) // off at the left end
    }

    /// Dragged part way to the left and let go it lies back down; far
    /// enough, it opens. To the right it doesn't come at all.
    @Test func theTabIsPulledByHand() async throws {
        let rig = TourRig(size: CGSize(width: 1280, height: 720), covers: 4)
        rig.state.isPlaying = true
        rig.gifts.receive([try url(GiftSamples.mei)])
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        let mailer = try #require(rig.mailer)
        mailer.take(CGPoint(x: 20, y: 20)) // beside it
        mailer.letGo()
        #expect(rig.gifts.arrival?.stage == .sealed)
        let tab = CGPoint(x: mailer.mailerFrame.maxX - 20, y: mailer.mailerFrame.minY + 60)
        mailer.take(tab)
        mailer.pull(to: CGPoint(x: tab.x + 150, y: tab.y))
        #expect(mailer.torn == 0)
        mailer.letGo()
        #expect(rig.gifts.arrival?.stage == .sealed)
        mailer.take(tab)
        mailer.pull(to: CGPoint(x: tab.x - 120, y: tab.y))
        #expect(abs(mailer.torn * StripPose.travel - 120) < 0.5) // (1280 × 720: as the pointer goes)
        mailer.letGo()
        #expect(mailer.torn == 0 && rig.gifts.arrival?.stage == .sealed)
        mailer.take(tab)
        mailer.pull(to: CGPoint(x: tab.x - 2_000, y: tab.y))
        #expect(mailer.torn == 1)
        mailer.pull(to: CGPoint(x: tab.x - 240, y: tab.y))
        mailer.letGo()
        #expect(rig.gifts.arrival?.stage == .opening)
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle })
    }

    @Test func aClickOpensItToo() async throws {
        for still in [false, true] {
            let rig = TourRig(size: CGSize(width: 1280, height: 720), covers: 4, still: still)
            rig.state.isPlaying = true
            rig.gifts.receive([try url(GiftSamples.mei)])
            rig.gifts.start()
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
            let mailer = try #require(rig.mailer)
            let tab = CGPoint(x: mailer.mailerFrame.maxX - 20, y: mailer.mailerFrame.minY + 60)
            mailer.take(tab)
            mailer.pull(to: CGPoint(x: tab.x + 2, y: tab.y + 1)) // (not quite still)
            mailer.letGo()
            #expect(rig.gifts.arrival?.stage == .opening)
            rig.gifts.close()
            #expect(try await rig.wait { rig.gifts.isIdle })
        }
    }

    /// Nothing of the sleeve sticks out of the mailer, and its edge shows where the strip was.
    @Test func theSleeveLiesInItsMailer() {
        typealias Place = MailerView.Place
        let half = Place.sleeve * Place.sleeveIn.size / 2, side = MailerCard.side / 2, strip = MailerCard.strip
        let top = Place.sleeveIn.at.y - half - (Place.mailer.y - side)
        #expect(Place.sleeveIn.at.y + half < Place.mailer.y + side)
        #expect(half < side && Place.sleeveIn.at.x == Place.mailer.x)
        #expect(top > strip.top && top < strip.top + strip.height)
    }

    /// The buttons over the mailer get the clicks, and the deck under it none.
    @Test func clicksGoWhereTheyShould() async throws {
        let rig = TourRig(size: CGSize(width: 1280, height: 720), covers: 4, still: true)
        rig.state.isPlaying = true
        rig.gifts.receive([try url(GiftSamples.mei)])
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        rig.gifts.arrival?.pull()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
        try await rig.settle(0.5)
        func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? { // from the top left
            let point = CGPoint(x: x, y: rig.hosting.isFlipped ? y : 720 - y)
            return rig.hosting.hitTest(rig.hosting.convert(point, to: rig.hosting.superview))
        }
        #expect(hit(92, 679) is MailerView) // the deck's play button
        #expect(try #require(hit(880, 329)) is MailerView == false) // Play It
        #expect(hit(1044, 329) is MailerView) // (nothing beside it)
        rig.gifts.close()
        #expect(try await rig.wait { rig.gifts.isIdle })
    }
}

// MARK: - On the shelf

@MainActor @Suite struct GiftShelfTests {
    @Test func aShelfRemembersWhatWasWritten() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gift-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ShelfStore(folder: folder, checksAlbums: false)
        let record = GiftSamples.mei.record(at: Date(timeIntervalSince1970: 1_765_000_000))
        store.add(record)
        store.add(GiftSamples.mei.record()) // the same again, later
        let again = ShelfStore(folder: folder, checksAlbums: false), reopened = again.friends
        #expect(again.records.isEmpty && store.records.isEmpty) // (not among the listener's own)
        #expect(reopened == [record])
        #expect(reopened.first?.gift == GiftSamples.mei.card && reopened.first?.kind == .mixtape)
        #expect(reopened.first?.tracks?.map(\.videoId) == GiftSamples.mei.songs.map(\.videoId))
    }

    @Test func shelvesSavedBeforeStillLoad() throws {
        let file = try #require(Bundle.module.url(forResource: "shelf_v1", withExtension: "json", subdirectory: "Fixtures"))
        let records = try ShelfStore.coder().1.decode([ShelfRecord].self, from: Data(contentsOf: file))
        #expect(!records.isEmpty && records.allSatisfy { $0.gift == nil })
        // And a mixtape that was never a gift is saved just as it was.
        let plain = try ShelfStore.coder().0.encode(GiftSamples.mixtape(GiftSamples.mei))
        #expect(!String(decoding: plain, as: UTF8.self).contains("gift"))
    }

    @Test func exportedAndImportedItIsStillAGift() throws {
        let record = GiftSamples.mei.record(at: Date(timeIntervalSince1970: 1_765_000_000))
        let (encoder, decoder) = ShelfStore.coder()
        let exported = try decoder.decode([ShelfRecord].self, from: encoder.encode([record]))
        let store = ShelfStore(folder: nil, checksAlbums: false)
        #expect(store.importRecords(exported) == 1)
        #expect(store.importRecords(exported) == 0)
        #expect(store.friends == [record] && store.records.isEmpty)
    }

    /// A song or an album that was sent is a record of the friend's own too.
    @Test func everyGiftIsAOneOff() throws {
        for (record, count) in [(GiftSamples.song(), "From a friend · 1 song"), (GiftSamples.album(GiftSamples.long(12)), "From a friend · 12 songs")] {
            let press = GiftSamples.press(record)
            (press.to, press.from) = ("Mei", "Lena")
            let gift = try #require(URL(string: GiftLink.link(for: press.gift)).flatMap(GiftLink.read)).get()
            let store = ShelfStore(folder: nil, checksAlbums: false)
            store.add(record)
            store.add(gift.record())
            #expect(store.records.count == 1 && store.friends.count == 1) // beside the friend's own copy of it
            #expect(store.friends.last?.gift == press.card && store.friends.last?.countLabel == count)
        }
        #expect(GiftSamples.mixtape(GiftSamples.mei).countLabel == "Mixtape · 8 songs")
    }

    @Test func whyOneCantBeSentYet() {
        let controller = PlayerController(state: PlayerState(), bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore())
        let shelf = ShelfModel(commands: controller, initialPull: nil, onClose: {})
        var album = GiftSamples.album(GiftSamples.mei)
        for record in [GiftSamples.song(), GiftSamples.song(missing: true), album, GiftSamples.mixtape(GiftSamples.mei)] {
            #expect(shelf.songsMissing(from: record) == nil)
        }
        album.tracks = nil
        #expect(shelf.songsMissing(from: album) == "Getting its songs first…")
        shelf.tracksFailed = true
        #expect(shelf.songsMissing(from: album)?.hasPrefix("Its songs couldn't be loaded") == true)
    }

    @Test func differentRecordsAreKeptApart() {
        var other = GiftSamples.mei
        other.card.note = "Another note"
        #expect(other.shelfId != GiftSamples.mei.shelfId)
        #expect(GiftSamples.bare.record().title == "A record for you")
        other.card.label = ""
        #expect(other.record().title == "A record from Lena")
    }
}

// MARK: - On the turntable

@MainActor @Suite struct GiftPlayingTests {
    private let rig = TourRig(size: CGSize(width: 900, height: 580), covers: 4, still: true)

    private func on(_ song: GiftSong, at position: TimeInterval = 10) {
        let state = rig.state
        (state.title, state.artist, state.videoId, state.isPlaying) = (song.title, song.artist, song.videoId, true)
        (state.position, state.duration, state.fetchedAt) = (position, 200, .now)
        rig.controller.followMixtape()
    }

    @Test func itsLabelStaysOnForTheWholeRecord() {
        let songs = GiftSamples.mei.songs, face = GiftFace(card: GiftSamples.mei.card, songs: GiftSamples.mei.songs.map(\.videoId))
        #expect(rig.state.written == nil)
        rig.controller.playFromShelf(GiftSamples.mei.record())
        #expect(rig.state.written == face)
        for (index, song) in songs.enumerated() {
            on(song)
            #expect(rig.state.written == face && rig.controller.mixtape?.index == index)
            on(song, at: 199.5) // its end: the next one goes on
            #expect(rig.state.written == face)
        }
        // The last one's run out: the label is there while it is.
        #expect(rig.controller.mixtape == nil)
        on(songs[songs.count - 1], at: 199.9)
        #expect(rig.state.written == face)
        on(GiftSong(videoId: "BBBBBBBBBBB", title: "Something Else", artist: "Orbit Club"))
        #expect(rig.state.written == nil)
    }

    @Test func oneSongKeepsItsLabelToo() {
        let gift = Gift(card: GiftSamples.mei.card, songs: [GiftSamples.mei.songs[1]])
        rig.controller.playFromShelf(gift.record())
        on(gift.songs[0])
        #expect(rig.state.written == GiftFace(card: gift.card, songs: gift.songs.map(\.videoId)))
        on(gift.songs[0], at: 199.5)
        #expect(rig.state.written == GiftFace(card: gift.card, songs: gift.songs.map(\.videoId)) && rig.controller.mixtape == nil)
        on(GiftSong(videoId: "BBBBBBBBBBB", title: "Something Else", artist: "Orbit Club"))
        #expect(rig.state.written == nil)
    }

    @Test func somethingElsePutOnTakesItOff() {
        rig.controller.playFromShelf(GiftSamples.mei.record(), track: 2)
        on(GiftSamples.mei.songs[2])
        #expect(rig.state.written != nil)
        // An ordinary mixtape.
        rig.controller.playFromShelf(GiftSamples.mixtape(GiftSamples.long(3)))
        #expect(rig.state.written == nil && rig.controller.mixtape != nil)
        // Or a song chosen on YouTube Music's own page.
        rig.controller.playFromShelf(GiftSamples.mei.record())
        on(GiftSamples.mei.songs[0])
        on(GiftSong(videoId: "BBBBBBBBBBB", title: "Something Else", artist: "Orbit Club"))
        #expect(rig.state.written == nil && rig.controller.mixtape == nil)
    }

    /// A song that can't be played where the friend is: the label lets go.
    @Test func aSongThatNeverComesOnLetsGo() {
        let other = GiftSong(videoId: "BBBBBBBBBBB", title: "Something Else", artist: "Orbit Club")
        on(other)
        rig.controller.playFromShelf(GiftSamples.mei.record())
        on(other) // still the one before: it's only just been asked for
        #expect(rig.state.written != nil)
        rig.controller.mixtape?.startedAt = Date.now.addingTimeInterval(-PlayerController.longestStart - 1)
        on(other)
        #expect(rig.state.written == nil && rig.controller.mixtape == nil)
    }
}
