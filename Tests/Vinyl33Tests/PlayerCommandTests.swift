import Foundation
import Testing
import WebKit
@testable import Vinyl33

/// What another app may ask of the player (the desk badge).
@Suite struct PlayerCommandTests {
    @Test func readsTheThreeWords() {
        #expect(PlayerCommand(message: ["do": "toggle"]) == .toggle)
        #expect(PlayerCommand(message: ["do": "next"]) == .next)
        #expect(PlayerCommand(message: ["do": "previous"]) == .previous)
        #expect(PlayerCommand.allCases.count == 3)
        // What else is in the message doesn't matter.
        #expect(PlayerCommand(message: ["do": "next", "url": "https://example.org"]) == .next)
    }

    @Test func anythingElseIsNoCommand() {
        #expect(PlayerCommand(message: nil) == nil)
        #expect(PlayerCommand(message: [:]) == nil)
        #expect(PlayerCommand(message: ["next": "do"]) == nil)
        for word in ["", "Next", " next", "next ", "play", "seek", "https://example.org", "next;alert(1)"] {
            #expect(PlayerCommand(message: ["do": word]) == nil, "\(word)")
        }
        #expect(PlayerCommand(message: ["do": 1]) == nil)
        #expect(PlayerCommand(message: ["do": ["next"]]) == nil)
    }

    @Test func aFloodIsCutShort() {
        var limit = CommandLimit()
        func allows(_ time: TimeInterval) -> Bool { limit.allows(at: time) }
        let first = (0..<100).filter { allows(10 + Double($0) * 0.001) }
        #expect(first == Array(0..<CommandLimit.most))
        #expect(!allows(10 + CommandLimit.span - 0.01))
        // The ones dropped don't count: it's open again a span after the first.
        #expect(allows(10 + CommandLimit.span + 0.0005))
        #expect(!allows(10 + CommandLimit.span + 0.0006))
    }

    @Test func aHandOnTheButtonIsNeverTooFast() {
        var limit = CommandLimit()
        func allows(_ time: TimeInterval) -> Bool { limit.allows(at: time) }
        #expect((0..<50).allSatisfy { allows(Double($0) * 0.45) })
    }
}

@MainActor @Suite struct NowPlayingBroadcastTests {
    @Test func postsOnlyChangesButAnswersAPing() {
        let wire = FakeWire()
        let broadcast = NowPlayingBroadcast(wire: wire)
        broadcast.update(title: "Song 1", artist: "Ida Vale", playing: true)
        broadcast.update(title: "Song 1", artist: "Ida Vale", playing: true)
        #expect(wire.posts == ["Song 1|Ida Vale|true"])
        wire.say(NowPlayingBroadcast.ping, nil)
        #expect(wire.posts.count == 2)
        broadcast.update(title: "Song 1", artist: "Ida Vale", playing: false)
        #expect(wire.posts.last == "Song 1|Ida Vale|false")
    }

    @Test func unknownWordsRunNothingAndDontUseUpTheLimit() {
        let wire = FakeWire()
        var time = 0.0
        let broadcast = NowPlayingBroadcast(wire: wire, now: { time })
        var ran: [PlayerCommand] = []
        broadcast.takeCommands { ran.append($0) }
        for _ in 0..<50 { wire.command("dance") }
        wire.say(NowPlayingBroadcast.command, nil)
        #expect(ran.isEmpty && wire.posts.isEmpty)
        for _ in 0..<50 { wire.command("next") }
        #expect(ran == Array(repeating: .next, count: CommandLimit.most))
        time = CommandLimit.span
        wire.command("toggle")
        #expect(ran.last == .toggle)
    }

    /// Tests share the Mac with the listener's own player and badge.
    @Test func aTestRunIsOffTheAir() {
        #expect(ShelfStore.isTestRun)
    }
}

/// Commands all the way to the buttons of a made-up player page.
@MainActor @Suite(.serialized) struct PlayerCommandPageTests {
    @Test func eachPressesItsOwnButton() async throws {
        let rig = try await BadgeRig()
        defer { rig.controller.stop() }
        #expect(rig.wire.posts == ["Song 5|Ida Vale|true"])

        rig.wire.command("toggle")
        #expect(!rig.controller.state.isPlaying) // at once, as the button does
        #expect(await rig.waits { rig.wire.posts.count >= 3 }) // the change, then the answer
        #expect(rig.wire.posts.last == "Song 5|Ida Vale|false")
        #expect(try await rig.clicks() == "play")

        rig.wire.command("next")
        #expect(await rig.waits { rig.wire.posts.last == "Song 6|Ida Vale|false" })
        rig.wire.command("previous")
        #expect(await rig.waits { rig.wire.posts.last == "Song 5|Ida Vale|false" })
        #expect(try await rig.clicks() == "play next previous")
    }

    @Test func theSameAsTheAppsOwnButtons() async throws {
        let rig = try await BadgeRig()
        defer { rig.controller.stop() }
        rig.controller.playPause()
        await rig.controller.commandTask?.value
        rig.controller.next()
        await rig.controller.commandTask?.value
        rig.controller.previous()
        await rig.controller.commandTask?.value
        #expect(try await rig.clicks() == "play next previous")
    }

