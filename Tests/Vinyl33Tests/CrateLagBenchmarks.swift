import AppKit
import Metal
import QuartzCore
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen benchmarks of the Up next crate over the deck: hosted in a
/// window that is never ordered front (nothing on screen, no web page, no
/// network; covers are generated JPEGs read from local files), they count
/// what the app works out while the crate sits open, while it shuffles and
/// while the player polls: SwiftUI graph passes and their cost, how often
/// the crate view itself is worked out, the deck's frames, and how long the
/// main thread was ever blocked (a hitch shows as lag).
///
/// Offscreen there is no display to pace SwiftUI, so it redraws the deck as
/// fast as it can (thousands of passes a second): compare the cost of a
/// pass and the hitches, not CPU %. Runs only when VINYL33_CRATE_BENCH is
/// set (a file to append the numbers to, or 1):
///   VINYL33_CRATE_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter CrateLag
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_CRATE_BENCH"] != nil))
struct CrateLagBenchmarks {
    static let size = CGSize(width: 1440, height: 900)

    @Test func emptyWindow() async throws {
        let rig = try await Rig.ready(scene: .empty)
        rig.report("empty window (rig baseline)", try await rig.measure(seconds: 4) { rig.poll(second: $0) })
    }

    @Test func deckAlone() async throws {
        let rig = try await Rig.ready(scene: .deck)
        rig.report("deck alone (crate closed)", try await rig.measure(seconds: 6) { rig.poll(second: $0) })
        rig.note("deck alone (crate closed)", try await rig.churn())
        rig.note("deck alone (crate closed)", try await rig.gpuFrames(60, png: BenchOut.png("deck")))
    }

    @Test func crateOpen() async throws {
        let rig = try await Rig.ready(scene: .deckAndCrate)
        rig.report("crate open over the deck", try await rig.measure(seconds: 6) { rig.poll(second: $0) })
        rig.note("crate open over the deck", try await rig.churn())
        rig.note("crate open over the deck", try await rig.gpuFrames(60, png: BenchOut.png("crate")))
    }

    @Test func crateOpenLikedRepeatAll() async throws {
        let rig = try await Rig.ready(scene: .deckAndCrate) { state in
            state.likeStatus = .like
            state.repeatMode = .all
            state.shuffleMode = .on
        }
        rig.report("crate open, song liked, repeat all, shuffle on", try await rig.measure(seconds: 6) { rig.poll(second: $0) })
    }

    @Test func crateOpenRepeatOne() async throws {
        let rig = try await Rig.ready(scene: .deckAndCrate) { $0.repeatMode = .one }
        rig.report("crate open, repeat one (peg on)", try await rig.measure(seconds: 6) { rig.poll(second: $0) })
    }

    @Test func crateOpenQueueRefreshing() async throws {
        // YouTube Music's queue read every 2 s comes back changed (a song
        // ended, autoplay added one): the crate takes it in.
        let rig = try await Rig.ready(scene: .deckAndCrate)
        rig.report("crate open, queue changing every 2 s", try await rig.measure(seconds: 6) { second in
            rig.poll(second: second)
            if second % 2 == 1 { rig.state.queue[rig.state.queue.count - 1].autoplay.toggle() }
        })
    }

