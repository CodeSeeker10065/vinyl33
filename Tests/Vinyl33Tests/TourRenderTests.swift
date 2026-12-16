import AppKit
import QuartzCore
import SwiftUI
import Testing
@testable import Vinyl33

/// Offscreen renders of the welcome tour, the whole window composited by
/// Core Animation into a texture (nothing on screen, no web page, no
/// network). Runs only when VINYL33_TOUR_RENDER names an output folder:
///   VINYL33_TOUR_RENDER=build/tour swift test --filter TourRender
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_TOUR_RENDER"] != nil))
struct TourRenderTests {
    let out = ProcessInfo.processInfo.environment["VINYL33_TOUR_RENDER"] ?? ""

    @Test func everyStop() async throws {
        try await film("1280x720", CGSize(width: 1280, height: 720), still: true)
        try await film("900x580", CGSize(width: 900, height: 580), still: true)
        try await film("2560x1440", CGSize(width: 2560, height: 1440), still: true)
    }

    /// The note that ends the tour when there are too few covers for a wall.
    @Test func theLastNoteWithoutTheWall() async throws {
        for size in [CGSize(width: 1280, height: 720), CGSize(width: 900, height: 580)] {
            try await film("\(Int(size.width))x\(Int(size.height))-no-wall", size, still: true, covers: 3, lastOnly: true)
        }
    }

    /// The light between two controls, and at the two ends of a breath.
    @Test func inMotion() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let rig = TourRig()
        try await rig.play()
        rig.tour.begin()
        #expect(try await rig.wait { rig.tour.stop != nil })
        let began = CACurrentMediaTime()
        func shot(_ name: String) async throws {
            try #require(await rig.camera()?.png()).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
        try await rig.settle(2 - (CACurrentMediaTime() - began) - 0.3)
        try await shot("breath-out")
        try await rig.settle(1.4)
        try await shot("breath-in")
        rig.tour.next()
        for step in 1...4 {
            try await shot("glide-\(step)")
        }
        rig.tour.closeAtOnce()
    }

    private func film(_ name: String, _ size: CGSize, still: Bool, covers: Int = 36,
                      lastOnly: Bool = false) async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let rig = TourRig(size: size, covers: covers, still: still)
        try await rig.play()
        rig.tour.begin()
        #expect(try await rig.wait { rig.tour.stop != nil })
        while rig.tour.isOn {
            let stop = try #require(rig.tour.stop)
            if lastOnly, !rig.tour.isLast { rig.tour.next(); continue }
            try await rig.settle(stop == .wall ? 2.6 : 1.2)
            let png = try #require(await rig.camera()?.png())
            try png.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name)-\(rig.tour.count.index)-\(stop).png"))
            print("\(name) \(stop): spot \(rig.tour.spot.map { "\($0.center) \($0.size) r\($0.corner) \($0.tilt * 180 / .pi)°" } ?? "-") note \(rig.view?.paper ?? .zero) \(rig.tour.count)")
            rig.tour.next()
        }
        #expect(!rig.tour.isOn)
    }
}
