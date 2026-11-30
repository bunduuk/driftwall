import AppKit
import SwiftUI

@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()

    @Published var settings = AppSettings() {
        didSet {
            Store.save(settings, to: "settings.json")
            if oldValue.intervalMinutes != settings.intervalMinutes { restartTimer() }
            Wallhaven.allowSmaller.value = settings.upscaleImports
            if oldValue.shortcutsEnabled != settings.shortcutsEnabled
                || oldValue.nextKey != settings.nextKey || oldValue.likeKey != settings.likeKey {
                applyShortcuts()
            }
        }
    }
    @Published var entries: [LibraryEntry] = []
    @Published var status = "Starting"
    @Published var currentID: String?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private var timer: Timer?
    private var refilling = false
    private var lastAlert = Date.distantPast
    private var started = false
    private var lastWakeChange = Date.distantPast
    private var upscaling = false
    private var upscaleFailed = Set<String>()

    // MARK: - Displays and sharing

    func enabledScreens() -> [NSScreen] {
        NSScreen.screens.filter { !settings.disabledDisplays.contains(Displays.id($0)) }
    }

    /// Adds an image from outside (for example a wallpaper shared by your household).
    @discardableResult
    func importFile(_ source: URL, id: String, sourceURL: String) -> Bool {
        guard !entries.contains(where: { $0.id == id }) else { return true }
        guard Net.isPlainID(id) else { status = "That shared wallpaper had an unsafe name"; return false }
        let ext = Net.safeExtension(source.pathExtension)
        let dest = Store.images.appendingPathComponent("\(id).\(ext)")
        do {
            if !FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.copyItem(at: source, to: dest)
            }
        } catch {
            status = "Could not add the shared wallpaper"
            return false
        }
        guard let size = Images.pixelSize(dest) else {
            try? FileManager.default.removeItem(at: dest)
            status = "The shared file is not an image"
            return false
        }
        entries.append(LibraryEntry(
            id: id,
            file: dest.lastPathComponent,
            styleID: "shared",
            sourceURL: sourceURL,
            width: size.width,
            height: size.height,
            bytes: Images.fileSize(dest),
            timesShown: 0,
            disliked: false,
            addedAt: Date()
        ))
        saveLibrary()
        status = "Added a shared wallpaper"
        return true
    }

    /// True for a picture someone shared with you, or one you have shared.
    func isShared(_ entry: LibraryEntry) -> Bool {
        entry.styleID == "shared" || settings.shareLog.contains { $0.entryID == entry.id }
    }

    // MARK: - Your own photos

    var myPhotoCount: Int { entries.filter { $0.isMine }.count }

    /// Copies photos into Driftwall's folder and adds them to the rotation.
    @discardableResult
    func importPhotos(_ urls: [URL], kind: String = "mine") -> Int {
        var added = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let id = "\(kind)-" + String(UUID().uuidString.prefix(8)).lowercased()
            let ext = Net.safeExtension(url.pathExtension)
            let dest = Store.images.appendingPathComponent("\(id).\(ext)")
            guard (try? FileManager.default.copyItem(at: url, to: dest)) != nil else { continue }
            guard let size = Images.pixelSize(dest) else {
                try? FileManager.default.removeItem(at: dest)
                continue
            }
            entries.append(LibraryEntry(
                id: id,
                file: dest.lastPathComponent,
                styleID: kind,
                sourceURL: "",
                width: size.width,
                height: size.height,
                bytes: Images.fileSize(dest),
                timesShown: 0,
                disliked: false,
                addedAt: Date()
            ))
            added += 1
        }
        saveLibrary()
        status = added == 0 ? "No photos were added" : "Added \(added) photo\(added == 1 ? "" : "s")"
        if added > 0 { Task { await upscaleSmallImports() } }
        return added
    }

    /// Upscales your own photos and art that are below 4K, one at a time.
    func upscaleSmallImports() async {
        guard settings.upscaleImports, !upscaling else { return }
        upscaling = true
        defer { upscaling = false }
        while let entry = entries.first(where: {
            $0.isMine && !$0.disliked && !upscaleFailed.contains($0.id)
                && ($0.width < Images.minWidth || $0.height < Images.minHeight)
        }) {
            status = "Upscaling a photo to 4K"
            let url = fileURL(entry)
            guard let size = Images.pixelSize(url) else { upscaleFailed.insert(entry.id); continue }
            do {
                let newURL = try await Upscaler.upscaleTo4K(url, size: size, model: settings.upscaleModel)
                if let index = entries.firstIndex(where: { $0.id == entry.id }),
                   let newSize = Images.pixelSize(newURL) {
                    entries[index].file = newURL.lastPathComponent
                    entries[index].width = newSize.width
                    entries[index].height = newSize.height
                    entries[index].bytes = Images.fileSize(newURL)
                    saveLibrary()
                }
            } catch {
                upscaleFailed.insert(entry.id)
            }
        }
        status = "Library: \(entries.count) wallpapers"
    }

    /// Permanently deletes photos you added.
    func deletePhotos(ids: Set<String>) {
        TipCenter.shared.hideAll()
        let doomed = entries.filter { ids.contains($0.id) && $0.isMine }
        for entry in doomed { removeFile(entry) }
        let gone = Set(doomed.map { $0.id })
        let wasCurrent = currentID.map { gone.contains($0) } ?? false
        entries.removeAll { gone.contains($0.id) }
        saveLibrary()
        if wasCurrent { Task { await next() } }
    }

    // MARK: - Styles

    /// Built-in styles first, then yours. Two styles with the same words (in any order) show once, so older duplicates disappear too.
    var allStyles: [Style] {
        var seen = Set<String>()
        return (Style.starters.filter { !settings.removedStyles.contains($0.id) } + settings.customStyles).filter {
            seen.insert(wordKey($0.query)).inserted
        }
    }

    @discardableResult
    func addCustomStyle(name: String, query: String) -> Style? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanQuery.isEmpty else { return nil }
        guard !hasStyle(query: cleanQuery) else {
            Navigation.shared.showToast("You already have a style with those words")
            return nil
        }
        let style = Style(id: "custom-" + UUID().uuidString, name: cleanName.titleCased, query: cleanQuery, categories: "100", weight: 2)
        settings.customStyles.append(style)
        settings.enabledStyles.append(style.id)
        learnWords(from: cleanQuery, 0.8)
        Task { await refillIfNeeded() }
        return style
    }

    /// Removes any style. Built-in ones are remembered as removed so they can be restored.
    func deleteStyle(_ style: Style) {
        if style.isCustom {
            deleteCustomStyle(style)
        } else {
            if !settings.removedStyles.contains(style.id) { settings.removedStyles.append(style.id) }
            settings.enabledStyles.removeAll { $0 == style.id }
            settings.weights[style.id] = nil
        }
    }

    /// The best idea you do not already have, scored by what you like.
    func suggestedReplacement(for style: Style) -> Style? {
        let pool = dynamicIdeas() + Style.examples
        return pool
            .filter { !hasStyle(query: $0.query) && !settings.dismissedIdeas.contains($0.id) }
            .max { ideaScore($0) < ideaScore($1) }
    }

    /// Takes a style out of the rotation and puts a fresh idea in its place, chosen by what you like.
    /// The old idea is never suggested again. `reason` says why, and the toast offers Undo.
    func swapStyle(_ style: Style, because reason: String? = nil) {
        // Do not offer the same words straight back.
        let key = wordKey(style.query)
        for idea in dynamicIdeas() + Style.examples where wordKey(idea.query) == key {
            if !settings.dismissedIdeas.contains(idea.id) { settings.dismissedIdeas.append(idea.id) }
        }
        guard let idea = suggestedReplacement(for: style) else {
            deleteStyle(style)
            Navigation.shared.showToast(reason.map { "\($0). Removed it." } ?? "Removed \(style.displayName)")
            return
        }
        deleteStyle(style)
        let added = addCustomStyle(name: idea.name, query: idea.query)
        let text = reason.map { "\($0). Added \(idea.displayName) instead." } ?? "Swapped for \(idea.displayName)"
        Navigation.shared.showToast(text, undo: "Undo") {
            Task { @MainActor in
                if let added { Engine.shared.deleteStyle(added) }
                Engine.shared.restoreStyle(style)
            }
        }
    }

    func restoreRemovedStyles() {
        for id in settings.removedStyles where !settings.enabledStyles.contains(id) {
            settings.enabledStyles.append(id)
        }
        settings.removedStyles = []
    }

    /// Brings back a style that was just removed (the Undo button).
    func restoreStyle(_ style: Style) {
        if style.isCustom {
            if !settings.customStyles.contains(where: { $0.id == style.id }) { settings.customStyles.append(style) }
        } else {
            settings.removedStyles.removeAll { $0 == style.id }
        }
        if !settings.enabledStyles.contains(style.id) { settings.enabledStyles.append(style.id) }
    }

    func deleteCustomStyle(_ style: Style) {
        settings.customStyles.removeAll { $0.id == style.id }
        settings.enabledStyles.removeAll { $0 == style.id }
        settings.weights[style.id] = nil
    }

    // MARK: - Derived values

    var usedBytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }
    var usedGB: Double { Double(usedBytes) / 1_000_000_000 }
    var unseenCount: Int { entries.filter { !$0.disliked && $0.timesShown == 0 }.count }

    func url(for entry: LibraryEntry) -> URL { fileURL(entry) }

    private func fileURL(_ entry: LibraryEntry) -> URL {
        Store.images.appendingPathComponent(entry.file)
    }

    /// Deletes one picture's file. A damaged entry with an empty or odd name can never delete anything else.
    private func removeFile(_ entry: LibraryEntry) {
        guard Net.isPlainName(entry.file, max: 200) else { return }
        try? FileManager.default.removeItem(at: fileURL(entry))
    }

    // MARK: - Start up

    func start() {
        guard !started else { return }
        started = true
        Wallhaven.allowSmaller.value = settings.upscaleImports

        // Assigning saves the file again, which also drops API keys an older version kept in it.
        if let saved = Store.load(AppSettings.self, from: "settings.json") { settings = saved }
        entries = Store.load([LibraryEntry].self, from: "library.json") ?? []
        entries.removeAll { !$0.disliked && !FileManager.default.fileExists(atPath: fileURL($0).path) }
        saveLibrary()

        PowerMonitor.handler = { [weak self] onAC in
            Task { @MainActor in self?.powerChanged(onAC: onAC) }
        }
        PowerMonitor.start()
        WakeMonitor.handler = { [weak self] in
            Task { @MainActor in self?.wakeTriggered() }
        }
        WakeMonitor.start()
        applyShortcuts()
        restartTimer()
        status = "Ready"

        Task {
            await refillIfNeeded()
            if currentID == nil { await next() }
            await upscaleSmallImports()
        }
    }

    private func saveLibrary() {
        Store.save(entries, to: "library.json")
    }

    // MARK: - Triggers

    private func restartTimer() {
        timer?.invalidate()
        let seconds = Double(max(1, settings.intervalMinutes)) * 60
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, !self.settings.paused else { return }
                await self.next()
            }
        }
        timer?.tolerance = min(60, seconds * 0.05)   // lets macOS group wake-ups, which saves battery
    }

    private func wakeTriggered() {
        guard settings.changeOnWake, !settings.paused,
              Date().timeIntervalSince(lastWakeChange) > 60 else { return }
        lastWakeChange = Date()
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)   // let the displays come back
            await next()
        }
    }

    private func applyShortcuts() {
        let ok = HotKeys.shared.update(enabled: settings.shortcutsEnabled, next: settings.nextKey, like: settings.likeKey)
        if !ok { status = "A shortcut is used by another app. Pick other letters in Settings." }
    }

    private func powerChanged(onAC: Bool) {
        guard !settings.paused else { return }
        if onAC && settings.changeOnPlugIn {
            Task { await next() }
        } else if !onAC && settings.changeOnUnplug {
            Task { await next() }
        }
    }

    // MARK: - Changing the wallpaper

    func next(allowRetry: Bool = true) async {
        var pool = entries.indices.filter { !entries[$0].disliked && entries[$0].timesShown == 0 }
        if pool.isEmpty {
            // Everything has been shown once: start a new round.
            for i in entries.indices where !entries[i].disliked { entries[i].timesShown = 0 }
            pool = entries.indices.filter { !entries[$0].disliked }
        }
        guard let index = pool.randomElement() else {
            guard allowRetry else { status = "No wallpapers available"; return }
            status = "Library is empty, fetching wallpapers"
            await refillIfNeeded()
            if !entries.isEmpty { await next(allowRetry: false) }
            return
        }

        do {
            let screens = enabledScreens()
            guard !screens.isEmpty else {
                status = "No displays selected. Choose one in Devices."
                return
            }
            if settings.independentDisplays && screens.count > 1 {
                // Each display gets its own wallpaper.
                var others = pool.filter { $0 != index }.shuffled()
                for (n, screen) in screens.enumerated() {
                    let pick = n == 0 ? index : (others.popLast() ?? index)
                    try WallpaperSetter.set(fileURL(entries[pick]), on: [screen])
                    entries[pick].timesShown += 1
                    if n == 0 { currentID = entries[pick].id }
                }
            } else {
                try WallpaperSetter.set(fileURL(entries[index]), on: screens)
                entries[index].timesShown += 1
                currentID = entries[index].id
            }
            status = "Changed at \(Self.timeFormatter.string(from: Date()))"
        } catch {
            status = "Could not set wallpaper: \(error.localizedDescription)"
        }
        saveLibrary()

        if unseenCount < settings.minUnseen {
            Task { await refillIfNeeded() }
        }
    }

    /// Picks a wallpaper by hand from the library window.
    func setWallpaper(_ entry: LibraryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        do {
            try WallpaperSetter.set(fileURL(entries[index]), on: enabledScreens())
            entries[index].timesShown += 1
            currentID = entry.id
            status = "Wallpaper set from your library"
            saveLibrary()
        } catch {
            status = "Could not set wallpaper: \(error.localizedDescription)"
        }
    }

    func toggleLike(_ entry: LibraryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let nowLiked = !(entries[index].liked ?? false)
        entries[index].liked = nowLiked
        saveLibrary()
        learn(styleID: entry.styleID, nowLiked ? 0.5 : -0.5)
        learnColor(of: entry, nowLiked ? 0.5 : -0.5)
        if nowLiked { Task { await fetchSimilar(to: entry) } }
    }

    /// Likes the wallpaper on screen (used by the keyboard shortcut).
    func likeCurrent() {
        guard let id = currentID, let entry = entries.first(where: { $0.id == id }) else { return }
        toggleLike(entry)
        status = entries.first { $0.id == id }?.liked == true ? "Liked, kept forever" : "Like removed"
    }

    // MARK: - Learning from likes

    // MARK: - Learning for ideas

    private static let fillerWords: Set<String> = ["and", "the", "art", "abstract"]

    private func words(of query: String) -> [String] {
        query.lowercased().split(separator: " ").map(String.init).filter { $0.count > 2 && !Self.fillerWords.contains($0) }
    }

    /// Remembers which search words you like. Ideas are ranked by these, and new ideas are built from them.
    func learnWords(from query: String, _ delta: Double) {
        guard settings.learnFromLikes else { return }
        for word in words(of: query) {
            let value = (settings.wordBias[word] ?? 0) + delta
            settings.wordBias[word] = min(4, max(-4, value))
        }
    }

    /// Higher means closer to what you like.
    func ideaScore(_ style: Style) -> Double {
        guard settings.learnFromLikes else { return 0 }
        return words(of: style.query).reduce(0) { $0 + (settings.wordBias[$1] ?? 0) }
    }

    var hasLearnedWords: Bool { settings.learnFromLikes && settings.wordBias.values.contains { abs($0) >= 0.4 } }

    /// Fresh ideas made by mixing the words you keep liking, like "geometric fluid".
    /// "dark minimal" and "minimal dark" are the same style: compare the words, not their order.
    private func wordKey(_ query: String) -> String {
        query.lowercased().split(separator: " ").map(String.init).sorted().joined(separator: " ")
    }

    func hasStyle(query: String) -> Bool {
        let key = wordKey(query)
        return allStyles.contains { wordKey($0.query) == key }
    }

    func dynamicIdeas() -> [Style] {
        guard settings.learnFromLikes else { return [] }
        let liked = settings.wordBias.filter { $0.value >= 0.8 }.sorted { $0.value > $1.value }.map { $0.key }.prefix(5)
        let list = Array(liked)
        var ideas: [Style] = []
        for i in list.indices {
            for j in list.indices where j > i {
                let query = "\(list[i]) \(list[j])"
                if hasStyle(query: query) { continue }
                ideas.append(Style(id: "idea-\(list[i])-\(list[j])", name: query.titleCased, query: query, categories: "100", weight: 2))
            }
        }
        return Array(ideas.prefix(4))
    }

    /// Nudges how often a style appears. Own photos, art and shared ones are not styles, so they are skipped.
    private func learn(styleID: String, _ delta: Double) {
        if let style = allStyles.first(where: { $0.id == styleID }) ?? Style.examples.first(where: { $0.id == styleID }) {
            learnWords(from: style.query, delta)
        }
        guard settings.learnFromLikes, allStyles.contains(where: { $0.id == styleID }) else { return }
        let value = (settings.styleBias[styleID] ?? 0) + delta
        settings.styleBias[styleID] = min(3, max(-3, value))
    }

    /// How likely a style is to be picked: the share you set, nudged by what you like.
    func effectiveWeight(_ style: Style) -> Double {
        let base = Double(max(1, settings.weights[style.id] ?? style.weight))
        let bias = settings.learnFromLikes ? (settings.styleBias[style.id] ?? 0) : 0
        return base * pow(1.35, bias)
    }

    /// Remembers the main colour of a wallpaper you liked (or disliked), off the main thread.
    private func learnColor(of entry: LibraryEntry, _ delta: Double) {
        guard settings.learnFromLikes else { return }
        let url = fileURL(entry)
        Task {
            let hex = await Task.detached(priority: .utility) { WallColors.dominant(of: url) }.value
            guard let hex else { return }
            let value = (settings.colorBias[hex] ?? 0) + delta
            settings.colorBias[hex] = min(3, max(-3, value))
        }
    }

    /// Sometimes asks Wallhaven for a colour you tend to like.
    private func learnedColor() -> String? {
        guard settings.learnFromLikes, Double.random(in: 0..<1) < 0.55 else { return nil }
        let liked = settings.colorBias.filter { $0.value >= 1 }
        guard !liked.isEmpty else { return nil }
        var roll = Double.random(in: 0..<liked.values.reduce(0, +))
        for (hex, weight) in liked {
            if roll < weight { return hex }
            roll -= weight
        }
        return liked.keys.first
    }

    var learnedColors: [String] {
        settings.colorBias.filter { $0.value >= 0.5 }.sorted { $0.value > $1.value }.prefix(5).map { $0.key }
    }

    var learnedLikes: [String] { allStyles.filter { (settings.styleBias[$0.id] ?? 0) >= 0.4 }.map { $0.displayName } }
    var learnedFewer: [String] { allStyles.filter { (settings.styleBias[$0.id] ?? 0) <= -0.4 }.map { $0.displayName } }

    /// A couple of wallpapers like one you just liked.
    private func fetchSimilar(to entry: LibraryEntry) async {
        guard settings.learnFromLikes, !settings.refillPaused,
              usedGB < settings.storageLimitGB * 0.9,
              entry.sourceURL.hasPrefix("https://wallhaven.cc/w/") else { return }
        let style = allStyles.first { $0.id == entry.styleID } ?? Style.starters[0]
        do {
            let known = Set(entries.map { $0.id })
            let results = try await Wallhaven.similar(to: entry.id)
            let picks = Array(results.filter { !known.contains($0.id) }.prefix(2))
            for item in picks { try await add(item, style: style) }
            if !picks.isEmpty { status = "Added wallpapers like the one you liked" }
        } catch {
            // Quiet: the normal refill carries on anyway.
        }
    }

    /// Removes a wallpaper from the library. The record stays so it is never downloaded again.
    func removeFromLibrary(_ entry: LibraryEntry) {
        TipCenter.shared.hideAll()
        if entry.isMine { deletePhotos(ids: [entry.id]); return }
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let wasCurrent = entry.id == currentID
        removeFile(entries[index])
        entries[index].disliked = true
        entries[index].liked = false
        entries[index].bytes = 0
        saveLibrary()
        if wasCurrent { Task { await next() } }
        replaceOne(styleID: entry.styleID)
    }

    /// Adds one wallpaper you picked from a preview.
    func addFromPreview(_ item: Wallhaven.Item, style: Style) {
        guard !entries.contains(where: { $0.id == item.id }) else { return }
        Task {
            do {
                try await add(item, style: style)
                learnWords(from: style.query, 0.5)
                status = "Added from previews"
                Navigation.shared.showToast("Added to your library")
            } catch {
                status = "Could not add it: \(error.localizedDescription)"
                Navigation.shared.showToast("Could not add it. Try again.")
            }
        }
    }

    /// Pulls one new wallpaper from the same style, so removing one keeps the set the same size.
    func replaceOne(styleID: String) {
        guard let style = allStyles.first(where: { $0.id == styleID }) else { return }   // shared and own photos are not replaced
        Task {
            guard !settings.refillPaused, usedGB < settings.storageLimitGB else { return }
            do {
                try await fetchOne(style: style)
                status = "Replaced it with a new wallpaper"
            } catch {
                // This style has nothing new right now: let any style you like fill the gap.
                do {
                    try await fetchOne(style: nil)
                    status = "Replaced it with a new wallpaper"
                } catch {
                    status = "Could not fetch a replacement: \(error.localizedDescription)"
                }
            }
        }
    }

    func dislikeCurrent() {
        guard let id = currentID, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].disliked = true
        saveLibrary()
        learn(styleID: entries[index].styleID, -0.4)
        learnColor(of: entries[index], -0.4)
        let styleID = entries[index].styleID
        Task { await next() }
        if styleID != "mine" && styleID != "made" { replaceOne(styleID: styleID) }
    }

    // MARK: - Refilling the library

    private enum FetchError: LocalizedError {
        case noNewResults, unreadable
        var errorDescription: String? {
            switch self {
            case .noNewResults: return "No new wallpapers found for this style right now"
            case .unreadable: return "Downloaded image could not be read"
            }
        }
    }

    func refillIfNeeded() async {
        guard !refilling, !settings.refillPaused else { return }
        refilling = true
        defer { refilling = false }

        var failures = 0
        while unseenCount < settings.targetUnseen && failures < 4 {
            if usedGB >= settings.storageLimitGB * 0.9 {
                await storageAlertIfDue()
            }
            if usedGB >= settings.storageLimitGB || settings.refillPaused {
                status = "Library is full, refilling paused"
                return
            }
            do {
                try await fetchOne()
                status = "Library: \(entries.count) wallpapers"
            } catch {
                failures += 1
                status = "Fetch failed: \(error.localizedDescription)"
            }
        }
    }

    private func pickStyle() -> Style {
        var enabled = allStyles.filter { settings.enabledStyles.contains($0.id) }
        if enabled.isEmpty { enabled = allStyles.isEmpty ? Style.starters : allStyles }
        let weights = enabled.map { effectiveWeight($0) }
        var roll = Double.random(in: 0..<max(0.001, weights.reduce(0, +)))
        for (style, weight) in zip(enabled, weights) {
            if roll < weight { return style }
            roll -= weight
        }
        return enabled[0]
    }

    private func fetchOne(style preferred: Style? = nil) async throws {
        let style = preferred ?? pickStyle()
        let color = learnedColor()
        let source = pickSource()
        var item: Wallhaven.Item?
        do {
            item = try await findNew(style: style, color: color, source: source)
            if item == nil && color != nil { item = try await findNew(style: style, color: nil, source: source) }
        } catch {
            if source == .wallhaven { throw error }   // another source failing is not fatal: Wallhaven steps in
        }
        if item == nil && source != .wallhaven {
            item = try await findNew(style: style, color: color, source: .wallhaven)
        }
        guard let item else { throw FetchError.noNewResults }
        try await add(item, style: style)
    }

    /// Walks down Wallhaven's list, best first, for a wallpaper you do not have that meets the quality setting.
    /// If nothing does, the best one found is used instead of leaving the library empty.
    private func findNew(style: Style, color: String?, source: ImageSource) async throws -> Wallhaven.Item? {
        let known = Set(entries.map { $0.id }).union(settings.hiddenItems)
        var bestAvailable: Wallhaven.Item?
        for page in 1...6 {
            let results = try await Sources.search(source, style: style, page: page, colors: color,
                                                 pexelsKey: settings.pexelsKey, unsplashKey: settings.unsplashKey)
            let fresh = results.filter { !known.contains($0.id) }
            // The "saved by at least N people" bar only exists on Wallhaven.
            let good = source == .wallhaven ? fresh.filter { $0.favorites >= settings.minFavorites } : fresh
            if let pick = good.prefix(source == .wallhaven ? 5 : 12).randomElement() {
                return pick
            }
            if bestAvailable == nil { bestAvailable = fresh.first }   // already sorted best first
            if source == .wallhaven ? results.count < 24 : results.isEmpty { break }   // no more pages
        }
        return bestAvailable
    }

    /// The sources switched on in Settings, skipping ones that still need a key.
    var activeSources: [ImageSource] {
        let on = ImageSource.allCases.filter { settings.enabledSources.contains($0.rawValue) }
            .filter { !$0.needsKey || !key(for: $0).isEmpty }
        return on.isEmpty ? [.wallhaven] : on
    }

    func key(for source: ImageSource) -> String {
        switch source {
        case .pexels: return settings.pexelsKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .unsplash: return settings.unsplashKey.trimmingCharacters(in: .whitespacesAndNewlines)
        default: return ""
        }
    }

    private func pickSource() -> ImageSource { activeSources.randomElement() ?? .wallhaven }

    private func pageURL(for item: Wallhaven.Item) -> String {
        if item.id.hasPrefix("pexels-") { return "https://www.pexels.com/photo/\(item.id.dropFirst(7))/" }
        if item.id.hasPrefix("unsplash-") { return "https://unsplash.com/photos/\(item.id.dropFirst(9))" }
        if item.id.hasPrefix("commons-") { return "https://commons.wikimedia.org/?curid=\(item.id.dropFirst(8))" }
        return "https://wallhaven.cc/w/\(item.id)"
    }

    /// Downloads one Wallhaven wallpaper into the library, upscaling it if it is below 4K.
    private func add(_ item: Wallhaven.Item, style: Style) async throws {
        if entries.contains(where: { $0.id == item.id }) { return }   // already here
        // The id comes from a website and becomes a file name, so only plain ones are used.
        guard Net.isPlainID(item.id) else { throw FetchError.unreadable }
        let data = try await Wallhaven.download(item.path)
        let ext = Net.safeExtension(URL(string: item.path)?.pathExtension ?? "jpg")
        var fileURL = Store.images.appendingPathComponent("\(item.id).\(ext)")
        try data.write(to: fileURL, options: .atomic)

        guard var size = Images.pixelSize(fileURL) else {
            try? FileManager.default.removeItem(at: fileURL)
            throw FetchError.unreadable
        }

        if size.width < Images.minWidth || size.height < Images.minHeight {
            status = "Upscaling to 4K"
            do {
                fileURL = try await Upscaler.upscaleTo4K(fileURL, size: size, model: settings.upscaleModel)
            } catch {
                try? FileManager.default.removeItem(at: fileURL)
                throw error
            }
            guard let newSize = Images.pixelSize(fileURL) else { throw FetchError.unreadable }
            size = newSize
        }

        let entry = LibraryEntry(
            id: item.id,
            file: fileURL.lastPathComponent,
            styleID: style.id,
            sourceURL: pageURL(for: item),
            width: size.width,
            height: size.height,
            bytes: Images.fileSize(fileURL),
            timesShown: 0,
            disliked: false,
            addedAt: Date()
        )
        // Two downloads can finish together: keep only the first copy.
        // (Both wrote the same file, so it is left alone.)
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        entries.append(entry)
        saveLibrary()
    }

    // MARK: - Storage

    private func storageAlertIfDue() async {
        guard Date().timeIntervalSince(lastAlert) > 6 * 3600 else { return }
        lastAlert = Date()

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Your wallpaper library is nearly full"
        alert.informativeText = String(
            format: "It uses %.1f GB of your %.1f GB limit. What would you like to do?",
            usedGB, settings.storageLimitGB
        )
        alert.addButton(withTitle: "Delete shown wallpapers")
        alert.addButton(withTitle: "Delete disliked")
        alert.addButton(withTitle: "Raise limit by 1 GB")
        alert.addButton(withTitle: "Pause refilling")
        alert.addButton(withTitle: "Not now")

        switch alert.runModal().rawValue {
        case 1000: deleteEntries { $0.timesShown > 0 && !$0.disliked && $0.liked != true && !$0.isMine }
        case 1001: deleteEntries { $0.disliked }
        case 1002: settings.storageLimitGB += 1
        case 1003: settings.refillPaused = true
        default: break
        }
    }

    /// Deletes matching wallpapers, but never the one currently on screen.
    private func deleteEntries(where shouldDelete: (LibraryEntry) -> Bool) {
        let doomed = entries.filter { shouldDelete($0) && $0.id != currentID }
        for entry in doomed {
            removeFile(entry)
        }
        let ids = Set(doomed.map { $0.id })
        entries.removeAll { ids.contains($0.id) }
        saveLibrary()
    }

    /// Deletes every wallpaper except the one on screen and ones you disliked
    /// (those stay on record so they are never downloaded again), then refills.
    func replaceLibrary(keepMine: Bool = true) {
        deleteEntries { !$0.disliked && ($0.isMine ? !keepMine : $0.liked != true) }
        status = "Library cleared, refilling"
        Task { await refillIfNeeded() }
    }

    func openLibraryFolder() {
        NSWorkspace.shared.open(Store.images)
    }
}