    /// A press that comes to nothing is still answered, once.
    @Test func answersWhenNothingChanged() async throws {
        let rig = try await BadgeRig()
        defer { rig.controller.stop() }
        try await rig.run("deaf = true")
        rig.wire.command("next")
        #expect(await rig.waits { rig.wire.posts.count == 2 })
        try await Task.sleep(for: .milliseconds(700))
        #expect(rig.wire.posts == ["Song 5|Ida Vale|true", "Song 5|Ida Vale|true"])
    }

    @Test func answersWithNothingLoaded() async throws {
        let rig = try await BadgeRig(loaded: false)
        defer { rig.controller.stop() }
        #expect(rig.wire.posts == ["||false"])
        rig.wire.command("toggle")
        #expect(await rig.waits { rig.wire.posts.count == 2 })
        #expect(rig.wire.posts == ["||false", "||false"])
        #expect(!rig.controller.state.isPlaying)
    }

    @Test func unknownWordsAreIgnoredQuietly() async throws {
        let rig = try await BadgeRig()
        defer { rig.controller.stop() }
        rig.wire.command("stop")
        try await Task.sleep(for: .milliseconds(900))
        #expect(rig.wire.posts.count == 1)
        #expect(try await rig.clicks() == "")
    }

    /// On a record the app plays in its own order: a few seconds in, back is
    /// left to YouTube Music's button; before that, it's the song before.
    @Test func previousOnAMixtape() async throws {
        let rig = try await BadgeRig()
        defer { rig.controller.stop() }
        let tracks = (4...6).map {
            ShelfTrack(title: "Song \($0)", artist: "Ida Vale", videoId: "songsong00\($0)", duration: "3:00")
        }
        var run = MixtapeRun(recordId: "tape", tracks: tracks, index: 1)
        run.starting = false
        rig.controller.mixtape = run
        rig.controller.state.position = 30
        rig.controller.state.fetchedAt = .now
        rig.wire.command("previous")
        #expect(rig.controller.mixtape?.index == 1)
        rig.controller.state.position = 1
        rig.controller.state.fetchedAt = .now
        rig.wire.command("previous")
        #expect(rig.controller.mixtape?.index == 0)
    }
}

/// Notifications that never leave the test.
@MainActor private final class FakeWire: BroadcastWire {
    private(set) var posts: [String] = []
    private var ears: [Notification.Name: @MainActor ([AnyHashable: Any]?) -> Void] = [:]

    func listen(for name: Notification.Name, _ heard: @escaping @MainActor ([AnyHashable: Any]?) -> Void) { ears[name] = heard }

    func post(_ name: Notification.Name, _ info: [String: Any]) {
        guard name == NowPlayingBroadcast.changed, let title = info["title"] as? String,
              let artist = info["artist"] as? String, let playing = info["playing"] as? Bool else {
            posts.append("?")
            return
        }
        posts.append("\(title)|\(artist)|\(playing)")
    }

    func say(_ name: Notification.Name, _ info: [AnyHashable: Any]?) { ears[name]?(info) }
    func command(_ word: String) { say(NowPlayingBroadcast.command, ["do": word]) }
}

/// The app's player, started, on a page with a player bar that plays nothing.
@MainActor private final class BadgeRig: NSObject, WKNavigationDelegate {
    let wire = FakeWire()
    let web: WKWebView
    private(set) var controller: PlayerController!
    private var loaded: CheckedContinuation<Void, Never>?

    init(loaded isLoaded: Bool = true) async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
        await withCheckedContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(isLoaded ? Self.player : "<p>Nothing on</p>", baseURL: URL(string: "https://music.example.org/"))
        }
        controller = PlayerController(state: PlayerState(), bridge: WebBridge(webView: web), history: HistoryStore(entries: []),
                                      nowPlaying: NowPlayingBroadcast(wire: wire))
        controller.start()
        #expect(await waits { !self.wire.posts.isEmpty })
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func webView(_: WKWebView, decidePolicyFor _: WKNavigationAction) async -> WKNavigationActionPolicy {
        loaded == nil ? .cancel : .allow
    }

    @discardableResult
    func run(_ script: String) async throws -> String? {
        try await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page) as? String
    }

    func clicks() async throws -> String? { try await run("return clicks.join(' ')") }

    func waits(_ done: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(20)
        while !done(), Date.now < end { try? await Task.sleep(for: .milliseconds(20)) }
        return done()
    }

    private static let player = """
    <div id="movie_player"><video></video></div>
    <ytmusic-player-bar>
      <button class="previous-button"></button><button id="play-pause-button"></button><button class="next-button"></button>
      <span class="title">Song 5</span><span class="byline">Ida Vale \u{2022} Last Stop</span>
    </ytmusic-player-bar>
    <script>
    var clicks = [], deaf = false, paused = false, song = 5;
    Object.defineProperty(document.querySelector('video'), 'paused', { get: () => paused });
    const on = (selector, name, act) => {
      document.querySelector(selector).onclick = () => {
        clicks.push(name);
        if (deaf) { return; }
        act();
        document.querySelector('.title').textContent = 'Song ' + song;
      };
    };
    on('#play-pause-button', 'play', () => { paused = !paused; });
    on('.next-button', 'next', () => { song += 1; });
    on('.previous-button', 'previous', () => { song -= 1; });
    </script>
    """
}
