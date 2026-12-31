import Foundation

/// Tells other apps on this Mac what's playing (Conductor Office's turntable listens,
/// and a desk badge), via a distributed notification. Posts only when something changes,
/// answers a `ping` with the current state so a listener that starts later can catch up,
/// and takes the three commands of `PlayerCommand`.
@MainActor
final class NowPlayingBroadcast {
    static let changed = Notification.Name("com.tohjingwei.vinyl33.nowPlaying")
    static let ping = Notification.Name("com.tohjingwei.vinyl33.ping")
    static let command = Notification.Name("com.tohjingwei.vinyl33.command")

    private struct Info: Equatable {
        var title = "", artist = "", playing = false
    }

    private let wire: any BroadcastWire
    private let now: () -> TimeInterval
    private var current = Info()
    private var sentOnce = false
    private var limit = CommandLimit()

    init(wire: any BroadcastWire, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.wire = wire
        self.now = now
        wire.listen(for: Self.ping) { [weak self] _ in self?.send() }
    }

    /// The Mac's own notifications; in a test run, nobody's: the listener's
    /// real app and badge are on the same Mac.
    static func standard() -> NowPlayingBroadcast {
        NowPlayingBroadcast(wire: ShelfStore.isTestRun ? SilentWire() : DistributedWire())
    }

    /// Any app of this user can send a command, so nothing but which of the
    /// three it is gets past here, and not too many of them.
    func takeCommands(_ run: @escaping @MainActor (PlayerCommand) -> Void) {
        wire.listen(for: Self.command) { [weak self] info in
            guard let self, let command = PlayerCommand(message: info), self.limit.allows(at: self.now()) else { return }
            run(command)
        }
    }

    func update(title: String, artist: String, playing: Bool) {
        let next = Info(title: title, artist: artist, playing: playing)
        guard next != current || !sentOnce else { return }
        current = next
        send()
    }

    /// Posts the current state, changed or not.
    func send() {
        sentOnce = true
        wire.post(Self.changed, ["title": current.title, "artist": current.artist, "playing": current.playing])
    }
}

/// What another app may ask of the player: `["do": "toggle" | "next" | "previous"]`.
enum PlayerCommand: String, CaseIterable {
    case toggle, next, previous

    init?(message: [AnyHashable: Any]?) {
        guard let word = message?["do"] as? String else { return nil }
        self.init(rawValue: word)
    }
}

/// At most so many commands in any stretch of time; the rest are dropped.
/// Plenty for a hand on a button.
struct CommandLimit {
    static let most = 5
    static let span: TimeInterval = 2
    private var taken: [TimeInterval] = []

    mutating func allows(at time: TimeInterval) -> Bool {
        taken.removeAll { time - $0 >= Self.span }
        guard taken.count < Self.most else { return false }
        taken.append(time)
        return true
    }
}

/// How the notifications travel (tests have their own).
@MainActor
protocol BroadcastWire: AnyObject {
    func listen(for name: Notification.Name, _ heard: @escaping @MainActor ([AnyHashable: Any]?) -> Void)
    func post(_ name: Notification.Name, _ info: [String: Any])
}

/// Distributed notifications, delivered at once both ways: by default macOS
/// holds them back while the app is in the background.
@MainActor
final class DistributedWire: NSObject, BroadcastWire {
    private var ears: [Notification.Name: @MainActor ([AnyHashable: Any]?) -> Void] = [:]

    func listen(for name: Notification.Name, _ heard: @escaping @MainActor ([AnyHashable: Any]?) -> Void) {
        let isNew = ears.updateValue(heard, forKey: name) == nil
        guard isNew else { return }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(arrived(_:)), name: name, object: nil, suspensionBehavior: .deliverImmediately
        )
    }

    func post(_ name: Notification.Name, _ info: [String: Any]) {
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: info, deliverImmediately: true)
    }

    /// (They come on the main thread.)
    @objc private func arrived(_ note: Notification) { ears[note.name]?(note.userInfo) }
}

/// Hears and says nothing.
@MainActor
final class SilentWire: BroadcastWire {
    func listen(for _: Notification.Name, _: @escaping @MainActor ([AnyHashable: Any]?) -> Void) {}
    func post(_: Notification.Name, _: [String: Any]) {}
}
