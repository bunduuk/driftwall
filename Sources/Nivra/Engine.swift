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
            Enlarger.refresh(settings)
            if oldValue.shortcutsEnabled != settings.shortcutsEnabled
                || oldValue.nextKey != settings.nextKey || oldValue.likeKey != settings.likeKey {
                applyShortcuts()
            }
        }
    }
    @Published var entries: [LibraryEntry] = []
    @Published var status = "Starting"
    /// The wallpaper on screen. Remembered between launches, so opening the app does not change it.
    @Published var currentID: String? {
        didSet {
            guard currentID != oldValue else { return }
            UserDefaults.standard.set(currentID, forKey: "currentID")
            if currentID != nil { UserDefaults.standard.set(Date(), forKey: "lastChange") }
        }
    }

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
    private var dryCounts: [String: Int] = [:]          // times in a row a style found nothing new
    private var lastAutoSwap = Date.distantPast
    private var analysing = false
    private var toneFailed = Set<String>()
    private var logging = true                          // off while a change is being undone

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
        Task { await analysePictures() }
        return true
    }

    /// True for a picture someone shared with you, or one you have shared.
    func isShared(_ entry: LibraryEntry) -> Bool {
        entry.styleID == "shared" || settings.shareLog.contains { $0.entryID == entry.id }
    }

    // MARK: - Your own photos

    var myPhotoCount: Int { entries.filter { $0.isMine }.count }

    /// Copies photos into Nivra's folder and adds them to the rotation.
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
        if added > 0 { Task { await upscaleSmallImports(); await analysePictures() } }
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
        }.map { styled($0) }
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
        logChange(kind: "added", text: "Added \(style.displayName)", removed: nil, addedID: style.id)
        Task { await refillIfNeeded() }
        return style
    }

    /// Removes any style. Built-in ones are remembered as removed so they can be restored.
    func deleteStyle(_ style: Style) {
        logChange(kind: "removed", text: "Removed \(style.displayName)", removed: style, addedID: nil)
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
        logging = false
        deleteStyle(style)
        let added = addCustomStyle(name: idea.name, query: idea.query)
        logging = true
        let changeID = logChange(kind: "swapped", text: "Swapped \(style.displayName) for \(idea.displayName)",
                                 removed: style, addedID: added?.id)
        let text = reason.map { "\($0). Added \(idea.displayName) instead." } ?? "Swapped for \(idea.displayName)"
        Navigation.shared.showToast(text, undo: "Undo") {
            Task { @MainActor in Engine.shared.undoChange(id: changeID) }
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
        settings.styleLog.removeAll { $0.removed?.id == style.id }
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
        Enlarger.refresh(settings)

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
        restoreCurrent()
        // The library folder moved with the rename, so the desktop still points at the old place. Set it again.
        if Store.movedFromOldName, let id = currentID { show(id, reason: "") }
        restartTimer(continuing: true)
        status = "Ready"

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.appearanceChanged() }
        }

        Task {
            await refillIfNeeded()
            // Only the very first time, when there is no wallpaper of ours yet. Reopening the app keeps what is on screen.
            if currentID == nil, !settings.paused, UserDefaults.standard.object(forKey: "lastChange") == nil { await next() }
            await upscaleSmallImports()
            await analysePictures()
            await backfillTags()
        }
    }

    private func saveLibrary() {
        Store.save(entries, to: "library.json")
    }

    // MARK: - Triggers

    /// Finds the wallpaper that was on screen when the app last closed.
    private func restoreCurrent() {
        if let saved = UserDefaults.standard.string(forKey: "currentID"), entries.contains(where: { $0.id == saved }) {
            currentID = saved
            return
        }
        // Otherwise, if the desktop already shows one of our pictures, that is the current one.
        guard let screen = enabledScreens().first ?? NSScreen.main,
              let shown = NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL.path else { return }
        if let entry = entries.first(where: { fileURL($0).standardizedFileURL.path == shown }) {
            currentID = entry.id
        }
    }

    /// Starts the change timer. When `continuing`, the first change comes when it was due before the app
    /// closed, rather than a full interval from now.
    private func restartTimer(continuing: Bool = false) {
        timer?.invalidate()
        let seconds = Double(max(1, settings.intervalMinutes)) * 60
        var first = seconds
        if continuing, let last = UserDefaults.standard.object(forKey: "lastChange") as? Date {
            // Never less than a minute, so opening the app never changes the wallpaper straight away.
            first = max(60, seconds - Date().timeIntervalSince(last))
            first = min(first, seconds)
        }
        let timer = Timer(fire: Date().addingTimeInterval(first), interval: seconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, !self.settings.paused else { return }
                await self.next()
            }
        }
        timer.tolerance = min(60, seconds * 0.05)   // lets macOS group wake-ups, which saves battery
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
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

    /// Shows one particular picture, for example the one picked on the iPhone.
    func show(_ id: String, reason: String = "") {
        guard let index = entries.firstIndex(where: { $0.id == id }), !entries[index].disliked else { return }
        let screens = enabledScreens()
        guard !screens.isEmpty else { return }
        do {
            try WallpaperSetter.set(fileURL(entries[index]), on: screens)
            entries[index].timesShown += 1
            currentID = id
            status = "Changed\(reason) at \(Self.timeFormatter.string(from: Date()))"
            saveLibrary()
        } catch {
            status = "Could not set wallpaper: \(error.localizedDescription)"
        }
    }

    func next(allowRetry: Bool = true) async {
        var pool = entries.indices.filter { !entries[$0].disliked && entries[$0].timesShown == 0 }
        if pool.isEmpty {
            // Everything has been shown once: start a new round.
            for i in entries.indices where !entries[i].disliked { entries[i].timesShown = 0 }
            pool = entries.indices.filter { !entries[$0].disliked }
        }
        pool = narrowed(pool)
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
        recordKept(styleID: entry.styleID, nowLiked ? 1 : -1)
        learnTags(of: entry.id, adding: nowLiked)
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
        // Changed on a copy and stored once, so the app saves and redraws once rather than once per word.
        var bias = settings.wordBias
        for word in words(of: query) {
            bias[word] = min(4, max(-4, (bias[word] ?? 0) + delta))
        }
        if bias != settings.wordBias { settings.wordBias = bias }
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
        return Array((tagIdeas() + colourIdeas() + ideas.prefix(4)).prefix(6))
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
        return base * pow(1.35, bias) * tuneFactor(style)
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
        recordSkipped(styleID: entry.styleID)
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
        recordSkipped(styleID: entries[index].styleID)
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
        guard let item else {
            noteDry(style)
            throw FetchError.noNewResults
        }
        dryCounts[style.id] = nil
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
            let good = source == .wallhaven ? fresh.filter { $0.favorites >= (style.minSaves ?? settings.minFavorites) } : fresh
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
        // A 4K picture is several MB: write it off the main thread so the windows never stall.
        let target = fileURL
        try await Task.detached(priority: .utility) { try data.write(to: target, options: .atomic) }.value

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
            addedAt: Date(),
            credit: item.credit,
            creditURL: item.creditURL
        )
        // Two downloads can finish together: keep only the first copy.
        // (Both wrote the same file, so it is left alone.)
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        entries.append(entry)
        saveLibrary()
        Task { await analysePictures() }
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


