import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum Thumbnails {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        cache.totalCostLimit = 80_000_000      // about 80 MB of pictures, however many there are
        return cache
    }()

    /// Frees every cached thumbnail, for example when the window closes.
    static func clear() { cache.removeAllObjects() }

    static func load(_ url: URL, maxPixel: Int = 640) async -> NSImage? {
        let key = "\(url.path)#\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image = await ThumbnailLoader.shared.load(url, maxPixel: maxPixel, key: key as String)
        if let image {
            let cost = (image.representations.first.map { $0.pixelsWide * $0.pixelsHigh } ?? maxPixel * maxPixel) * 4
            cache.setObject(image, forKey: key, cost: cost)
        }
        return image
    }

    /// Decodes a thumbnail now, off the main thread, so drawing it later costs nothing.
    fileprivate static func decode(_ url: URL, maxPixel: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

/// Makes thumbnails a few at a time, and never makes the same one twice at once.
/// Scrolling a big library used to start a decode for every tile in one go.
private actor ThumbnailLoader {
    static let shared = ThumbnailLoader()

    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private let limit = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))

    func load(_ url: URL, maxPixel: Int, key: String) async -> NSImage? {
        if let task = inflight[key] { return await task.value }
        let task = Task<NSImage?, Never> {
            await self.acquire()
            defer { self.release() }
            if Task.isCancelled { return nil }
            return await Task.detached(priority: .utility) { Thumbnails.decode(url, maxPixel: maxPixel) }.value
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil
        return image
    }

    private func acquire() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
    }
}

enum LibraryFilter { case all, liked, mine }

struct LibraryPage: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var nav = Navigation.shared
    @State private var selecting = false
    @State private var selected = Set<String>()
    @State private var dropping = false
    @State private var collectionID: String?
    @State private var colourHex: String?
    @State private var naming = false
    @State private var newName = ""

    private var filter: LibraryFilter { nav.libraryFilter }

    private var shown: [LibraryEntry] {
        engine.entries
            .filter { entry in
                guard !entry.disliked else { return false }
                switch filter {
                case .all: return true
                case .liked: return entry.liked == true
                case .mine: return entry.isMine
                }
            }
            .filter { entry in
                if let collectionID, entry.collections?.contains(collectionID) != true { return false }
                if let colourHex, entry.tone != colourHex { return false }
                return true
            }
            .sorted { $0.addedAt > $1.addedAt }
    }

    private var activeCollection: WallCollection? {
        engine.settings.collections.first { $0.id == collectionID }
    }

    private func createCollection() {
        let name = newName
        newName = ""
        naming = false
        if let made = engine.addCollection(named: name) { collectionID = made.id }
    }

    /// Collections, a colour filter, and a way to play only one collection.
    private var collectionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                FilterChip(title: "Any collection", selected: collectionID == nil) { collectionID = nil }
                ForEach(engine.settings.collections) { collection in
                    FilterChip(title: collection.name, selected: collectionID == collection.id) {
                        collectionID = collectionID == collection.id ? nil : collection.id
                    }
                }
                if naming {
                    GlassTextField(placeholder: "Name", text: $newName)
                        .frame(width: 160)
                        .onSubmit { createCollection() }
                    Button("Create") { createCollection() }
                        .buttonStyle(PrimaryButtonStyle(compact: true))
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Cancel") { naming = false; newName = "" }
                        .buttonStyle(GhostButtonStyle())
                } else {
                    Button { naming = true } label: { Label("New collection", systemImage: "plus") }
                        .buttonStyle(GhostButtonStyle())
                }
                ColourPicker(selection: $colourHex)
            }
            if let collection = activeCollection {
                HStack(spacing: 10) {
                    Toggle("Only change to wallpapers in \(collection.name)", isOn: Binding(
                        get: { engine.settings.playCollection == collection.id },
                        set: { engine.settings.playCollection = $0 ? collection.id : nil }))
                        .toggleStyle(.switch).tint(Theme.orange).font(Typo.small)
                    Spacer()
                    Button("Delete collection") {
                        engine.deleteCollection(collection)
                        collectionID = nil
                    }
                    .buttonStyle(GhostButtonStyle())
                    .tip("The wallpapers stay in your library")
                }
            }
        }
    }

    var body: some View {
        let list = shown      // filtered and sorted once per update, not four times
        return PageScaffold {
            HStack(alignment: .bottom) {
                PageHeader(title: "Library", subtitle: "\(list.count) wallpapers")
                Spacer()
                HStack(spacing: 8) {
                    FilterChip(title: "All", selected: filter == .all) { setFilter(.all) }
                    FilterChip(title: "Liked", selected: filter == .liked) { setFilter(.liked) }
                    FilterChip(title: "Mine", selected: filter == .mine) { setFilter(.mine) }
                }
            }

            HStack(spacing: 10) {
                Button { addPhotos() } label: {
                    Label("Add photos", systemImage: "plus")
                }
                .buttonStyle(PrimaryButtonStyle(compact: true))
                .tip("Add your own photos", below: true)

                if filter == .mine && !list.isEmpty {
                    if selecting {
                        Button("Delete \(selected.count)") { deleteSelected() }
                            .buttonStyle(GhostButtonStyle())
                            .disabled(selected.isEmpty)
                            .tip("Delete the ticked photos", below: true)
                        Button("Done") { selecting = false; selected = [] }
                            .buttonStyle(GhostButtonStyle())
                    } else {
                        Button("Select") { selecting = true }
                            .buttonStyle(GhostButtonStyle())
                            .tip("Pick photos to delete", below: true)
                    }
                }
                Spacer()
                Text("or drop photos here")
                    .font(Typo.small).foregroundColor(Theme.text2)
            }

            collectionBar

            if selecting {
                Text("Tick the photos you want to delete, then press Delete.")
                    .font(Typo.body).foregroundStyle(Theme.orange)
            }

            if list.isEmpty {
                switch filter {
                case .mine:
                    EmptyState(icon: "photo.badge.plus", title: "No photos of your own yet",
                               detail: "Add photos. Driftwall copies them into its folder and mixes them in.")
                case .liked:
                    EmptyState(icon: "heart", title: "Nothing liked yet",
                               detail: "Tap the heart on a wallpaper you love.")
                case .all:
                    EmptyState(icon: "photo.on.rectangle.angled", title: "No wallpapers yet",
                               detail: "Wallpapers appear here as Driftwall downloads them.")
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                    ForEach(list) { entry in
                        WallTile(entry: entry, selecting: selecting, isSelected: selected.contains(entry.id)) {
                            if selected.contains(entry.id) { selected.remove(entry.id) } else { selected.insert(entry.id) }
                        }
                    }
                }
            }
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Theme.orange, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            handleDrop(providers)
        }
        .onAppear {
            if nav.selectMine {
                nav.selectMine = false
                selecting = true
            }
        }
    }

    private func setFilter(_ new: LibraryFilter) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { nav.libraryFilter = new }
        selecting = false
        selected = []
    }

    private func addPhotos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose photos to add to Driftwall"
        if panel.runModal() == .OK {
            engine.importPhotos(panel.urls)
            nav.libraryFilter = .mine
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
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
            engine.importPhotos(urls)
            nav.libraryFilter = .mine
        }
        return true
    }

    private func deleteSelected() {
        let count = selected.count
        guard Confirm.ask("Delete \(count) photo\(count == 1 ? "" : "s")?",
                          "They are removed from Driftwall's folder. The originals stay where they were.",
                          button: "Delete") else { return }
        engine.deletePhotos(ids: selected)
        selected = []
        selecting = false
    }
}

