import Foundation

@MainActor
final class Settings {
    static let shared = Settings()

    /// The album wall comes up after this long with nothing playing and no
    /// mouse or keyboard input.
    nonisolated static let albumWallIdleDelay: TimeInterval = 60

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private static let pollingIntervalKey = "pollingInterval"
    private static let syncedLyricsEnabledKey = "syncedLyricsEnabled"
    private static let autoFlipToDeckKey = "autoFlipToDeck"
    private static let miniShowsLyricsKey = "miniShowsLyrics"

    var pollingInterval: TimeInterval {
        get {
            let value = defaults.double(forKey: Self.pollingIntervalKey)
            return value > 0 ? value : 1.0
        }
        set { defaults.set(newValue, forKey: Self.pollingIntervalKey) }
    }

    /// Timed lyrics from LRCLIB (sends title/artist/length). On unless
    /// switched off; off, LRCLIB is never asked.
    var syncedLyricsEnabled: Bool {
        get { defaults.object(forKey: Self.syncedLyricsEnabledKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.syncedLyricsEnabledKey) }
    }

    /// Flip from browse to the deck automatically when playback starts.
    var autoFlipToDeck: Bool {
        get { defaults.object(forKey: Self.autoFlipToDeckKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.autoFlipToDeckKey) }
    }

    /// Mini player opens with its lyrics drawer showing.
    var miniShowsLyrics: Bool {
        get { defaults.bool(forKey: Self.miniShowsLyricsKey) }
        set { defaults.set(newValue, forKey: Self.miniShowsLyricsKey) }
    }

    /// Records pressed in a colour from their cover (else classic black).
    /// Views read it through @AppStorage with this key, so it applies live.
    nonisolated static let coloredVinylKey = "coloredVinyl"

    var coloredVinyl: Bool {
        get { defaults.object(forKey: Self.coloredVinylKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.coloredVinylKey) }
    }

    /// The looks a record may be pressed in (View ▸ Vinyl Looks): each song
    /// gets one of them, the same every time. Stored as their raw values,
    /// comma-separated ("" or missing: every look). One look: every record
    /// in it; only Classic Black: all black.
    nonisolated static let vinylLooksKey = "vinylLooks"
    /// Rare pressings (glow, glitter…) stay rare in the mix, like a real
    /// collection; off: every look in the mix equally often.
    nonisolated static let vinylRareStayRareKey = "vinylRareStayRare"
    /// Mix (a look from the ticked ones per song) or One look (every record
    /// in `vinylOneLookKey`'s look); the ticks are kept either way.
    nonisolated static let vinylLookModeKey = "vinylLookMode"
    /// The look of One look (a VinylLook raw value).
    nonisolated static let vinylOneLookKey = "vinylOneLook"
    /// The old single choice ("auto" or one look), carried over once.
    private static let legacyVinylStyleKey = "vinylStyle"

    var vinylLooks: Set<VinylLook> {
        get { VinylLook.mix(from: defaults.string(forKey: Self.vinylLooksKey) ?? "") }
        set { defaults.set(VinylLook.mixString(newValue), forKey: Self.vinylLooksKey) }
    }

    /// Everything View ▸ Vinyl Looks is set to; only what changed is written.
    var vinylLookChoice: VinylLookChoice {
        get {
            VinylLookChoice(colored: coloredVinyl,
                            mode: defaults.string(forKey: Self.vinylLookModeKey) ?? "",
                            ticked: defaults.string(forKey: Self.vinylLooksKey) ?? "",
                            one: defaults.string(forKey: Self.vinylOneLookKey) ?? "")
        }
        set {
            let old = vinylLookChoice
            if newValue.colored != old.colored { coloredVinyl = newValue.colored }
            if newValue.mode != old.mode { defaults.set(newValue.mode.rawValue, forKey: Self.vinylLookModeKey) }
            if newValue.ticked != old.ticked { vinylLooks = newValue.ticked }
            if newValue.one != old.one { defaults.set(newValue.one.rawValue, forKey: Self.vinylOneLookKey) }
        }
    }

    var vinylRareStayRare: Bool {
        get { defaults.object(forKey: Self.vinylRareStayRareKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.vinylRareStayRareKey) }
    }

    /// A look forced through the old View ▸ Vinyl Style becomes a mix of one.
    func migrateVinylStyle() {
        guard let old = defaults.string(forKey: Self.legacyVinylStyleKey) else { return }
        if defaults.string(forKey: Self.vinylLooksKey) == nil, let look = VinylLook(rawValue: old) {
            vinylLooks = [look]
        }
        defaults.removeObject(forKey: Self.legacyVinylStyleKey)
    }

    /// The turntable the record sits on (View ▸ Turntable, or the deck's
    /// turntable button). Stored as its raw value; missing or unknown:
    /// today's deck. Views read it through @AppStorage with this key, so a
    /// change shows at once.
    nonisolated static let turntableKey = "turntable"

    var turntable: Turntable {
        get { Turntable(rawValue: defaults.string(forKey: Self.turntableKey) ?? "") ?? .original }
        set { defaults.set(newValue.rawValue, forKey: Self.turntableKey) }
    }

    /// Size of the mini player / dock pill / notch island, as a scale of
    /// its default size (1 = default).
    func panelScale(for mode: DisplayMode) -> CGFloat {
        let value = defaults.double(forKey: "panelScale." + mode.rawValue)
        return value > 0 ? CGFloat(value) : 1
    }

    func setPanelScale(_ scale: CGFloat, for mode: DisplayMode) {
        defaults.set(Double(scale), forKey: "panelScale." + mode.rawValue)
    }

    /// Where the mini player / dock pill was left (top-left corner, screen coords).
    func panelTopLeft(for mode: DisplayMode) -> NSPoint? {
        guard let raw = defaults.string(forKey: "panelTopLeft." + mode.rawValue) else { return nil }
        return NSPointFromString(raw)
    }

    func setPanelTopLeft(_ point: NSPoint, for mode: DisplayMode) {
        defaults.set(NSStringFromPoint(point), forKey: "panelTopLeft." + mode.rawValue)
    }
}