    @Test func crateFlipping() async throws {
        // Digging: a record flipped every 0.25 s, 12 down and back up.
        let rig = try await Rig.ready(scene: .deckAndOwnCrate)
        let model = try #require(rig.crateModel)
        var flips = 0
        if ProcessInfo.processInfo.environment["VINYL33_CRATE_BENCH_GPU"] != nil {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                if let frames = try? await rig.gpuFrames(60) { rig.note("flipping", frames) }
            }
        }
        rig.report("flipping a record every 0.25 s", try await rig.measure(seconds: 6, tick: 0.25) { tick in
            if tick % 4 == 0 { rig.poll(second: tick / 4) }
            model.flip(by: (flips / 12) % 2 == 0 ? 1 : -1)
            flips += 1
        })
    }

    @Test func shuffleMidway() async throws {
        let rig = try await Rig.ready(scene: .deckAndCrate)
        rig.state.shuffleMode = .on
        try await Task.sleep(for: .seconds(2))
        var queue = rig.state.queue
        queue[2...].shuffle()
        rig.state.queue = queue
        try await Task.sleep(for: .seconds(2))
        rig.note("shuffle 4 s in: \(rig.layerCensus())", try await rig.churn())
        rig.note("shuffle 4 s in", try await rig.gpuFrames(60))
    }

    @Test func crateOpenAfterTheWall() async throws {
        // The crate was open before (its covers loaded), then the album
        // wall came up and drifted through its 150 covers; now the crate
        // is opened again.
        for index in 0..<50 { _ = await Rig.loadCover(BenchCovers.url(index)) }
        // As WallImageStore loads them.
        for index in 0..<150 { _ = await Rig.loadCover(BenchCovers.url(index, wall: true), keep: false) }
        let kept = (0..<50).filter { ArtworkLoader.shared.cachedImage(forArtwork: BenchCovers.url($0)) != nil }.count
        let rig = Rig(queue: 50, scene: .deckAndCrate)
        rig.report("crate opened after the album wall (\(kept) of 50 covers still cached)",
                   try await rig.measure(seconds: 4) { rig.poll(second: $0) })
    }

    @Test func crateShuffle() async throws {
        let rig = try await Rig.ready(scene: .deckAndCrate)
        rig.report("shuffle (new order after 2 s)", try await rig.measure(seconds: 13) { second in
            if second == 0 { rig.state.shuffleMode = .on }
            if second == 2 {
                var queue = rig.state.queue
                queue[2...].shuffle()
                rig.state.queue = queue
            }
            rig.poll(second: second)
        })
    }
}

/// The deck with the crate open over it, in an invisible window.
@MainActor
final class Rig {
    enum Scene { case deckAndCrate, deckAndOwnCrate, crateOverColor, deck, empty }

    let state = PlayerState()
    let controller: PlayerController
    let window: NSWindow
    let hosting: NSView & GraphPasses
    /// The crate's own model, when the rig made the crate (to flip it).
    private(set) var crateModel: CrateModel?

    static let size = CrateLagBenchmarks.size

    static func ready(scene: Scene, queue: Int = 50,
                      setUp: (PlayerState) -> Void = { _ in }) async throws -> Rig {
        let rig = Rig(queue: queue, scene: scene, setUp: setUp)
        // BenchCovers in, pictures settled.
        try await Task.sleep(for: .milliseconds(1500))
        return rig
    }

