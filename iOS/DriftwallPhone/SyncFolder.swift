import Foundation

enum SyncError: LocalizedError {
    case noFolder, wrongFolder, noPictures, unreadable(String)

    var errorDescription: String? {
        switch self {
        case .noFolder: return "Open Driftwall and choose the Driftwall Sync folder first."
        case .wrongFolder: return "That folder has no Driftwall pictures yet. On your Mac, turn on Sync with iPhone in Devices, wait a few minutes, then try again."
        case .noPictures: return "There are no wallpapers to use yet. Turn on Sync with iPhone on your Mac."
        case .unreadable(let why): return "Could not read the Driftwall Sync folder. \(why)"
        }
    }
}

/// Reads and writes the shared iCloud Drive folder. Works without the app on screen, so Shortcuts can use it.
enum SyncFolder {
    private static let bookmarkKey = "syncFolderBookmark"

    static var isChosen: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    /// Remembers the folder the person picked, so it can be opened again later and in the background.
    static func remember(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: bookmarkKey) }

    /// Runs `body` with the folder open.
    static func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { throw SyncError.noFolder }
        var stale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        } catch {
            throw SyncError.unreadable(error.localizedDescription)
        }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
        return try body(url)
    }

    /// Reads a file, downloading it from iCloud first if it is not on the phone yet.
    static func read(_ url: URL) throws -> Data {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(SyncError.unreadable("Nothing was read."))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            result = Result { try Data(contentsOf: readable) }
        }
        if let coordinationError { throw SyncError.unreadable(coordinationError.localizedDescription) }
        return try result.get()
    }

    static func write(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writable in
            do { try data.write(to: writable, options: .atomic) } catch { failure = error }
        }
        if let error = coordinationError ?? failure { throw SyncError.unreadable(error.localizedDescription) }
    }

    // MARK: The shared files

    static func index() throws -> PhoneIndex {
        try withFolder { folder in
            let file = folder.appendingPathComponent(SyncFormat.indexFile)
            guard let data = try? read(file) else { throw SyncError.wrongFolder }
            do {
                return try SyncFormat.decoder.decode(PhoneIndex.self, from: data)
            } catch {
                throw SyncError.unreadable("The list of pictures is damaged.")
            }
        }
    }

    static func now() -> NowShowing? {
        try? withFolder { folder in
            let data = try read(folder.appendingPathComponent(SyncFormat.nowFile))
            return try SyncFormat.decoder.decode(NowShowing.self, from: data)
        }
    }

    /// Tells the Mac which wallpaper the phone chose.
    static func choose(_ id: String) throws {
        let now = NowShowing(id: id, changedAt: Date(), by: "phone")
        let data = try SyncFormat.encoder.encode(now)
        try withFolder { folder in try write(data, to: folder.appendingPathComponent(SyncFormat.nowFile)) }
    }

    static func imageData(_ picture: PhonePicture) throws -> Data {
        try withFolder { folder in
            try read(folder.appendingPathComponent(SyncFormat.pictureFolder).appendingPathComponent(picture.file))
        }
    }

    /// The picture to set. `next` picks a new one and tells the Mac; otherwise it is the one on the Mac.
    static func pick(next: Bool) throws -> (PhonePicture, Data) {
        let pictures = try index().pictures
        guard !pictures.isEmpty else { throw SyncError.noPictures }
        let current = now()
        var choice: PhonePicture?
        if next {
            choice = pictures.filter { $0.id != current?.id }.randomElement() ?? pictures.randomElement()
            if let choice { try? choose(choice.id) }
        } else {
            choice = pictures.first { $0.id == current?.id }
                ?? pictures.first { $0.liked }
                ?? pictures.first
        }
        guard let choice else { throw SyncError.noPictures }
        return (choice, try imageData(choice))
    }
}
