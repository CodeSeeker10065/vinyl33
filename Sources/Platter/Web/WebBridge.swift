import WebKit

struct TrackSnapshot: Decodable, Sendable {
    var title: String
    var artist: String
    var artworkURL: String
    var isPlaying: Bool
    var position: Double
    var duration: Double
}

enum BridgeResult: Sendable {
    case ok(TrackSnapshot)
    case notReady // page still loading / not signed in / player bar absent
    case failure(String)
}

/// Runs the YTMusicJS payloads directly in the embedded web view — the same
/// scripts NotchTune ran over Apple Events, minus the AppleScript layer.
@MainActor
final class WebBridge {
    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        self.webView = webView
    }

    private func eval(_ js: String) async -> String? {
        guard let webView, !webView.isLoading || webView.url != nil else { return nil }
        return (try? await webView.evaluateJavaScript(js)) as? String
    }

    // MARK: State

    func fetchState() async -> BridgeResult {
        guard let raw = await eval(YTMusicJS.state),
              let data = raw.data(using: .utf8) else { return .notReady }
        if raw.contains("\"bridge\":\"notReady\"") { return .notReady }
        do {
            return .ok(try JSONDecoder().decode(TrackSnapshot.self, from: data))
        } catch {
            return .failure("decode failed: \(error)")
        }
    }

    // MARK: Commands

    func playPause() async { _ = await eval(YTMusicJS.playPause) }
    func next() async { _ = await eval(YTMusicJS.next) }
    func previous() async { _ = await eval(YTMusicJS.previous) }
    func seek(to seconds: Double) async { _ = await eval(YTMusicJS.seek(to: seconds)) }

    /// Search-and-play: navigate to a search, then click the top result as
    /// soon as the results render.
    func playSearch(query: String) async {
        _ = await eval(YTMusicJS.navigateToSearch(query: query))
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(1000))
            if await eval(YTMusicJS.clickTopSearchResult) == "1" { return }
        }
    }

    // MARK: Lyrics

    struct LyricsResult: Decodable, Sendable {
        var status: String // ok | none | loading | unavailable
        var lyrics: String?
        var source: String?
    }

    func fetchLyrics() async -> LyricsResult {
        guard await eval(YTMusicJS.openLyricsTab) == "1" else {
            return LyricsResult(status: "unavailable")
        }
        var result = LyricsResult(status: "loading")
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(600))
            if let raw = await eval(YTMusicJS.readLyrics),
               let data = raw.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(LyricsResult.self, from: data) {
                result = parsed
                if parsed.status != "loading" { break }
            }
        }
        _ = await eval(YTMusicJS.restoreTab)
        return result
    }
}