    init(queue count: Int, scene: Scene, setUp: (PlayerState) -> Void = { _ in }) {
        _ = NSApplication.shared
        state.isReady = true
        state.title = "Less than a Lover"
        state.artist = "JENNIE"
        state.isPlaying = true
        state.position = 30
        state.duration = 332
        state.fetchedAt = .now
        state.shuffleMode = .off
        state.repeatMode = .off
        state.likeStatus = .indifferent
        state.artwork = NSImage(size: NSSize(width: 544, height: 544), flipped: false) { rect in
            NSGradient(colors: [.systemTeal, .systemIndigo, .black])?.draw(in: rect, angle: 45)
            return true
        }
        state.queue = (0..<count).map { index in
            QueueItem(key: "v\(index)#1", videoId: "fakevideo\(index)", title: "Song \(index)",
                      artist: "Artist \(index % 7)", duration: "3:30",
                      artwork: BenchCovers.url(index),
                      current: index == 1, autoplay: index > 20)
        }
        state.queueCurrentIndex = 1
        state.queueLoaded = true
        setUp(state)
        controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                      history: HistoryStore())
        let controller = controller
        let state = state
        let crate = QueueCrateView(state: state, commands: controller, onClose: {}, onPlay: { _, _ in })
        let root = Group {
            switch scene {
            case .deckAndCrate, .deck:
                VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {},
                          onChangeMode: { _ in }, initialShowQueue: scene == .deckAndCrate)
            case .deckAndOwnCrate:
                // As the deck lays it out: over the stage, above the bottom bar.
                ZStack(alignment: .top) {
                    VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {},
                              onChangeMode: { _ in })
                    crate.equatable()
                        .frame(width: Rig.size.width, height: Rig.size.height - 88)
                }
            case .crateOverColor:
                ZStack {
                    Color(red: 0.2, green: 0.3, blue: 0.5) // stands in for the deck
                    crate.equatable()
                }
            case .empty:
                Color.black
            }
        }
            .frame(width: Rig.size.width, height: Rig.size.height)
            .environment(\.colorScheme, .dark)
        let hosting = CountingHostingView(rootView: root)
        hosting.frame = CGRect(origin: .zero, size: Rig.size)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = hosting // never ordered front — stays invisible
        self.hosting = hosting
        hosting.layoutSubtreeIfNeeded()
        if scene == .deckAndOwnCrate { crateModel = Self.model(of: crate) }
    }

    /// The model a crate view keeps in its state (the one installed with it).
    static func model(of crate: QueueCrateView) -> CrateModel? {
        guard let state = Mirror(reflecting: crate).children.first(where: { $0.label == "_model" })?.value
        else { return nil }
        return Mirror(reflecting: state).children.first { $0.label == "_value" }?.value as? CrateModel
    }

    /// A cover loaded the way the crate and the album wall load them.
    static func loadCover(_ artwork: String, keep: Bool = true) async -> NSImage? {
        guard let url = URL(string: PlayerController.upgradedArtworkURL(artwork)) else { return nil }
        return await ArtworkLoader.shared.image(for: url, keep: keep)
    }

    /// What the 1 s player poll writes while a song plays (the same song;
    /// the queue read every 2 s comes back the same).
    func poll(second: Int) {
        state.isReady = true
        state.title = state.title
        state.isPlaying = true
        state.position += 1
        state.fetchedAt = .now
        if second % 2 == 0 {
            state.queue = state.queue
            state.queueLoaded = true
        }
    }

    struct Measure {
        var seconds: Double
        var passes: Int
        var passMs: [Double]
        var crateBodies: Int
        var deckFrames: Int
        var hitches: [Double]
    }

    /// Runs `seconds`, calling `each` once a second, and counts what was
    /// worked out meanwhile.
    func measure(seconds: Int, tick: Double = 1, each: (Int) -> Void) async throws -> Measure {
        let passes0 = hosting.passes
        let passMs0 = hosting.passMs.count
        let bodies0 = CratePerf.shared.totalBodies
        let frames0 = CratePerf.shared.totalDeckFrames
        let watch = HitchWatch()
        watch.start()
        let start = Date.now
        var second = -1
        while Date.now.timeIntervalSince(start) < Double(seconds) {
            let now = Int(Date.now.timeIntervalSince(start) / tick)
            if now != second { second = now; each(now) }
            try await Task.sleep(for: .milliseconds(20))
        }
        return Measure(seconds: Date.now.timeIntervalSince(start), passes: hosting.passes - passes0,
                       passMs: Array(hosting.passMs[passMs0...]),
                       crateBodies: CratePerf.shared.totalBodies - bodies0,
                       deckFrames: CratePerf.shared.totalDeckFrames - frames0,
                       hitches: watch.stop())
    }

    /// What the window's layer tree asks the compositor for: layers, and
    /// the ones that need an offscreen pass (filters, shadows, masks).
    func layerCensus() -> String {
        var layers = 0, filtered = 0, shadows = 0, masks = 0, rasterized = 0
        var kinds: [String: Int] = [:]
        func walk(_ layer: CALayer) {
            layers += 1
            kinds[String(describing: type(of: layer)), default: 0] += 1
            if !(layer.filters ?? []).isEmpty || !(layer.backgroundFilters ?? []).isEmpty || layer.compositingFilter != nil { filtered += 1 }
            if layer.shadowOpacity > 0 { shadows += 1 }
            if layer.mask != nil { masks += 1 }
            if layer.shouldRasterize { rasterized += 1 }
            layer.sublayers?.forEach(walk)
        }
        if let root = hosting.layer { walk(root) }
        let top = kinds.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        return "layers \(layers) (filters \(filtered), shadows \(shadows), masks \(masks), rasterized \(rasterized); \(top))"
    }

    /// Each layer's look (place, size, transform, opacity, contents), to
    /// see what changes from one moment to the next: what the compositor
    /// has to draw again.
    func layerLooks() -> [ObjectIdentifier: (look: String, area: CGFloat)] {
        var out: [ObjectIdentifier: (look: String, area: CGFloat)] = [:]
        guard let root = hosting.layer else { return out }
        func depth(_ layer: CALayer) -> Int { var d = 0, l = layer; while let p = l.superlayer { d += 1; l = p }; return d }
        func walk(_ layer: CALayer) {
            let frame = layer.convert(layer.bounds, to: root)
            let contents = layer.contents.map { String(describing: Unmanaged.passUnretained($0 as AnyObject).toOpaque()) } ?? "-"
            let look = "\(layer.position) \(layer.bounds) \(layer.transform.m11) \(layer.transform.m12) \(layer.transform.m41) \(layer.transform.m42) \(layer.transform.m34) \(layer.opacity) \(layer.isHidden) \(contents)"
            let visible = frame.intersection(root.bounds)
            out[ObjectIdentifier(layer)] = (look + " «\(type(of: layer)) \(Int(frame.width))x\(Int(frame.height)) d\(depth(layer))»", visible.isNull ? 0 : visible.width * visible.height)
            layer.sublayers?.forEach(walk)
        }
        walk(root)
        return out
    }

    /// Layers redrawn between two looks 0.3 s apart, and the share of the
    /// window they cover (summed, so overlaps count twice).
    func churn() async throws -> String {
        let before = layerLooks()
        try await Task.sleep(for: .milliseconds(300))
        let after = layerLooks()
        var changed = 0, area: CGFloat = 0
        for (id, now) in after where before[id]?.look != now.look {
            changed += 1
            area += now.area
            if ProcessInfo.processInfo.environment["VINYL33_CRATE_BENCH_LAYERS"] != nil {
                print("  changed: \(before[id]?.look ?? "new") -> \(now.look)")
            }
        }
        let window = Rig.size.width * Rig.size.height
        return String(format: "%d of %d layers changed in 0.3 s, covering %.1f windows", changed, after.count, area / window)
    }

    /// Composites the window's layer tree offscreen with Core Animation's
    /// own renderer into a Metal texture, `frames` times as the deck runs,
    /// and gives the GPU time per frame (what the compositor spends).
    func gpuFrames(_ frames: Int, png: String? = nil) async throws -> String {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let root = hosting.layer else { return "no Metal" }
        let scale = 2
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                            width: Int(Rig.size.width) * scale,
                                                            height: Int(Rig.size.height) * scale, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .managed
        guard let texture = device.makeTexture(descriptor: desc) else { return "no texture" }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue as String: queue])
        renderer.layer = root
        renderer.bounds = CGRect(origin: .zero, size: CGSize(width: Rig.size.width * CGFloat(scale),
                                                             height: Rig.size.height * CGFloat(scale)))
        var gpu: [Double] = [], cpu: [Double] = []
        for frame in 0..<frames {
            try await Task.sleep(for: .milliseconds(16))
            let t0 = CACurrentMediaTime()
            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            let t1 = CACurrentMediaTime()
            Self.drain(queue)
            cpu.append((t1 - t0) * 1000)
            gpu.append((CACurrentMediaTime() - t0) * 1000)
            if frame == frames - 1, let png {
                Self.drain(queue, sync: texture)
                Self.write(texture, to: png)
            }
        }
        let g = gpu.sorted(), c = cpu.sorted()
        return String(format: "CA composite per frame: median %.2f ms (encode %.2f ms), p90 %.2f ms over %d frames",
                      g[g.count / 2], c[c.count / 2], g[Int(Double(g.count) * 0.9)], g.count)
    }

    /// Waits for the GPU to finish what's queued (and copies the texture
    /// back, when asked).
    private static func drain(_ queue: MTLCommandQueue, sync texture: MTLTexture? = nil) {
        guard let buffer = queue.makeCommandBuffer() else { return }
        if let texture, let encoder = buffer.makeBlitCommandEncoder() {
            encoder.synchronize(resource: texture)
            encoder.endEncoding()
        }
        buffer.commit()
        buffer.waitUntilCompleted()
    }

    private static func write(_ texture: MTLTexture, to path: String) {
        let w = texture.width, h = texture.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                                           | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: path))
    }

    func note(_ label: String, _ text: String) {
        let line = "\(label): \(text)\n"
        print("CRATE-BENCH " + line, terminator: "")
        let path = ProcessInfo.processInfo.environment["VINYL33_CRATE_BENCH"] ?? ""
        guard path != "1", !path.isEmpty, let handle = FileHandle(forWritingAtPath: path) else { return }
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        try? handle.close()
    }

    func report(_ label: String, _ m: Measure) {
        let sorted = m.passMs.sorted()
        func pct(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }
        let hitches = m.hitches.sorted()
        let line = String(format: "%@: %.1f s | %d passes, per pass median %.3f ms, p99 %.2f ms, worst %.1f ms | crate view worked out %d times | deck frames %d | main thread blocked: worst %.0f ms, %d times over 50 ms, %d over 100 ms\n",
                          label, m.seconds, m.passes, pct(0.5), pct(0.99), sorted.last ?? 0,
                          m.crateBodies, m.deckFrames, hitches.last ?? 0,
                          hitches.filter { $0 > 50 }.count, hitches.filter { $0 > 100 }.count)
        let full = line.replacingOccurrences(of: "\n", with: " | \(layerCensus())\n")
        print("CRATE-BENCH " + full, terminator: "")
        let path = ProcessInfo.processInfo.environment["VINYL33_CRATE_BENCH"] ?? ""
        guard path != "1", !path.isEmpty else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(full.utf8))
            try? handle.close()
        } else {
            try? full.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}

