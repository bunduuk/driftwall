import SwiftUI
import ImageIO

@MainActor
final class PhoneLibrary: ObservableObject {
    @Published var isSetUp = SyncFolder.isChosen
    @Published private(set) var pictures: [PhonePicture] = []
    @Published private(set) var current: NowShowing?
    @Published var message: String?
    @Published private(set) var loading = false

    func setFolder(_ url: URL) {
        do {
            try SyncFolder.remember(url)
            isSetUp = true
            Task { await reload() }
        } catch {
            message = "Could not keep access to that folder. \(error.localizedDescription)"
        }
    }

    func forgetFolder() {
        SyncFolder.forget()
        isSetUp = false
        pictures = []
        current = nil
    }

    func reload() async {
        guard isSetUp else { return }
        loading = true
        defer { loading = false }
        do {
            let (index, now) = try await Task.detached(priority: .userInitiated) {
                (try SyncFolder.index(), SyncFolder.now())
            }.value
            pictures = index.pictures
            current = now
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    /// Makes this the wallpaper on both: the Mac follows within a minute; the phone changes when the shortcut runs.
    func use(_ picture: PhonePicture) {
        do {
            try SyncFolder.choose(picture.id)
            current = NowShowing(id: picture.id, changedAt: Date(), by: "phone")
            runShortcut()
        } catch {
            message = error.localizedDescription
        }
    }

    /// Runs the person's "Driftwall" shortcut, so the phone changes straight away.
    func runShortcut() {
        guard let url = URL(string: "shortcuts://run-shortcut?name=Driftwall") else { return }
        UIApplication.shared.open(url)
    }
}

/// Small copies for the grid, made off the main thread and a few at a time.
actor Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, UIImage>()
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init() { cache.totalCostLimit = 60_000_000 }

    func image(for picture: PhonePicture, maxPixel: Int = 400) async -> UIImage? {
        let key = "\(picture.file)#\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        if running >= 3 { await withCheckedContinuation { waiting.append($0) } } else { running += 1 }
        defer { if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() } }
        let image = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let data = try? SyncFolder.imageData(picture),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }.value
        if let image { cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4)) }
        return image
    }
}
