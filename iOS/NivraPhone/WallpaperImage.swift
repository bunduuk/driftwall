import SwiftUI
import ImageIO

/// A stored wallpaper, shrunk off the main thread and kept in memory so it shows at once next time.
struct WallpaperImage: View {
    let id: String
    var maxPixel = 400
    @State private var image: UIImage?

    init(id: String, maxPixel: Int = 400) {
        self.id = id
        self.maxPixel = maxPixel
        _image = State(initialValue: ImageCache.cached(id, maxPixel))
    }

    var body: some View {
        Rectangle()
            .fill(Color(.secondarySystemBackground))
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: id) {
                image = ImageCache.cached(id, maxPixel)
                if image == nil { image = await ImageCache.load(id, maxPixel) }
            }
    }
}

enum ImageCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    private static func key(_ id: String, _ size: Int) -> NSString { "\(id)#\(size)" as NSString }

    static func cached(_ id: String, _ size: Int) -> UIImage? { cache.object(forKey: key(id, size)) }

    static func load(_ id: String, _ size: Int) async -> UIImage? {
        let url = Storage.url(for: id)
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ]
            guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: thumb)
        }.value
        if let image { cache.setObject(image, forKey: key(id, size)) }
        return image
    }
}