/// Generated covers (544 px JPEGs, as YouTube Music serves), written once.
enum BenchCovers {
    static let count = 24

    /// A queue song's cover (each its own URL, as each song has).
    static func url(_ index: Int, wall: Bool = false) -> String {
        "file://\(folder)/cover\(index % count)-w60-h60.jpg?\(wall ? "wall" : "song")=\(index)"
    }
    static let folder: String = {
        let dir = (NSTemporaryDirectory() as NSString).appendingPathComponent("vinyl33-bench-covers")
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for index in 0..<count {
            let path = (dir as NSString).appendingPathComponent("cover\(index)-w544-h544.jpg")
            guard !FileManager.default.fileExists(atPath: path) else { continue }
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 544, pixelsHigh: 544, bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let hue = CGFloat(index) / CGFloat(count)
            NSGradient(colors: [NSColor(hue: hue, saturation: 0.7, brightness: 0.9, alpha: 1),
                                NSColor(hue: 1 - hue, saturation: 0.6, brightness: 0.3, alpha: 1)])?
                .draw(in: NSRect(x: 0, y: 0, width: 544, height: 544), angle: Double(index * 37))
            for ring in 0..<12 {
                NSColor(white: CGFloat(ring % 2), alpha: 0.12).setStroke()
                let path = NSBezierPath(ovalIn: NSRect(x: 40 + ring * 18, y: 40 + ring * 18,
                                                       width: 464 - ring * 36, height: 464 - ring * 36))
                path.lineWidth = 5
                path.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])?
                .write(to: URL(fileURLWithPath: path))
        }
        return dir
    }()
}

