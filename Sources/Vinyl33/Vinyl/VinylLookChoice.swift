import Foundation

/// How View ▸ Vinyl Looks picks a song's look: from the ticked mix, or one
/// look for every record.
enum VinylLookMode: String, Sendable {
    case mix, one
}

/// What View ▸ Vinyl Looks is set to. The ticked mix is kept while One look
/// is on, so going back to Mix gives every record its old look again (a
/// song's look is picked from its title, never stored).
struct VinylLookChoice: Equatable, Sendable {
    /// Off: every record classic black (View ▸ Colored Vinyl, or Black in the mix).
    var colored = true
    var mode = VinylLookMode.mix
    /// The looks ticked for the mix.
    var ticked = Set(VinylLook.allCases)
    /// The look every record is pressed in when `mode` is `.one`.
    var one = VinylLook.translucent

    static let defaultOne = VinylLook.translucent

    /// From what's stored ("" or unknown: the defaults).
    init(colored: Bool = true, mode: String, ticked: String, one: String) {
        self.colored = colored
        self.mode = VinylLookMode(rawValue: mode) ?? .mix
        self.ticked = VinylLook.mix(from: ticked)
        self.one = VinylLook(rawValue: one) ?? Self.defaultOne
    }

    init() {}

    /// The looks a song's record is picked from (colour aside: off, it's black).
    var looks: Set<VinylLook> { mode == .one ? [one] : ticked }

    /// The mix as the dialog shows it.
    var shownMix: Set<VinylLook> { colored ? ticked : [.black] }
    /// The look in the middle of the One look wheel.
    var shownOne: VinylLook { colored ? one : .black }

    /// One look, this one, for every record (colour back on).
    mutating func pick(_ look: VinylLook) {
        mode = .one
        one = look
        colored = true
    }

    /// The mix as the dialog sets it: Classic Black alone is kept as
    /// colour off (the ticks stay for when colour comes back).
    mutating func setMix(_ next: Set<VinylLook>) {
        mode = .mix
        if next == [.black] {
            colored = false
        } else {
            ticked = next
            colored = true
        }
    }

    /// A look in or out of the mix; false when it's the last one (the mix
    /// is never empty).
    @discardableResult
    mutating func toggle(_ look: VinylLook) -> Bool {
        var next = shownMix
        if next.contains(look) {
            guard next.count > 1 else { return false }
            next.remove(look)
        } else {
            next.insert(look)
        }
        setMix(next)
        return true
    }
}
