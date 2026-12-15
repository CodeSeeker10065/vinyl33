import Foundation

/// How the app waits for YouTube Music's new order after a shuffle press.
///
/// YTM's shuffle button doesn't shuffle in the page: it asks YouTube's
/// server for a freshly shuffled queue (one watch-next round trip, the
/// whole queue in the answer) and swaps its store's items when that lands;
/// its queue list re-renders after. So the wait is mostly the network.
/// Rather than reading the whole list every quarter second and giving up
/// after eight reads (then waiting on the 2 s queue poll, so a late order
/// showed up seconds after it came), the app watches the store, which is
/// cheap to ask, and reads the list the moment the store has changed.
struct ShuffleOrderWait {
    /// What the store says (see YTMusicJS.shuffleAnswered).
    enum Answer: Equatable {
        /// The new order is in YTM's store: read the list now.
        case answered
        /// Not yet.
        case waiting
        /// No store to watch (YTM changed, or the press didn't arm it).
        case unwatched
    }

    // MARK: Pace (seconds)

    /// Ask the store this often.
    static let tick = 0.1
    /// Read the list this often meanwhile, in case the store is missed
    /// (more often when there's no store to watch).
    static let safetyRead = 1.0
    static let blindRead = 0.4
    /// Stop waiting then: the crate files its records back as they were
    /// (CounterShuffle.Pace.timeout is this, from the same press).
    static let limit = 8.0

    /// Seconds after the press that the store had the new order.
    private(set) var answeredAt: Double?
    private var watched = true
    private var lastRead = -Double.infinity

    /// Whether to ask the store at all now (not once it has answered or
    /// can't be watched).
    var asksStore: Bool { answeredAt == nil && watched }

    mutating func note(_ answer: Answer, at time: Double) {
        switch answer {
        case .answered: answeredAt = answeredAt ?? time
        case .waiting: break
        case .unwatched: watched = false
        }
    }

    /// Whether to read the queue list now, `time` seconds after the press.
    func readsList(at time: Double) -> Bool {
        if answeredAt != nil { return true }
        return time - lastRead >= (watched ? Self.safetyRead : Self.blindRead)
    }

    mutating func didRead(at time: Double) {
        lastRead = time
    }

    func expired(at time: Double) -> Bool { time >= Self.limit }
}
