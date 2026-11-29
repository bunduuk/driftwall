import SwiftUI
import ImageIO

/// Downloads Wallhaven pictures, shrinks them to the size they are shown at, and keeps them
/// on disk. Previews built from the full picture stay sharp on Retina screens.
actor RemoteImageStore {
    static let shared = RemoteImageStore()

    private let memory: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 60
        cache.totalCostLimit = 120_000_000
        return cache
    }()

    func clear() { memory.removeAllObjects() }
    private var pruned = false
    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private let limit = 3

    /// Where a downloaded picture is kept. The name is a hash of the whole address, so a small and a
    /// full-size version of the same picture never overwrite each other.
    static func file(for address: String) -> URL {
        folder.appendingPathComponent(Net.fileName(for: address))
    }

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Driftwall/previews", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Preview pictures older than a week are deleted, so the cache never grows without end.
    private func pruneOldFiles() {
        guard !pruned else { return }
        pruned = true
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date < cutoff { try? FileManager.default.removeItem(at: file) }
        }
    }

    func image(_ urlString: String, maxPixel: Int) async -> NSImage? {
        pruneOldFiles()
        let key = "\(urlString)#\(maxPixel)"
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let task = inflight[key] { return await task.value }
        let task = Task<NSImage?, Never> { await self.load(urlString, maxPixel: maxPixel) }
        inflight[key] = task
        let result = await task.value
        inflight[key] = nil
        if let result {
            let pixels = (result.representations.first.map { $0.pixelsWide * $0.pixelsHigh }) ?? maxPixel * maxPixel
            memory.setObject(result, forKey: key as NSString, cost: pixels * 4)
        }
        return result
    }

    private func acquire() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
    }

    private func load(_ urlString: String, maxPixel: Int) async -> NSImage? {
        guard Net.isSafe(URL(string: urlString)) else { return nil }
        let file = Self.file(for: urlString)
        await acquire()
        defer { release() }
        return await Task.detached(priority: .userInitiated) { () -> NSImage? in
            var data = try? Data(contentsOf: file)
            if data == nil {
                guard let fetched = try? await Wallhaven.download(urlString) else { return nil }
                try? fetched.write(to: file, options: .atomic)
                data = fetched
            }
            guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }.value
    }
}

/// Shows the small version at once, then swaps in a sharp one.
struct RemoteImage: View {
    let item: Wallhaven.Item
    var maxPixel = 1000
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.06)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .clipped()
        .task(id: item.id) {
            if let small = await RemoteImageStore.shared.image(item.thumbs.large, maxPixel: 400) {
                if image == nil { image = small }
            }
            if let sharp = await RemoteImageStore.shared.image(item.path, maxPixel: maxPixel) {
                withAnimation(.easeOut(duration: 0.25)) { image = sharp }
            }
        }
    }
}
