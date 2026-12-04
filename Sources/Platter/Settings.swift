import Foundation

@MainActor
final class Settings {
    static let shared = Settings()

    private let defaults = UserDefaults.standard
    private static let pollingIntervalKey = "pollingInterval"
    private static let syncedLyricsEnabledKey = "syncedLyricsEnabled"
    private static let autoFlipToDeckKey = "autoFlipToDeck"

    var pollingInterval: TimeInterval {
        get {
            let value = defaults.double(forKey: Self.pollingIntervalKey)
            return value > 0 ? value : 1.0
        }
        set { defaults.set(newValue, forKey: Self.pollingIntervalKey) }
    }

    /// Opt-in: allow LRCLIB lookups (sends title/artist/duration). Default off.
    var syncedLyricsEnabled: Bool {
        get { defaults.bool(forKey: Self.syncedLyricsEnabledKey) }
        set { defaults.set(newValue, forKey: Self.syncedLyricsEnabledKey) }
    }

    /// Flip from browse to the deck automatically when playback starts.
    var autoFlipToDeck: Bool {
        get { defaults.object(forKey: Self.autoFlipToDeckKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.autoFlipToDeckKey) }
    }
}
