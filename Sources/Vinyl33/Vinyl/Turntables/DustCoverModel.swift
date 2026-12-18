import Foundation
import Observation

/// When the dust cover is down. After the music has stayed stopped for a
/// minute it's lowered over the deck (slowly: 2.5 s); playing lifts it
/// (1.2 s). The deck animates `isDown`; this only decides it, and books one
/// check for the moment the minute is up, so nothing runs in between.
@MainActor
@Observable
final class DustCoverModel {
    nonisolated static let delay: TimeInterval = 60
    nonisolated static let lowering: TimeInterval = 2.5
    nonisolated static let lifting: TimeInterval = 1.2

    enum Phase: Equatable { case open, lowering, shut, lifting }

    /// The lid is (going) down.
    private(set) var isDown = false
    /// When it last started to move.
    private(set) var movedAt: Date?

    @ObservationIgnored private let clock: () -> Date
    /// Calls back after so many seconds (tests keep the call instead).
    @ObservationIgnored private let schedule: (TimeInterval, @escaping @MainActor () -> Void) -> Void
    @ObservationIgnored private var booking = 0
    @ObservationIgnored private var isPlaying = false
    @ObservationIgnored private var pausedSince: Date?

    init(clock: @escaping () -> Date = Date.init,
         schedule: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = DustCoverModel.sleep) {
        self.clock = clock
        self.schedule = schedule
    }

    /// The player's news: playing or not, and since when it stopped.
    func update(isPlaying: Bool, pausedSince: Date?) {
        self.isPlaying = isPlaying
        self.pausedSince = isPlaying ? nil : (pausedSince ?? self.pausedSince ?? clock())
        evaluate()
    }

    /// Down once the music has been stopped for `delay`; up while it plays.
    func evaluate() {
        let now = clock()
        let due = pausedSince.map { now.timeIntervalSince($0) >= Self.delay } ?? false
        let down = !isPlaying && due
        if down != isDown {
            isDown = down
            movedAt = now
        }
        // Not down yet but stopped: look again when the minute is up.
        if !down, !isPlaying, let pausedSince {
            booking += 1
            let ticket = booking
            let wait = max(Self.delay - now.timeIntervalSince(pausedSince), 0)
            schedule(wait) { [weak self] in
                guard let self, self.booking == ticket else { return }
                self.evaluate()
            }
        }
    }

    /// Where the lid is at `date`, by the slow lowering and the quicker lift.
    func phase(at date: Date) -> Phase {
        guard let movedAt else { return isDown ? .shut : .open }
        let since = date.timeIntervalSince(movedAt)
        if isDown { return since < Self.lowering ? .lowering : .shut }
        return since < Self.lifting ? .lifting : .open
    }

    nonisolated static func sleep(_ seconds: TimeInterval, _ then: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds + 0.05))
            then()
        }
    }
}