/// An image-only tile. Hover shows the actions; click opens it large.
struct WallTile: View {
    @EnvironmentObject var engine: Engine
    let entry: LibraryEntry
    var selecting = false
    var isSelected = false
    var onToggle: () -> Void = {}
    @State private var image: NSImage?
    @State private var hovering = false
    @State private var box = FrameBox()
    @ObservedObject private var nav = Navigation.shared

    private var isCurrent: Bool { entry.id == engine.currentID }
    /// While this picture is shown large, the small tile steps aside so the two never overlap.
    private var isLifted: Bool { nav.expanded?.key == "l-" + entry.id }

    var body: some View {
        Color.clear
            .aspectRatio(16 / 10, contentMode: .fit)
            .liveFrame(box)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill().allowsHitTesting(false)
                } else {
                    Color.white.opacity(0.06)
                }
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                if isCurrent {
                    Text("On screen")
                        .font(Typo.label)
                        .foregroundColor(Theme.ink)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.accent, in: Capsule())
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if selecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundColor(isSelected ? Theme.orange : .white)
                        .shadow(radius: 4)
                        .padding(10)
                } else if !hovering && (entry.liked == true || engine.isShared(entry)) {
                    HStack(spacing: 6) {
                        if engine.isShared(entry) {
                            Image(systemName: "person.2.fill").foregroundColor(.white)
                        }
                        if entry.liked == true {
                            Image(systemName: "heart.fill").foregroundColor(.red)
                        }
                    }
                    .padding(10)
                    .shadow(radius: 4)
                }
            }
            .overlay(alignment: .bottom) {
                if hovering && !selecting {
                    HStack(spacing: 10) {
                        if !isCurrent {
                            Button("Set") { engine.setWallpaper(entry) }
                                .buttonStyle(PrimaryButtonStyle(compact: true))
                                .tip("Use it on your screen now")
                        }
                        Spacer()
                        Button { Household.shared.share(entry) } label: {
                            Image(systemName: "person.2").foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                        .tip("Share with your household")
                        Button { engine.toggleLike(entry) } label: {
                            Image(systemName: entry.liked == true ? "heart.fill" : "heart")
                                .foregroundColor(entry.liked == true ? .red : .white)
                        }
                        .buttonStyle(.plain)
                        .tip("Keep forever")
                        Button { remove() } label: {
                            Image(systemName: "trash").foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                        .tip(entry.isMine ? "Delete my photo" : "Remove")
                    }
                    .padding(10)
                    .background(LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isSelected ? Theme.orange : (isCurrent ? Theme.orange : Color.white.opacity(0.12)),
                            lineWidth: (isCurrent || isSelected) ? 2 : 1)
            )
            .shadow(color: .black.opacity(hovering ? 0.45 : 0.2), radius: hovering ? 14 : 6, y: 4)
            .scaleEffect(hovering && !selecting ? 1.02 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onHover { hovering = $0 }
            .onTapGesture {
                if selecting { onToggle() } else { Navigation.shared.expand(.local(entry.id), from: box.frame) }
            }
            .contextMenu {
                if engine.settings.collections.isEmpty {
                    Text("Make a collection in the Library first")
                } else {
                    ForEach(engine.settings.collections) { collection in
                        Button {
                            engine.toggle(entry, in: collection)
                        } label: {
                            Label(collection.name,
                                  systemImage: entry.collections?.contains(collection.id) == true ? "checkmark.circle.fill" : "circle")
                        }
                    }
                }
            }
            .task { image = await Thumbnails.load(engine.url(for: entry)) }
            .opacity(isLifted ? 0 : 1)
            .animation(nil, value: isLifted)
    }

    private func remove() {
        if entry.isMine,
           !Confirm.ask("Delete this photo?", "It is removed from Driftwall's folder. The original stays where it was.", button: "Delete") {
            return
        }
        engine.removeFromLibrary(entry)
    }
}
