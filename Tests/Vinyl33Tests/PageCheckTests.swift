import Foundation
import JavaScriptCore
import Testing
@testable import Vinyl33

@Suite struct PageCheckTests {
    private typealias Part = PageCheck.Part

    /// A look with everything found, then `gone` taken out.
    private func report(app: Bool = true, playing: Bool = true, track: Bool = true,
                        signedIn: Bool = true, gone: [Part] = []) -> PageCheck.Report {
        var found: [String: Bool] = [:]
        for part in Part.allCases { found[part.rawValue] = !gone.contains(part) }
        return PageCheck.Report(app: app, playing: playing, track: track, signedIn: signedIn, found: found)
    }

    @Test func readsTheProbesReport() {
        let raw = #"{"app":true,"playing":false,"track":true,"signedIn":false,"found":{"bar":true,"queue":false}}"#
        let parsed = PageCheck.parse(raw)
        #expect(parsed == PageCheck.Report(app: true, playing: false, track: true, signedIn: false,
                                           found: ["bar": true, "queue": false]))
        #expect(PageCheck.parse("not json") == nil)
    }

    @Test func onlyExpectsWhatThePageOughtToHave() {
        // Off YouTube Music (the sign-in pages): nothing.
        #expect(PageCheck.expected(in: report(app: false)).isEmpty)
        // Home, nothing played yet: just the search box.
        var home = report(playing: false, track: false, gone: [.bar])
        #expect(PageCheck.expected(in: home) == [.search])
        // Something plays but there's no bar: the bar, not its controls.
        home.playing = true
        #expect(PageCheck.expected(in: home) == [.search, .bar])
        // A song loaded, signed out: no like buttons.
        let signedOut = Set(PageCheck.expected(in: report(signedIn: false)))
        #expect(signedOut == Set(Part.allCases).subtracting([.like]))
        #expect(Set(PageCheck.expected(in: report())) == Set(Part.allCases))
    }

    @Test func warnsOnceAPartIsMissedLooksRunning() {
        var check = PageCheck()
        for _ in 1..<PageCheck.strikes {
            #expect(check.note(report(gone: [.queue, .lyrics])) == nil)
        }
        #expect(check.note(report(gone: [.queue, .lyrics])) == [.queue, .lyrics])
        #expect(check.reported == [.queue, .lyrics])
    }

    @Test func neverWarnsTwice() {
        var check = PageCheck()
        for _ in 0..<PageCheck.strikes { _ = check.note(report(gone: [.queue])) }
        #expect(check.reported == [.queue])
        for _ in 0..<PageCheck.strikes * 2 {
            #expect(check.note(report(gone: [.queue, .like])) == nil)
        }
        #expect(check.reported == [.queue])
    }

    @Test func aPartFoundAgainStartsItsCountOver() {
        var check = PageCheck()
        for _ in 1..<PageCheck.strikes { _ = check.note(report(gone: [.lyrics])) }
        #expect(check.note(report()) == nil) // it rendered after all
        for _ in 1..<PageCheck.strikes {
            #expect(check.note(report(gone: [.lyrics])) == nil)
        }
        #expect(check.note(report(gone: [.lyrics])) == [.lyrics])
    }

    @Test func aLookWhereThePartNeedntBeDoesntCount() {
        var check = PageCheck()
        // The like buttons are missed signed in, then signed out (no
        // like buttons to have): the signed-out looks neither add nor clear.
        for _ in 1..<PageCheck.strikes { _ = check.note(report(gone: [.like])) }
        for _ in 0..<5 { #expect(check.note(report(signedIn: false, gone: [.like])) == nil) }
        #expect(check.note(report(gone: [.like])) == [.like])
    }

    @Test func aPageStillLoadingNeverWarns() {
        var check = PageCheck()
        for _ in 0..<10 {
            #expect(check.note(report(app: false, gone: Part.allCases)) == nil)
        }
    }

    @Test func theIssueNamesWhatWasntFound() throws {
        let url = PageCheck.issueURL(missing: [.queue, .lyrics], version: "1.2.0")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.absoluteString.hasPrefix("https://github.com/CodeSeeker10065/vinyl33/issues/new?"))
        #expect(items.first { $0.name == "title" }?.value == "YouTube Music changed: Up next queue, lyrics tab not found")
        #expect(items.first { $0.name == "body" }?.value?.contains("Vinyl 33⅓ 1.2.0") == true)
    }
}

/// YTMusicJS.probe against a stand-in page holding only some parts.
@Suite struct PageProbeScriptTests {
    private func probe(present: [String], signedIn: Bool = true) -> PageCheck.Report? {
        let js = JSContext()!
        js.setObject(present, forKeyedSubscript: "present" as NSString)
        js.evaluateScript("""
        var window = this;
        var ytcfg = { get: function (k) { return \(signedIn); } };
        window.ytcfg = ytcfg;
        function el(prefix) {
          return {
            textContent: 'A song',
            getAttribute: function () { return null; },
            hasAttribute: function () { return false; },
            querySelector: function (sel) {
              return present.indexOf(prefix + ' ' + sel) !== -1 ? el(prefix + ' ' + sel) : null;
            }
          };
        }
        var document = {
          querySelector: function (sel) { return present.indexOf(sel) !== -1 ? el(sel) : null; },
          querySelectorAll: function (sel) { return present.indexOf(sel) !== -1 ? [el(sel)] : []; }
        };
        """)
        guard let raw = js.evaluateScript(YTMusicJS.probe)?.toString() else { return nil }
        return PageCheck.parse(raw)
    }

    @Test func findsEveryPartOnAFullPage() throws {
        let report = try #require(probe(present: [
            "ytmusic-app", "#movie_player video", "ytmusic-player-bar", "ytmusic-player-bar .title",
            "ytmusic-player-bar #play-pause-button", "ytmusic-player-bar .next-button",
            "ytmusic-player-bar .previous-button", "ytmusic-player-bar #progress-bar",
            "ytmusic-player-bar .right-controls-buttons .shuffle", "ytmusic-player-bar .right-controls-buttons .repeat",
            "ytmusic-player-bar ytmusic-like-button-renderer",
            "ytmusic-player-bar ytmusic-like-button-renderer #button-shape-like button",
            "ytmusic-player-queue", "ytmusic-player-page tp-yt-paper-tab", "ytmusic-search-box",
        ]))
        #expect(report.app && report.track && report.signedIn)
        #expect(PageCheck.Part.allCases.allSatisfy { report.found[$0.rawValue] == true })
    }

    @Test func reportsWhatsMissing() throws {
        let report = try #require(probe(present: ["ytmusic-app", "ytmusic-search-box"], signedIn: false))
        #expect(report.app && !report.track && !report.signedIn && !report.playing)
        #expect(report.found["search"] == true)
        #expect(report.found["bar"] == false)
        #expect(report.found["queue"] == false)
        #expect(report.found.count == PageCheck.Part.allCases.count)
    }
}
