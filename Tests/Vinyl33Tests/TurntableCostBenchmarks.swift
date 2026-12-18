import AppKit
import Metal
import QuartzCore
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// What each turntable costs under the Up next crate, the shelf and a
/// record flying to the shelf, offscreen (a window never ordered front, no
/// web page, no music). The deck is picked the way the app keeps it (the
/// saved choice), so the same file runs on a build without turntables:
/// there every pick is today's deck, the baseline to compare with.
///
/// Per deck and scene: SwiftUI's graph passes (offscreen nothing paces
/// them, so compare the cost of one, not how many), the main thread's worst
/// wait, Core Animation's time to composite a frame, and the layers it has
/// to composite (filters, shadows and masks need offscreen passes).
///   VINYL33_TURNTABLE_COST=<file or 1> swift test -c release -Xswiftc -enable-testing --filter TurntableCost
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_TURNTABLE_COST"] != nil))
struct TurntableCostBenchmarks {
    static let decks = ["original", "silverDJ", "whiteSixties", "walnutSeventies", "suitcase"]
    static let size = CGSize(width: 1280, height: 720)

    enum Scene: String, CaseIterable { case deck, crate, shelf, flight }

    @Test func everyDeckUnderTheCrateAndShelf() async throws {
        let defaults = UserDefaults.standard
        let before = defaults.string(forKey: "turntable")
        defer { defaults.set(before, forKey: "turntable") }
        // Twice round, so a slow first pass (fonts, textures) shows as such.
        for round in 1...2 {
            for deck in Self.decks {
                defaults.set(deck, forKey: "turntable")
                for scene in Scene.allCases {
                    let rig = CostRig(scene: scene)
                    try await Task.sleep(for: .milliseconds(1500))
                    let m = try await rig.measure(seconds: scene == .flight ? ShelfFlight.duration + 0.3 : 3) {
                        if scene == .flight { rig.fly() }
                    }
                    let gpu = try await rig.gpuFrames(40)
                    Self.note(String(format: "round %d %-16@ %-6@ | pass median %.3f ms, p90 %.3f ms (%d) | main thread worst %.0f ms | %@ | %@",
                                     round, deck as NSString, scene.rawValue as NSString,
                                     m.median, m.p90, m.passes, m.worstWait, gpu as NSString,
                                     rig.census() as NSString))
                    rig.close()
                }
            }
        }
    }

    static func note(_ line: String) {
        print("TURNTABLE-COST " + line)
        let path = ProcessInfo.processInfo.environment["VINYL33_TURNTABLE_COST"] ?? ""
        guard path != "1", !path.isEmpty else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data((line + "\n").utf8))
            try? handle.close()
        } else {
            try? (line + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}

@MainActor
private final class CostRig {
    let state = PlayerState()
    let window: NSWindow
    let hosting: CountingHostingView<AnyView>
    private var flown = false

    init(scene: TurntableCostBenchmarks.Scene) {
        _ = NSApplication.shared
        state.isReady = true
        (state.title, state.artist, state.isPlaying, state.likeStatus) = ("Slow Rotation", "Nova Lane", true, .indifferent)
        (state.position, state.duration, state.fetchedAt) = (118, 332, .now)
        state.artwork = WhatsNewRenderTests.cover // made up
        state.queue = (0..<30).map { index in
            QueueItem(key: "v\(index)#1", videoId: "fakevideo\(index)", title: "Song \(index)",
                      artist: "Artist \(index % 7)", duration: "3:30", artwork: BenchCovers.url(index),
                      current: index == 1, autoplay: index > 20)
        }
        state.queueCurrentIndex = 1
        state.queueLoaded = true
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        let view = VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {},
                             onChangeMode: { _ in },
                             initialShowQueue: scene == .crate, initialShowShelf: scene == .shelf)
        hosting = CountingHostingView(rootView: AnyView(view
            .frame(width: TurntableCostBenchmarks.size.width, height: TurntableCostBenchmarks.size.height)
            .environment(\.colorScheme, .dark)))
        hosting.frame = CGRect(origin: .zero, size: TurntableCostBenchmarks.size)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front
        hosting.layoutSubtreeIfNeeded()
    }

    /// The song on the deck flies off its sleeve to the Shelf pill (the
    /// tests' shelf is in memory only).
    func fly() {
        guard !flown else { return }
        flown = true
        let record = ShelfRecord(title: "Flight \(UUID().uuidString.prefix(6))", artist: "Nova Lane", videoId: nil,
                                 artworkURL: "", addedAt: .now)
        ShelfFlight.shared.put(record, from: "sleeve", artwork: state.artwork)
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    struct Measure { var passes: Int; var median: Double; var p90: Double; var worstWait: Double }

    func measure(seconds: Double, each: () -> Void) async throws -> Measure {
        let passes0 = hosting.passes, ms0 = hosting.passMs.count
        let watch = HitchWatch()
        watch.start()
        let start = Date.now
        while Date.now.timeIntervalSince(start) < seconds {
            each()
            try await Task.sleep(for: .milliseconds(16))
        }
        let waits = watch.stop()
        let ms = Array(hosting.passMs[ms0...]).sorted()
        func pct(_ p: Double) -> Double { ms.isEmpty ? 0 : ms[min(ms.count - 1, Int(Double(ms.count) * p))] }
        return Measure(passes: hosting.passes - passes0, median: pct(0.5), p90: pct(0.9), worstWait: waits.max() ?? 0)
    }

    func census() -> String {
        var layers = 0, filters = 0, shadows = 0, masks = 0
        func walk(_ layer: CALayer) {
            layers += 1
            if !(layer.filters ?? []).isEmpty || !(layer.backgroundFilters ?? []).isEmpty || layer.compositingFilter != nil { filters += 1 }
            if layer.shadowOpacity > 0 { shadows += 1 }
            if layer.mask != nil { masks += 1 }
            layer.sublayers?.forEach(walk)
        }
        if let root = hosting.layer { walk(root) }
        return "layers \(layers), filters \(filters), shadows \(shadows), masks \(masks)"
    }

    /// Core Animation's own renderer compositing the window into a Metal
    /// texture, `frames` times: the GPU's time per frame.
    func gpuFrames(_ frames: Int) async throws -> String {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let root = hosting.layer else { return "no Metal" }
        let size = TurntableCostBenchmarks.size
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width) * 2,
                                                            height: Int(size.height) * 2, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        guard let texture = device.makeTexture(descriptor: desc) else { return "no texture" }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue as String: queue])
        renderer.layer = root
        renderer.bounds = CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2)
        var times: [Double] = []
        for _ in 0..<frames {
            try await Task.sleep(for: .milliseconds(16))
            let t0 = CACurrentMediaTime()
            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            // The whole window again, as when the crate or shelf moves over it.
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            Self.drain(queue)
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        let t = times.sorted()
        return String(format: "GPU frame median %.2f ms, p90 %.2f ms", t[t.count / 2], t[Int(Double(t.count) * 0.9)])
    }

    /// Waits for the GPU to finish what's queued.
    private static func drain(_ queue: MTLCommandQueue) {
        guard let buffer = queue.makeCommandBuffer() else { return }
        buffer.commit()
        buffer.waitUntilCompleted()
    }
}
