import SwiftUI

/// Decoded pictures stay in memory and on disk: lists no longer reload and flash avatars while scrolling.
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, UIImage>()
    private let lock = NSLock()
    private var inflight: [URL: Task<UIImage?, Never>] = [:]

    init() {
        cache.countLimit = 500
        cache.totalCostLimit = 160 * 1024 * 1024
        URLCache.shared = URLCache(memoryCapacity: 48 * 1024 * 1024, diskCapacity: 400 * 1024 * 1024)
    }

    func cached(_ u: URL) -> UIImage? { cache.object(forKey: u as NSURL) }

    func load(_ u: URL) async -> UIImage? {
        if let c = cached(u) { return c }
        let t: Task<UIImage?, Never> = lock.withLock {
            if let e = inflight[u] { return e }
            let n = Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let (d, _) = try? await URLSession.shared.data(from: u), let i = UIImage(data: d) else { return nil }
                return i.preparingForDisplay() ?? i
            }
            inflight[u] = n
            return n
        }
        let r = await t.value
        lock.withLock { inflight[u] = nil }
        if let r = r {
            cache.setObject(r, forKey: u as NSURL, cost: Int(r.size.width * r.size.height * 4 * r.scale * r.scale))
        }
        return r
    }
}

/// Drop-in for AsyncImage with a memory cache.
struct CImage<Content: View, Placeholder: View>: View {
    let url: URL?
    let content: (Image) -> Content
    let placeholder: () -> Placeholder
    @State private var ui: UIImage?

    init(url: URL?, @ViewBuilder content: @escaping (Image) -> Content, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url; self.content = content; self.placeholder = placeholder
        _ui = State(initialValue: url.flatMap { ImageCache.shared.cached($0) })
    }

    var body: some View {
        Group {
            if let ui = ui { content(Image(uiImage: ui)) } else { placeholder() }
        }
        .task(id: url) {
            guard let u = url else { ui = nil; return }
            if let c = ImageCache.shared.cached(u) { ui = c; return }
            ui = await ImageCache.shared.load(u)
        }
    }
}
