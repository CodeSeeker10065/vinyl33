import AppKit
import Metal
import QuartzCore
import SwiftUI
import WebKit
@testable import Vinyl33

/// The whole window (`RootView`: the deck, the wall, the tour over them) in
/// a window that's never ordered front: nothing on screen, no web page, no
/// network, no player.
@MainActor
final class TourRig {
    let state = PlayerState()
    let wall: AlbumWallModel
    let tour: WelcomeTour
    let whatsNew: WhatsNewModel
    let updates: UpdateChecker
    /// Records for friends, on a shelf of its own (in no file).
    let gifts: GiftPost
    let shelf = ShelfStore(folder: nil, checksAlbums: false)
    let controller: PlayerController
    let memory = WelcomeTourMemory(defaults: WhatsNewFiles.scratchDefaults())
    let window: NSWindow
    let hosting: CountingHostingView<AnyView>
    var isFull = true
    var dialog = false

    /// `pixels`: to a point, as on a screen that isn't this Mac's.
    init(size: CGSize = CGSize(width: 1280, height: 720), pixels: CGFloat? = nil, covers: Int = 36, still: Bool = false, song: Bool = true,
         like: PlayerState.LikeStatus = .indifferent, update: Bool = false, history: HistoryStore? = nil) {
        _ = NSApplication.shared
        updates = update ? UpdateChecker(pretend: PretendUpdate(version: "9.9.9", notes: "", installs: true)) : .shared
        let staged = AlbumWallRenderTests.stagedModel()
        let items = Array(staged.items.prefix(covers))
        let state = state
        wall = AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { items.isEmpty ? nil : items }, library: { [] }, recents: { [] }))
        for (key, image) in staged.images.images { wall.images.put(image, for: key) }
        wall.images.put(WhatsNewRenderTests.cover, for: "cover:playing")
        wall.watchesPointer = false
        tour = WelcomeTour(state: state, memory: memory)
        whatsNew = WhatsNewModel(version: "1.1.12", notes: .empty,
                                 memory: WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults()), folder: nil)
        if song {
            (state.title, state.artist, state.likeStatus) = ("Slow Rotation", "Nova Lane", like)
            (state.position, state.duration, state.fetchedAt) = (292, 332, .now)
            state.artwork = WhatsNewRenderTests.cover
            state.artworkURL = URL(string: "cover:playing")
        }
        let history = history ?? HistoryStore()
        let web = WKWebView(frame: .zero)
        gifts = GiftPost(store: shelf)
        controller = PlayerController(state: state, bridge: WebBridge(webView: web), history: history)
        hosting = CountingHostingView(rootView: AnyView(RootView(
            state: state, history: history, commands: controller, webView: web, wall: wall, whatsNew: whatsNew,
            tour: tour, gifts: gifts, updates: updates, onChangeMode: { _ in })))
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = RigWindow(contentRect: hosting.frame, styleMask: [.titled, .resizable, .fullSizeContentView],
                               backing: .buffered, defer: false)
        window.pixels = pixels
        self.window = window
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front: it stays invisible

        wall.isFullWindow = { [weak self] in self?.isFull == true }
        tour.isFullWindow = wall.isFullWindow
        tour.isInterrupted = { [weak self] in self?.dialog == true || self?.whatsNew.isShown == true }
        tour.prefersReducedMotion = { still }
        whatsNew.isFullWindow = wall.isFullWindow
        whatsNew.takeTurns(with: wall)
        tour.takeTurns(with: wall)
        gifts.takeTurns(wall: wall, whatsNew: whatsNew, tour: tour) { [weak self] in self?.dialog == true }
        gifts.prefersReducedMotion = { still }
        hosting.layoutSubtreeIfNeeded()
    }

    /// The first song: it brings up the deck.
    func play() async throws {
        try await settle(0.1)
        state.isPlaying = true
        try await settle(0.6)
    }

    func settle(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    /// However slow the machine: the limit is only for what never comes.
    @discardableResult
    func wait(until done: () -> Bool) async throws -> Bool {
        let end = Date.now.addingTimeInterval(60)
        while !done(), Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
        return done()
    }

    /// The tour's own view, while there is one.
    var view: TourView? {
        func find(_ view: NSView) -> TourView? {
            (view as? TourView) ?? view.subviews.lazy.compactMap { find($0) }.first
        }
        return find(hosting)
    }

    func resize(to size: CGSize) {
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
    }

    func layerCount() -> Int {
        func count(_ layer: CALayer) -> Int { 1 + (layer.mask.map(count) ?? 0) + (layer.sublayers ?? []).map(count).reduce(0, +) }
        return hosting.layer.map(count) ?? 0
    }

    // MARK: Compositing offscreen

    /// The window as Core Animation composites it (shadows, masks and
    /// running animations and all), at twice the size.
    final class Camera {
        let queue: MTLCommandQueue
        let texture: MTLTexture
        let renderer: CARenderer

        let root: CALayer

        @MainActor init?(_ root: CALayer, size: CGSize, scale: Int = 2) {
            self.root = root
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: Int(size.width) * scale, height: Int(size.height) * scale, mipmapped: false)
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .managed
            guard let texture = device.makeTexture(descriptor: desc) else { return nil }
            (self.queue, self.texture) = (queue, texture)
            renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue as String: queue])
            renderer.layer = root
            renderer.bounds = CGRect(x: 0, y: 0, width: size.width * CGFloat(scale), height: size.height * CGFloat(scale))
        }

        /// One frame; how long the GPU and the encoding took together, ms.
        @discardableResult
        @MainActor func shoot(at time: CFTimeInterval = CACurrentMediaTime(), sync: Bool = false) -> Double {
            let t0 = CACurrentMediaTime()
            renderer.beginFrame(atTime: time, timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            guard let buffer = queue.makeCommandBuffer() else { return 0 }
            if sync, let encoder = buffer.makeBlitCommandEncoder() {
                encoder.synchronize(resource: texture)
                encoder.endEncoding()
            }
            buffer.commit()
            buffer.waitUntilCompleted()
            return (CACurrentMediaTime() - t0) * 1000
        }

        /// A frame's time at full size: the middle one and the 95th in 100.
        @MainActor func median(of frames: Int) async -> (Double, Double) {
            let before = (root.anchorPoint, root.position, root.transform)
            var times: [Double] = []
            for frame in 0..<(frames + 5) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                (root.anchorPoint, root.position) = (.zero, .zero)
                root.transform = CATransform3DMakeScale(CGFloat(texture.width) / root.bounds.width,
                                                        CGFloat(texture.height) / root.bounds.height, 1)
                CATransaction.commit()
                let ms = shoot()
                if frame >= 5 { times.append(ms) }
                try? await Task.sleep(for: .milliseconds(15))
            }
            (root.anchorPoint, root.position, root.transform) = before
            times.sort()
            return (times[times.count / 2], times[times.count * 95 / 100])
        }

        /// (The first frames are still taking the window's layers in.)
        @MainActor func png() async -> Data? {
            let before = (root.anchorPoint, root.position, root.transform)
            func enlarge() {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                (root.anchorPoint, root.position) = (.zero, .zero)
                root.transform = CATransform3DMakeScale(CGFloat(texture.width) / root.bounds.width,
                                                        CGFloat(texture.height) / root.bounds.height, 1)
                CATransaction.commit()
            }
            for _ in 0..<5 {
                enlarge()
                shoot()
                try? await Task.sleep(for: .milliseconds(30))
            }
            enlarge()
            shoot(sync: true)
            (root.anchorPoint, root.position, root.transform) = before
            let w = texture.width, h = texture.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            // Metal's first row is the bottom one.
            var upright = Data(capacity: bytes.count)
            for row in (0..<h).reversed() { upright.append(contentsOf: bytes[(row * w * 4)..<((row + 1) * w * 4)]) }
            guard let provider = CGDataProvider(data: upright as CFData),
                  let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
                                                               | CGBitmapInfo.byteOrder32Little.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { return nil }
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }
    }

    func camera() -> Camera? { hosting.layer.flatMap { Camera($0, size: hosting.bounds.size) } }
}

/// As if on a screen of so many pixels to a point, whatever screen there is.
private final class RigWindow: NSWindow {
    var pixels: CGFloat?
    override var backingScaleFactor: CGFloat { pixels ?? super.backingScaleFactor }
}
