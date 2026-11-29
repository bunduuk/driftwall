import AppKit
import UniformTypeIdentifiers

/// One place that turns dropped or chosen pictures into library photos.
enum ImageDrop {
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "gif", "bmp"]

    static func isPicture(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    /// Adds the pictures among `urls` and returns how many went in.
    @MainActor
    @discardableResult
    static func add(_ urls: [URL]) -> Int {
        let pictures = urls.filter { isPicture($0) }
        guard !pictures.isEmpty else { return 0 }
        return Engine.shared.importPhotos(pictures)
    }

    /// Reads dragged items, adds the pictures and tells you how many.
    static func load(_ providers: [NSItemProvider], done: @escaping @MainActor (Int) -> Void) {
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    if let url { urls.append(url) }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            Task { @MainActor in done(add(urls)) }
        }
    }

    /// The file picker, for when dragging is not handy.
    @MainActor
    static func choose(done: @escaping @MainActor (Int) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.message = "Choose pictures to add to Driftwall"
        if panel.runModal() == .OK { done(add(panel.urls)) }
    }

    @MainActor
    static func report(_ count: Int) {
        Navigation.shared.showToast(count > 0 ? "Added \(count) picture\(count == 1 ? "" : "s") to your library"
                                              : "No new pictures were added")
    }
}
