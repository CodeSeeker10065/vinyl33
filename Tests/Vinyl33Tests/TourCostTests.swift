import AppKit
import Darwin
import QuartzCore
import SwiftUI
import Testing
@testable import Vinyl33

/// What the welcome tour costs, offscreen: bodies worked out while it
/// breathes, the GPU's time for a frame with and without it, and what's
/// left once it's closed. Prints its numbers; only what must never happen
/// is expected. Runs only when asked:
///   VINYL33_TOUR_COST=1 swift test --filter TourCost
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_TOUR_COST"] != nil))
struct TourCostTests {
    private struct Count {
        var frames = 0, sleeves = 0, records = 0

        @MainActor static func now() -> Count {
            let perf = CratePerf.shared
            return Count(frames: perf.totalDeckFrames, sleeves: perf.totalSleeves, records: perf.totalRecords)
        }

        func since(_ was: Count) -> Count {
            Count(frames: frames - was.frames, sleeves: sleeves - was.sleeves, records: records - was.records)
        }

        var told: String {
            "deck frames \(frames), sleeve bodies \(sleeves), record bodies \(records)"
        }
    }

    private static func processTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    private func over(_ seconds: Double, _ rig: TourRig) async throws -> Count {
        let before = Count.now()
        try await rig.settle(seconds)
        return Count.now().since(before)
    }

    private func noteUp(_ rig: TourRig) async throws {
        #expect(try await rig.wait { rig.view?.isNoteUp == true })
        try await rig.settle(1.5) // faded in
    }

    @Test func tenSecondsOfBreathing() async throws {
        let rig = TourRig()
        try await rig.play()
        try await rig.settle(3)
        print("COST playing, tour closed, 10 s:", try await over(10, rig).told)
        rig.tour.begin()
        try await noteUp(rig)
        print("COST playing, tour breathing, 10 s:", try await over(10, rig).told)
        // With the record still, anything that runs is the tour's.
        rig.state.isPlaying = false
        for second in 1...30 {
            let one = try await over(1, rig)
            if one.sleeves > 0 || one.records > 0 { print("COST   second \(second) after pausing:", one.told) }
        }
        let still = try await over(10, rig)
        print("COST paused, tour breathing, 10 s:", still.told)
        #expect(rig.tour.isOn)
        #expect(still.sleeves == 0 && still.records == 0)
        rig.tour.end()
        try await rig.settle(5)
        print("COST paused, tour closed, 10 s:", try await over(10, rig).told)
    }

    /// The tour with no deck under it: whatever runs is its own. (A deck's
    /// window that's never shown lays itself out over and over by itself,
    /// tour or no tour, so its passes and CPU say nothing.)
    @Test func tenSecondsOfTheTourAlone() async throws {
        let tour = WelcomeTour(state: PlayerState(), memory: WelcomeTourMemory(defaults: WhatsNewFiles.scratchDefaults()))
        tour.isFullWindow = { true }
        tour.prefersReducedMotion = { false }
        let hosting = CountingHostingView(rootView: TourLayer(tour: tour).frame(width: 1280, height: 720))
        hosting.frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        tour.deckIsUp(true)
        tour.begin()
        for (corner, point) in [CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 90), CGPoint(x: 110, y: 500)].enumerated() {
            tour.corner(corner, of: .cover, shape: .rounded(6), at: point)
        }
        let end = Date.now.addingTimeInterval(60)
        while tour.stop == nil, Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tour.stop == .cover)
        try await Task.sleep(for: .seconds(3))
        let (passes, cpu) = (hosting.passes, Self.processTime())
        try await Task.sleep(for: .seconds(10))
        print("COST the tour alone, breathing, 10 s: layout passes \(hosting.passes - passes),",
              String(format: "app CPU %.3f s", Self.processTime() - cpu))
        #expect(hosting.passes == passes)
        tour.closeAtOnce()
    }

    @Test func aFrameOnTheGPU() async throws {
        for size in [CGSize(width: 1280, height: 720), CGSize(width: 2560, height: 1440)] {
            let rig = TourRig(size: size)
            try await rig.play()
            try await rig.settle(2)
            func median(_ what: String) async throws {
                // (A fresh one each time: a used one skips what it's drawn.)
                let camera = try #require(rig.camera())
                let (ms, worst) = await camera.median(of: 60)
                print("COST GPU \(Int(size.width))x\(Int(size.height)) @2x \(what): median "
                      + String(format: "%.2f ms, p95 %.2f ms", ms, worst))
            }
            try await median("closed")
            rig.tour.begin()
            try await noteUp(rig)
            try await median("breathing, cover")
            rig.tour.next()
            try await median("gliding")
            try await noteUp(rig)
            try await median("breathing, heart")
            rig.tour.end()
            try await rig.settle(1.5)
            try await median("closed again")
        }
    }

    @Test func whatsLeft() async throws {
        let rig = TourRig()
        try await rig.play()
        func tour() async throws {
            rig.tour.begin()
            #expect(try await rig.wait { rig.view?.isNoteUp == true })
            while rig.tour.isOn, !rig.tour.isLast { rig.tour.next(); try await rig.settle(0.1) }
            rig.tour.end()
            #expect(try await rig.wait { rig.tour.isIdle && rig.view == nil && !rig.wall.isUp })
        }
        try await rig.settle(2)
        // The first one loads what stays for good (fonts, the wall's covers).
        let cold = Self.footprint()
        let layersCold = rig.layerCount()
        for _ in 0..<3 { try await tour() }
        try await rig.settle(3)
        let warm = Self.footprint(), layers = rig.layerCount()
        for _ in 0..<15 { try await tour() }
        try await rig.settle(3)
        print("COST memory: \(String(format: "%.1f MB before, %.1f MB after 3 tours, %.1f MB after 18", cold, warm, Self.footprint()));",
              "layers \(layersCold) before, \(layers) after 3, \(rig.layerCount()) after 18;",
              "views of the tour left: \(rig.view == nil ? 0 : 1); idle: \(rig.tour.isIdle)")
        #expect(rig.layerCount() == layers)
    }
}
