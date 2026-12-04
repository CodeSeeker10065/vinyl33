import Foundation

/// Tells other apps on this Mac what's playing (Conductor Office's turntable listens),
/// via a distributed notification. Posts only when something changes, and answers a
/// `ping` with the current state so a listener that starts later can catch up.
@MainActor
final class NowPlayingBroadcast {
    static let changed = Notification.Name("com.tohjingwei.vinyl33.nowPlaying")
    static let ping = Notification.Name("com.tohjingwei.vinyl33.ping")

    private struct Info: Equatable {
        var title = "", artist = "", playing = false
    }

    private var current = Info()
    private var sentOnce = false
    private var observer: NSObjectProtocol?

    init() {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.ping, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.send() }
        }
    }

    func update(title: String, artist: String, playing: Bool) {
        let next = Info(title: title, artist: artist, playing: playing)
        guard next != current || !sentOnce else { return }
        current = next
        send()
    }

    private func send() {
        sentOnce = true
        DistributedNotificationCenter.default().postNotificationName(
            Self.changed, object: nil,
            userInfo: ["title": current.title, "artist": current.artist, "playing": current.playing],
            deliverImmediately: true
        )
    }
}