/// How long the main thread keeps a job waiting: a background thread asks
/// it to note the time every 4 ms; the longest waits are the hitches.
final class HitchWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [Double] = []
    private var running = true

    func start() {
        Thread.detachNewThread { [self] in
            while lock.withLock({ running }) {
                let asked = CACurrentMediaTime()
                let done = DispatchSemaphore(value: 0)
                DispatchQueue.main.async {
                    let wait = (CACurrentMediaTime() - asked) * 1000
                    self.lock.withLock { self.waits.append(wait) }
                    done.signal()
                }
                done.wait()
                Thread.sleep(forTimeInterval: 0.004)
            }
        }
    }

    func stop() -> [Double] {
        lock.withLock {
            running = false
            return waits
        }
    }
}

/// How many times the hosting view laid out (each one a SwiftUI graph
/// update and render pass), and how long each took.
@MainActor
protocol GraphPasses: AnyObject {
    var passes: Int { get }
    var passMs: [Double] { get }
}

final class CountingHostingView<Content: View>: NSHostingView<Content>, GraphPasses {
    private(set) var passes = 0
    private(set) var passMs: [Double] = []

    override func layout() {
        passes += 1
        let t0 = CACurrentMediaTime()
        super.layout()
        passMs.append((CACurrentMediaTime() - t0) * 1000)
    }
}