// MARK: - Styles: stats, tuning, tweaks, order, log

extension Engine {
    // How you treat each style

    func recordKept(styleID: String, _ delta: Int) {
        guard allStyles.contains(where: { $0.id == styleID }) else { return }
        var stat = settings.styleStats[styleID] ?? StyleStat()
        stat.kept = max(0, stat.kept + delta)
        settings.styleStats[styleID] = stat
    }

    func recordSkipped(styleID: String) {
        guard allStyles.contains(where: { $0.id == styleID }) else { return }
        var stat = settings.styleStats[styleID] ?? StyleStat()
        stat.skipped += 1
        settings.styleStats[styleID] = stat
    }

    /// "You keep 8 in 10": only once there are enough pictures you have decided on.
    func keepRate(for style: Style) -> (kept: Int, total: Int)? {
        guard let stat = settings.styleStats[style.id] else { return nil }
        let total = stat.kept + stat.skipped
        return total >= 5 ? (stat.kept, total) : nil
    }

    /// 1 means no change. A style you keep nearly everything from shows more, one you keep little of shows less.
    func tuneFactor(_ style: Style) -> Double {
        guard settings.autoTune, let stat = settings.styleStats[style.id] else { return 1 }
        let total = stat.kept + stat.skipped
        guard total >= 4 else { return 1 }
        let rate = Double(stat.kept + 1) / Double(total + 2)
        return 0.7 + 0.6 * rate
    }

