import SwiftUI

/// The pictures a style would bring next: the best ones you do not have yet.
/// Looked up one style at a time and remembered for a quarter of an hour, so the sources are never hammered.
@MainActor
final class Upcoming: ObservableObject {
    static let shared = Upcoming()

    @Published private(set) var items: [String: [Wallhaven.Item]] = [:]
    @Published private(set) var empty: Set<String> = []     // looked, and there was nothing new
    private var stamp: [String: Date] = [:]
    private var queue: [Style] = []
    private var running = false

    func request(_ style: Style) {
        if let when = stamp[style.id], Date().timeIntervalSince(when) < 900 { return }
        guard !queue.contains(where: { $0.id == style.id }) else { return }
        queue.append(style)
        guard !running else { return }
        running = true
        Task { await work() }
    }

    /// Forget what was found, for example after the style's filters changed.
    func refresh(_ styleID: String) {
        stamp[styleID] = nil
        items[styleID] = nil
        empty.remove(styleID)
        if let style = Engine.shared.allStyles.first(where: { $0.id == styleID }) { request(style) }
    }

    private func work() async {
        while !queue.isEmpty {
            let style = queue.removeFirst()
            await load(style)
        }
        running = false
    }

    private func load(_ style: Style) async {
        let engine = Engine.shared
        let hidden = Set(engine.settings.hiddenItems)
        let owned = Set(engine.entries.map { $0.id })
        var found: [Wallhaven.Item] = []
        var failed = false
        var page = 1
        while found.count < 3 && page <= 2 {
            var lists: [[Wallhaven.Item]] = []
            for source in engine.activeSources {
                do {
                    let list = try await Sources.search(source, style: style, page: page, colors: nil,
                                                        pexelsKey: engine.settings.pexelsKey,
                                                        unsplashKey: engine.settings.unsplashKey, lenient: true)
                    lists.append(list.filter { !hidden.contains($0.id) && !owned.contains($0.id) })
                } catch {
                    failed = true
                }
            }
            var row = 0
            while lists.contains(where: { row < $0.count }) {
                for list in lists where row < list.count { found.append(list[row]) }
                row += 1
            }
            if lists.allSatisfy({ $0.isEmpty }) { break }
            page += 1
        }
        // A source that failed is not the same as nothing new: try again next time.
        if failed && found.isEmpty { return }
        stamp[style.id] = Date()
        items[style.id] = Array(found.prefix(4))
        if found.isEmpty {
            empty.insert(style.id)
            engine.autoSwapIfDry(style)
        } else {
            empty.remove(style.id)
        }
    }
}

/// A small picture of something a style would bring next.
struct UpcomingThumb: View {
    let item: Wallhaven.Item
    var size = CGSize(width: 56, height: 36)
    @State private var image: NSImage?
    @State private var box = FrameBox()

    var body: some View {
        Color.white.opacity(0.06)
            .frame(width: size.width, height: size.height)
            .liveFrame(box)
            .overlay {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.black.opacity(0.4), lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onTapGesture { Navigation.shared.expand(.remote(item), from: box.frame, radius: 8) }
            .tip("Click to see it large")
            .task(id: item.id) {
                image = await RemoteImageStore.shared.image(item.thumbs.small, maxPixel: 220)
            }
    }
}

/// Up to three upcoming pictures overlapping, or quiet placeholders while they load.
struct UpcomingStrip: View {
    let style: Style
    var size = CGSize(width: 56, height: 36)
    @ObservedObject private var upcoming = Upcoming.shared

    var body: some View {
        HStack(spacing: -12) {
            if let list = upcoming.items[style.id], !list.isEmpty {
                ForEach(Array(list.prefix(3))) { item in UpcomingThumb(item: item, size: size) }
            } else {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(upcoming.empty.contains(style.id) ? 0.03 : 0.07))
                        .frame(width: size.width, height: size.height)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.black.opacity(0.3), lineWidth: 1.5))
                }
            }
        }
        .task { Upcoming.shared.request(style) }
    }
}
