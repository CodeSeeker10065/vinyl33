import AppKit
import WebKit

extension Notification.Name {
    /// Debug: open the Up next crate (VINYL33_DEMO).
    static let vinyl33DemoOpenCrate = Notification.Name("Vinyl33DemoOpenCrate")
}

/// Debug: VINYL33_DEMO = steps, comma-separated, run once the player is up,
/// to watch the crate's tricks in the real app against real playback:
/// `radio` (a radio from the last song played here), `crate` (open Up next),
/// `shuffle` / `repeat` (press them, as the crate's tabs do), a number
/// (wait that many seconds), `update` (check for a newer release and install
/// it without asking; with VINYL33_PRETEND_VERSION), `quit`.
@MainActor
enum DemoScript {
    static func runIfAsked(state: PlayerState, controller: PlayerController, webView: WKWebView,
                           history: HistoryStore) {
        guard let script = ProcessInfo.processInfo.environment["VINYL33_DEMO"] else { return }
        Task { @MainActor in
            while !state.isReady { try? await Task.sleep(for: .milliseconds(300)) }
            for raw in script.split(separator: ",") {
                let step = raw.trimmingCharacters(in: .whitespaces)
                if let seconds = Double(step) {
                    try? await Task.sleep(for: .seconds(seconds))
                    continue
                }
                switch step {
                case "radio":
                    let id = history.entries.lazy.compactMap(\.videoId).first ?? "dQw4w9WgXcQ"
                    if let url = URL(string: "https://music.youtube.com/watch?v=\(id)&list=RDAMVM\(id)") {
                        webView.load(URLRequest(url: url))
                    }
                case "crate":
                    NotificationCenter.default.post(name: .vinyl33DemoOpenCrate, object: nil)
                case "shuffle":
                    CratePerf.shared.event("press shuffle")
                    controller.toggleShuffle()
                case "repeat":
                    CratePerf.shared.event("press repeat")
                    controller.cycleRepeat()
                case "update":
                    await UpdateChecker.shared.check()
                    UpdateChecker.shared.install()
                case "quit":
                    NSApp.terminate(nil)
                default:
                    break
                }
            }
        }
    }
}