    /// A style you remove nearly every picture of, and never keep one.
    func looksUnwanted(_ style: Style) -> Bool {
        guard let stat = settings.styleStats[style.id] else { return false }
        return stat.skipped >= 6 && stat.kept == 0
    }

    // Per-style settings

    func styled(_ style: Style) -> Style {
        guard let tweak = settings.styleTweaks[style.id], !tweak.isEmpty else { return style }
        var copy = style
        copy.exclude = tweak.exclude
        copy.colour = tweak.colour
        copy.minSaves = tweak.minSaves
        copy.schedule = tweak.schedule
        return copy
    }

    func setTweak(_ styleID: String, _ edit: (inout StyleTweak) -> Void) {
        var tweak = settings.styleTweaks[styleID] ?? StyleTweak()
        edit(&tweak)
        if let words = tweak.exclude {
            // Only plain words go into a search.
            let clean = words.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .prefix(6).map(String.init).joined(separator: " ")
            tweak.exclude = clean.isEmpty ? nil : clean
        }
        settings.styleTweaks[styleID] = tweak.isEmpty ? nil : tweak
        Upcoming.shared.refresh(styleID)
    }

    // Order and pins

    /// Your styles with pinned ones first, then in the order you arranged them.
    var orderedStyles: [Style] {
        let all = allStyles
        func position(_ style: Style) -> Int { settings.styleOrder.firstIndex(of: style.id) ?? Int.max }
        let indexed = Array(all.enumerated())
        let sorted = indexed.sorted { a, b in
            let pa = settings.pinnedStyles.firstIndex(of: a.element.id)
            let pb = settings.pinnedStyles.firstIndex(of: b.element.id)
            switch (pa, pb) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let oa = position(a.element), ob = position(b.element)
                return oa != ob ? oa < ob : a.offset < b.offset
            }
        }
        return sorted.map { $0.element }
    }

    func isPinned(_ style: Style) -> Bool { settings.pinnedStyles.contains(style.id) }

    func togglePin(_ style: Style) {
        if let index = settings.pinnedStyles.firstIndex(of: style.id) {
            settings.pinnedStyles.remove(at: index)
        } else {
            settings.pinnedStyles.append(style.id)
        }
    }

    /// Moves a style one place up or down among the styles in its own group (pinned or not).
    func move(_ style: Style, by step: Int) {
        let list = orderedStyles
        let pinned = isPinned(style)
        var group = list.filter { isPinned($0) == pinned }.map { $0.id }
        guard let index = group.firstIndex(of: style.id) else { return }
        let target = index + step
        guard group.indices.contains(target) else { return }
        group.swapAt(index, target)
        let others = list.filter { isPinned($0) != pinned }.map { $0.id }
        let ordered = pinned ? group + others : others + group
        settings.styleOrder = ordered
        if pinned { settings.pinnedStyles = group }
    }

    // Recent changes

    @discardableResult
    func logChange(kind: String, text: String, removed: Style?, addedID: String?) -> String {
        let id = UUID().uuidString
        guard logging else { return id }
        settings.styleLog.append(StyleChange(id: id, date: Date(), text: text, kind: kind, removed: removed, addedID: addedID))
        settings.styleLog = Array(settings.styleLog.suffix(20))
        return id
    }

    /// Changes from the last week that can still be undone, newest first.
    var recentChanges: [StyleChange] {
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        return settings.styleLog.filter { $0.date > cutoff }.sorted { $0.date > $1.date }
    }

    func undoChange(id: String) {
        guard let change = settings.styleLog.first(where: { $0.id == id }) else { return }
        logging = false
        if let addedID = change.addedID, let added = allStyles.first(where: { $0.id == addedID }) {
            deleteStyle(added)
        }
        if let removed = change.removed { restoreStyle(removed) }
        logging = true
        settings.styleLog.removeAll { $0.id == id }
    }

    // A style that keeps coming back empty

    func noteDry(_ style: Style) {
        dryCounts[style.id, default: 0] += 1
        if (dryCounts[style.id] ?? 0) >= 2 {
            dryCounts[style.id] = nil
            autoSwapIfDry(style)
        }
    }

    /// Replaces a style that has nothing new left. Never for a style you tuned yourself, and never more than one a minute.
    func autoSwapIfDry(_ style: Style) {
        guard settings.autoSwapDry,
              allStyles.contains(where: { $0.id == style.id }),
              settings.enabledStyles.contains(style.id),
              settings.styleTweaks[style.id]?.isEmpty ?? true,
              Date().timeIntervalSince(lastAutoSwap) > 60 else { return }
        lastAutoSwap = Date()
        swapStyle(style, because: "\(style.displayName) has nothing new left")
    }

    // Ideas from tags and colours

    private static let skipTags: Set<String> = ["simple background", "digital art", "artwork", "render", "cgi", "wallpaper", "digital"]

    private func cleanTag(_ raw: String) -> String? {
        let tag = raw.lowercased().trimmingCharacters(in: .whitespaces)
        guard tag.count >= 3, tag.count <= 24, !Self.skipTags.contains(tag),
              tag.allSatisfy({ $0.isLetter || $0 == " " }),
              tag.split(separator: " ").count <= 2 else { return nil }
        return tag
    }

    func tagIdeas() -> [Style] {
        let have = Set(allStyles.flatMap { $0.query.lowercased().split(separator: " ").map(String.init) })
        let top = settings.tagBias.filter { $0.value >= 1 }.sorted { $0.value > $1.value }.map { $0.key }
        var ideas: [Style] = []
        for tag in top {
            if have.contains(tag) || hasStyle(query: tag) { continue }
            ideas.append(Style(id: "idea-tag-" + tag.replacingOccurrences(of: " ", with: "-"),
                               name: tag.titleCased, query: tag, categories: "100", weight: 2))
            if ideas.count == 2 { break }
        }
        return ideas
    }

    func colourIdeas() -> [Style] {
        var counts: [String: Int] = [:]
        for entry in entries where entry.liked == true && !entry.disliked {
            if let hex = entry.tone { counts[Tones.family(ofHex: hex), default: 0] += 1 }
        }
        var ideas: [Style] = []
        for (family, _) in counts.filter({ $0.value >= 2 }).sorted(by: { $0.value > $1.value }).prefix(2) {
            let query: String
            switch family {
            case "dark": query = "dark moody"
            case "light": query = "bright airy"
            case "grey": query = "grey minimal"
            default: query = "\(family) gradient"
            }
            if hasStyle(query: query) { continue }
            ideas.append(Style(id: "idea-colour-" + family, name: query.titleCased, query: query, categories: "100", weight: 2))
        }
        return ideas
    }

    /// Why a suggestion was made, for the suggestion cards.
    func ideaReason(for id: String) -> String? {
        if id.hasPrefix("idea-tag-") { return "From the tags on pictures you kept" }
        if id.hasPrefix("idea-colour-") { return "You keep a lot of \(id.dropFirst(12)) pictures" }
        if id.hasPrefix("idea-") { return "Mixes words you like" }
        return nil
    }

    /// Wallhaven tags of a picture you just hearted (or un-hearted), so what you keep shapes the suggestions.
    func learnTags(of entryID: String, adding: Bool) {
        guard settings.learnFromLikes, let entry = entries.first(where: { $0.id == entryID }) else { return }
        if let tags = entry.tags {
            applyTags(tags, adding ? 0.5 : -0.5)
            return
        }
        guard adding, entry.sourceURL.hasPrefix("https://wallhaven.cc/w/") else { return }
        Task {
            let found = await Wallhaven.tags(of: entryID).compactMap { cleanTag($0) }
            if let index = entries.firstIndex(where: { $0.id == entryID }) {
                entries[index].tags = found
                saveLibrary()
            }
            applyTags(found, 0.5)
        }
    }

    private func applyTags(_ tags: [String], _ delta: Double) {
        var bias = settings.tagBias
        for tag in tags {
            let value = min(4, max(-2, (bias[tag] ?? 0) + delta))
            bias[tag] = value == 0 ? nil : value
        }
        if bias != settings.tagBias { settings.tagBias = bias }
    }

    /// Looks up tags for pictures hearted before this existed. A few at a time, politely.
    func backfillTags() async {
        guard settings.learnFromLikes else { return }
        let todo = entries.filter {
            $0.liked == true && $0.tags == nil && $0.sourceURL.hasPrefix("https://wallhaven.cc/w/")
        }.prefix(8).map { $0.id }
        for id in todo {
            let found = await Wallhaven.tags(of: id).compactMap { cleanTag($0) }
            if let index = entries.firstIndex(where: { $0.id == id }) {
                entries[index].tags = found
                applyTags(found, 0.5)
            }
        }
        if !todo.isEmpty { saveLibrary() }
    }

    // MARK: - Colour, brightness, and choosing what fits now

    /// Works out the main colour and brightness of each picture once, off the main thread.
    func analysePictures() async {
        guard !analysing else { return }
        analysing = true
        defer { analysing = false }
        var done = 0
        while let entry = entries.first(where: { !$0.disliked && ($0.tone == nil || $0.luma == nil) && !toneFailed.contains($0.id) }) {
            let file = url(for: entry)
            let result: (String, Double)? = await Task.detached(priority: .utility) { () -> (String, Double)? in
                // One small decode gives both the colour and the brightness.
                WallColors.analyse(file)
            }.value
            if let result, let index = entries.firstIndex(where: { $0.id == entry.id }) {
                entries[index].tone = result.0
                entries[index].luma = result.1
            } else {
                toneFailed.insert(entry.id)
            }
            done += 1
            if done % 25 == 0 { Store.save(entries, to: "library.json") }
        }
        if done > 0 { Store.save(entries, to: "library.json") }
    }

    static var systemIsDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    static var isDaytime: Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        return hour >= 7 && hour < 19
    }

    static func scheduleMatches(_ schedule: String) -> Bool {
        switch schedule {
        case "day": return isDaytime
        case "night": return !isDaytime
        case "light": return !systemIsDark
        case "dark": return systemIsDark
        default: return true
        }
    }

    func styleIsActiveNow(_ styleID: String) -> Bool {
        guard let schedule = allStyles.first(where: { $0.id == styleID })?.schedule else { return true }
        return Self.scheduleMatches(schedule)
    }

    /// Prefers wallpapers that fit now: the collection you chose, styles meant for this time,
    /// and pictures that suit Light or Dark mode, or day or night. If nothing fits, nothing is excluded.
    func narrowed(_ pool: [Int]) -> [Int] {
        var result = pool
        if let id = settings.playCollection, settings.collections.contains(where: { $0.id == id }) {
            let inside = result.filter { entries[$0].collections?.contains(id) == true }
            if !inside.isEmpty { result = inside }
        }
        let timely = result.filter { styleIsActiveNow(entries[$0].styleID) }
        if !timely.isEmpty { result = timely }
        if settings.matchMode != "off" {
            let wantDark = settings.matchMode == "appearance" ? Self.systemIsDark : !Self.isDaytime
            let matching = result.filter { index in
                guard let luma = entries[index].luma else { return false }
                return wantDark ? luma < 0.42 : luma >= 0.38
            }
            if !matching.isEmpty { result = matching }
        }
        return result
    }

    func appearanceChanged() {
        guard settings.matchMode == "appearance", !settings.paused else { return }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await next()
        }
    }

    // MARK: - Collections

    func addCollection(named name: String) -> WallCollection? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40,
              !settings.collections.contains(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame }) else { return nil }
        let collection = WallCollection(id: UUID().uuidString, name: clean)
        settings.collections.append(collection)
        return collection
    }

    func deleteCollection(_ collection: WallCollection) {
        settings.collections.removeAll { $0.id == collection.id }
        if settings.playCollection == collection.id { settings.playCollection = nil }
        for index in entries.indices where entries[index].collections?.contains(collection.id) == true {
            entries[index].collections?.removeAll { $0 == collection.id }
        }
        Store.save(entries, to: "library.json")
    }

    func toggle(_ entry: LibraryEntry, in collection: WallCollection) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        var list = entries[index].collections ?? []
        if let at = list.firstIndex(of: collection.id) { list.remove(at: at) } else { list.append(collection.id) }
        entries[index].collections = list.isEmpty ? nil : list
        Store.save(entries, to: "library.json")
    }
}

extension Engine {
    /// Takes styles out without logging it, for the Undo on a starter pack.
    func removeStylesQuietly(_ styles: [Style]) {
        let ids = Set(styles.map { $0.id })
        settings.styleLog.removeAll { ids.contains($0.addedID ?? "") }
        for style in styles where style.isCustom { deleteCustomStyle(style) }
    }
}