/// Where the benchmark writes its offscreen frames (VINYL33_CRATE_BENCH_PNG).
enum BenchOut {
    static func png(_ name: String) -> String? {
        ProcessInfo.processInfo.environment["VINYL33_CRATE_BENCH_PNG"].map {
            ($0 as NSString).appendingPathComponent("\(name).png")
        }
    }
}

/// Offscreen renders of the crate in its usual states (ImageRenderer, no
/// window), to compare the look before and after a change pixel for pixel:
///   VINYL33_CRATE_LOOK=build/crate-look swift test --filter CrateLook
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_CRATE_LOOK"] != nil))
struct CrateLookRenders {
    let out = ProcessInfo.processInfo.environment["VINYL33_CRATE_LOOK"] ?? ""

    @Test func states() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        // Covers in the shared cache first, so every render shows them.
        for index in 0..<50 { _ = await Rig.loadCover(BenchCovers.url(index)) }
        let cases: [(String, CrateModel.Pull, (PlayerState) -> Void)] = [
            ("idle", .none, { _ in }),
            ("liked-repeat-all", .none, { $0.likeStatus = .like; $0.repeatMode = .all; $0.shuffleMode = .on }),
            ("repeat-one", .none, { $0.repeatMode = .one }),
            ("pulled-out", .out, { _ in }),
            ("holding", .holding, { _ in }),
        ]
        for (name, pull, setUp) in cases {
            if ProcessInfo.processInfo.environment["VINYL33_CRATE_LOOK_LIVE"] != nil, pull == .none {
                // As Core Animation composites it in a window.
                let live = Rig(queue: 50, scene: .crateOverColor, setUp: setUp)
                try await Task.sleep(for: .milliseconds(1500))
                _ = try await live.gpuFrames(3, png: (out as NSString).appendingPathComponent("live-\(name).png"))
            }
            let rig = Rig(queue: 50, scene: .empty, setUp: setUp)
            let size = CGSize(width: 1440, height: 812)
            let view = ZStack {
                Color(red: 0.2, green: 0.3, blue: 0.5) // stands in for the deck
                QueueCrateView(state: rig.state, commands: rig.controller, initialPull: pull,
                               onClose: {}, onPlay: { _, _ in })
            }
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
            // A first pass lets covers and pressings settle into state.
            _ = ImageRenderer(content: view).cgImage
            try await Task.sleep(for: .milliseconds(600))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let cg = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                Issue.record("render failed: \(name)")
                continue
            }
            try png.write(to: URL(fileURLWithPath: (out as NSString).appendingPathComponent("\(name).png")))
        }
    }
}
