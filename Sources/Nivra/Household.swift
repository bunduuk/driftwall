import AppKit
import UserNotifications

/// A wallpaper one household member shared. A small JSON file plus the image,
/// kept in that member's own folder inside the household folder.
struct SharedWallpaper: Codable, Identifiable, Hashable {
    let id: String
    let from: String
    let fromID: String
    let file: String
    let sourceURL: String
    let width: Int
    let height: Int
    let sharedAt: Date
}

/// "I have this one." Written by the person who received a share, so the sender can
/// take the picture out of the shared folder and free the space.
/// A style one household member shared: its words and settings, never any pictures.
struct SharedStyle: Codable, Identifiable, Hashable {
    let id: String
    let from: String
    let fromID: String
    let name: String
    let query: String
    var exclude: String?
    var colour: String?
    var minSaves: Int?
    var schedule: String?
    let sharedAt: Date
}

struct ShareAck: Codable {
    let id: String
    let by: String
    let at: Date
}

struct HouseholdInfo: Codable {
    let id: String
    let createdBy: String
    let createdAt: Date
}

struct MemberInfo: Codable {
    let id: String
    var name: String
    let joinedAt: Date
}

/// Sharing between Macs without any server. Nivra looks after one folder:
///
///     Nivra Household/
///         household.json
///         members/<member>/member.json     made when someone joins
///         members/<member>/<share>.json    what that person shares, with the picture
///         members/<member>/ack-<share>.json "I have it": written by whoever received or declined a share
///
/// The folder is only a post box. Everyone writes only inside their own member folder. Once the
/// other people have added a picture to their library (or said no), they leave an ack, and the
/// sender then removes the picture from the folder, so nothing sits in iCloud for long.
/// Leaving deletes your member folder. The last person to leave removes the whole household.
@MainActor
final class Household: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Household()

    @Published var incoming: [SharedWallpaper] = []   // shared by others, not handled yet
    @Published var incomingStyles: [SharedStyle] = [] // styles shared by others, not handled yet
    @Published var mine: [SharedWallpaper] = []       // shared by you, still in the folder
    @Published var members: [String] = []             // the other people
    @Published var found: URL?                        // a household folder waiting in iCloud Drive
    @Published var uploadHint: String = ""            // what to try, matching the problem above
    @Published var uploadProblem: String?             // set when what you shared is not reaching iCloud
    @Published var showInviteHelp = false             // the steps for sharing the folder from Finder

    private var timer: Timer?
    /// Wakes Nivra when files arrive in the household folder, so it never has to keep checking.
    private lazy var watcher = FolderWatcher { [weak self] in
        Task { @MainActor in self?.scan() }
    }
    private var notified = Set<String>()
    private var autoAdding = false
    private var engine: Engine { Engine.shared }
    private let fm = FileManager.default

    private override init() { super.init() }

    var folderURL: URL? { engine.settings.householdFolder.map { URL(fileURLWithPath: $0) } }
    var isMember: Bool { folderURL != nil }

    /// Notifications need the installed app, not `swift run`.
    private var canNotify: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    // MARK: - Paths

    private var iCloudDrive: URL {
        fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    }

    /// False when iCloud Drive is switched off on this Mac.
    var iCloudAvailable: Bool { fm.fileExists(atPath: iCloudDrive.path) }

    private func membersDir(_ root: URL) -> URL { root.appendingPathComponent("members", isDirectory: true) }
    private func memberDir(_ root: URL, _ id: String) -> URL { membersDir(root).appendingPathComponent(id, isDirectory: true) }

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// The shared folder can be written by anyone who can open it (a Dropbox folder, say), so every
    /// name read from it is checked: a share may only point at its own picture, in its own folder.
    private func isSafe(_ item: SharedWallpaper) -> Bool {
        Net.isPlainID(item.id) && Net.isPlainID(item.fromID)
            && Net.isPlainName(item.file) && item.file.hasPrefix(item.id + ".")
    }

    // MARK: - Start up

    func start() {
        if canNotify {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            let add = UNNotificationAction(identifier: "ADD", title: "Add to my library", options: [])
            let later = UNNotificationAction(identifier: "LATER", title: "Not now", options: [])
            center.setNotificationCategories([
                UNNotificationCategory(identifier: "SHARE", actions: [add, later], intentIdentifiers: [], options: [])
            ])
        }
        timer?.invalidate()
        // Only a safety net: the folder watcher does the real work.
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        timer?.tolerance = 3600
        scan()
    }

    // MARK: - Starting, joining, leaving

    /// Makes the household folder in iCloud Drive and puts you in it.
    func startHousehold() {
        guard iCloudAvailable else {
            Navigation.shared.showToast("iCloud Drive is off on this Mac. Use another folder instead.")
            return
        }
        join(iCloudDrive.appendingPathComponent("Nivra Household", isDirectory: true))
    }

    /// Looks in iCloud Drive for a household someone invited you to.
    func lookForHousehold() {
        guard folderURL == nil, iCloudAvailable,
              let items = try? fm.contentsOfDirectory(at: iCloudDrive, includingPropertiesForKeys: nil) else {
            found = nil
            return
        }
        found = items.first { url in
            // Households made before the rename are still called Driftwall Household.
            guard ["Nivra Household", "Driftwall Household"].contains(where: url.lastPathComponent.hasPrefix) else { return false }
            if fm.fileExists(atPath: url.appendingPathComponent("household.json").path) { return true }
            // Still arriving: iCloud shows a stub first. Ask for the real file.
            let stub = url.appendingPathComponent(".household.json.icloud")
            if fm.fileExists(atPath: stub.path) {
                try? fm.startDownloadingUbiquitousItem(at: url.appendingPathComponent("household.json"))
                return true
            }
            return false
        }
    }

    /// For a folder that is not in iCloud Drive (a Dropbox folder, say).
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Pick a folder you and your household can both open"
        panel.prompt = "Use this folder"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { join(url) }
    }

    /// Joins a household folder. If it is new, it becomes a household. Your member folder is made now.
    func join(_ root: URL) {
        try? fm.createDirectory(at: membersDir(root), withIntermediateDirectories: true)
        let info = root.appendingPathComponent("household.json")
        if !fm.fileExists(atPath: info.path) {
            let new = HouseholdInfo(id: UUID().uuidString, createdBy: engine.settings.deviceName, createdAt: Date())
            try? encoder.encode(new).write(to: info, options: .atomic)
        }
        engine.settings.householdFolder = root.path
        ensureMember(in: root)
        found = nil
        if canNotify {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        scan()
        Navigation.shared.showToast("You are in the household")
    }

    /// Leaves: your member folder and everything you shared in it is deleted.
    /// Pictures already added to anyone's library stay there. The last person out removes the household.
    func leave() {
        guard let root = folderURL else { return }
        try? fm.removeItem(at: memberDir(root, engine.settings.deviceID))
        let left = (try? fm.contentsOfDirectory(atPath: membersDir(root).path))?.filter { !$0.hasPrefix(".") } ?? []
        if left.isEmpty {
            // Only Nivra's own files are removed. The folder itself goes only if nothing else is in it,
            // so choosing a folder like your Dropbox can never delete your other files.
            try? fm.removeItem(at: membersDir(root))
            try? fm.removeItem(at: root.appendingPathComponent("household.json"))
            let rest = (try? fm.contentsOfDirectory(atPath: root.path))?.filter { $0 != ".DS_Store" } ?? ["?"]
            if rest.isEmpty { try? fm.removeItem(at: root) }
        }
        engine.settings.householdFolder = nil
        incoming = readyInbox()
        mine = []
        members = []
        uploadProblem = nil
        showInviteHelp = false
        lookForHousehold()
        Navigation.shared.showToast("You left the household")
    }

    /// True when the household folder lives in iCloud Drive (not Dropbox or another folder).
    var isInICloud: Bool {
        guard let root = folderURL else { return false }
        return root.standardizedFileURL.path.hasPrefix(iCloudDrive.standardizedFileURL.path)
    }

    /// macOS only lets Finder create an iCloud folder invitation (an app needs Apple's paid CloudKit setup),
    /// so Invite shows the folder in Finder and explains the three clicks.
    func invite() {
        guard let root = folderURL else { return }
        if isInICloud && !iCloudAvailable {
            Navigation.shared.showToast("Turn on iCloud Drive first")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([root])
        showInviteHelp = true
    }

    /// Opens the iCloud page of System Settings.
    func openICloudSettings() {
        let links = ["x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings?iCloud",
                     "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane"]
        for link in links {
            if let url = URL(string: link), NSWorkspace.shared.open(url) { return }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }

    private func showSharePicker(_ items: [Any]) {
        guard let window = NSApp.keyWindow, let view = window.contentView else { return }
        let picker = NSSharingServicePicker(items: items)
        let mouse = window.mouseLocationOutsideOfEventStream
        picker.show(relativeTo: NSRect(x: mouse.x, y: mouse.y, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    /// Makes (or refreshes) your member folder. It is created when you join and keeps your name up to date.
    private func ensureMember(in root: URL) {
        let dir = memberDir(root, engine.settings.deviceID)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("member.json")
        let existing = (try? Data(contentsOf: file)).flatMap { try? decoder.decode(MemberInfo.self, from: $0) }
        guard existing?.name != engine.settings.deviceName else { return }
        let info = MemberInfo(id: engine.settings.deviceID, name: engine.settings.deviceName, joinedAt: existing?.joinedAt ?? Date())
        try? encoder.encode(info).write(to: file, options: .atomic)
    }

    // MARK: - Sending

    func share(_ entry: LibraryEntry) {
        // A paired Mac on the same network is the quickest way: no iCloud, nothing stored.
        if LocalShare.shared.sendToNearby(entry) { return }
        // No household yet: nothing to set up, just send it with AirDrop, Messages or Mail.
        guard let root = folderURL else {
            showSharePicker([engine.url(for: entry)])
            return
        }
        do {
            ensureMember(in: root)
            let dir = memberDir(root, engine.settings.deviceID)
            let id = UUID().uuidString
            let source = engine.url(for: entry)
            if let free = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               free < max(entry.bytes * 2, 50_000_000) {
                engine.status = "Could not share: your Mac is almost out of space"
                Navigation.shared.showToast("Not enough space on this Mac to share. Free some up and try again.")
                return
            }
            let ext = source.pathExtension.isEmpty ? "jpg" : source.pathExtension
            let image = dir.appendingPathComponent("\(id).\(ext)")
            try fm.copyItem(at: source, to: image)

            let item = SharedWallpaper(
                id: id,
                from: engine.settings.deviceName,
                fromID: engine.settings.deviceID,
                file: image.lastPathComponent,
                sourceURL: entry.sourceURL,
                width: entry.width,
                height: entry.height,
                sharedAt: Date()
            )
            try encoder.encode(item).write(to: dir.appendingPathComponent("\(id).json"), options: .atomic)
            engine.settings.shareLog.append(ShareRecord(id: id, entryID: entry.id, sentAt: Date(), deliveredAt: nil))
            engine.settings.shareLog = Array(engine.settings.shareLog.suffix(300))
            engine.status = "Shared with your household"
            Navigation.shared.showToast("Shared with your household")
            scan()
        } catch {
            // Never leave a half-copied picture behind for the others to find.
            let dir = memberDir(root, engine.settings.deviceID)
            if let partial = try? fm.contentsOfDirectory(atPath: dir.path) {
                for name in partial where name.hasSuffix(".tmp") || name.contains(".sb-") { try? fm.removeItem(at: dir.appendingPathComponent(name)) }
            }
            let ns = error as NSError
            let full = ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError
            engine.status = full ? "Could not share: your disk or iCloud storage is full" : "Could not share: \(error.localizedDescription)"
            Navigation.shared.showToast(full ? "Not enough space to share. Free some up and try again."
                                             : "Could not share. Is the folder still there?")
        }
    }

    /// Takes one of your shared wallpapers out of the household folder.
    func stopSharing(_ item: SharedWallpaper) {
        guard let root = folderURL, isSafe(item) else { return }
        let dir = memberDir(root, engine.settings.deviceID)
        try? fm.removeItem(at: dir.appendingPathComponent("\(item.id).json"))
        try? fm.removeItem(at: dir.appendingPathComponent(item.file))
        scan()
        Navigation.shared.showToast("No longer shared")
    }

    // MARK: - Receiving

    func scan() {
        guard let root = folderURL else {
            watcher.watch([])
            mine = []
            members = []
            incoming = readyInbox()
            announce(incoming)
            autoAddIfWanted(incoming)
            incomingStyles = []
            lookForHousehold()
            return
        }
        guard fm.fileExists(atPath: root.path) else {
            watcher.watch([])
            // The folder is gone (deleted, or iCloud still catching up). Only nearby shares remain.
            mine = []
            members = []
            incoming = readyInbox()
            announce(incoming)
            autoAddIfWanted(incoming)
            incomingStyles = []
            return
        }
        ensureMember(in: root)

        let dirs = (try? fm.contentsOfDirectory(at: membersDir(root), includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        watcher.watch([root.path, membersDir(root).path] + dirs.map { $0.path })
        let oldest = Date().addingTimeInterval(-30 * 24 * 3600)
        var others: [SharedWallpaper] = []
        var mineNow: [SharedWallpaper] = []
        var names: [String] = []
        var acks: [String: Set<String>] = [:]     // member id -> shares they have confirmed
        var myAckFiles: [String: URL] = [:]       // share id -> my ack file
        var otherIDs: [String] = []               // the other members
        var sawStub = false                       // something is still arriving from iCloud

        for dir in dirs where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let memberID = dir.lastPathComponent
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []

            // iCloud can leave a stub (".name.icloud") instead of the file. Ask it for the real one.
            for url in files {
                let name = url.lastPathComponent
                if name.hasPrefix("."), name.hasSuffix(".icloud") {
                    sawStub = true
                    try? fm.startDownloadingUbiquitousItem(at: dir.appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count))))
                }
            }

            if memberID != engine.settings.deviceID { otherIDs.append(memberID) }

            for url in files where url.lastPathComponent.hasPrefix("ack-") && url.pathExtension == "json" {
                guard let data = try? Data(contentsOf: url), let ack = try? decoder.decode(ShareAck.self, from: data),
                      Net.isPlainID(ack.id) else { continue }
                acks[memberID, default: []].insert(ack.id)
                if memberID == engine.settings.deviceID { myAckFiles[ack.id] = url }
            }

            if memberID != engine.settings.deviceID,
               let data = try? Data(contentsOf: dir.appendingPathComponent("member.json")),
               let info = try? decoder.decode(MemberInfo.self, from: data) {
                names.append(info.name)
            }

            for url in files where url.pathExtension == "json" && url.lastPathComponent != "member.json" && !url.lastPathComponent.hasPrefix("ack-") {
                guard let data = try? Data(contentsOf: url),
                      let item = try? decoder.decode(SharedWallpaper.self, from: data),
                      isSafe(item), item.fromID == memberID else { continue }
                if memberID == engine.settings.deviceID {
                    // Your own shares are tidied away after 30 days so the folder does not grow for ever.
                    if item.sharedAt < oldest {
                        try? fm.removeItem(at: url)
                        try? fm.removeItem(at: dir.appendingPathComponent(item.file))
                    } else {
                        mineNow.append(item)
                    }
                } else {
                    others.append(item)
                }
            }
        }
        members = Array(Set(names)).sorted()
        if !members.isEmpty { showInviteHelp = false }   // someone joined: the steps did their job

        // Everyone else has it (or turned it down): take the picture out of the folder to free the space.
        let myDir = memberDir(root, engine.settings.deviceID)
        var stillThere: [SharedWallpaper] = []
        for item in mineNow {
            let received = !otherIDs.isEmpty && otherIDs.allSatisfy { acks[$0]?.contains(item.id) == true }
            if received {
                try? fm.removeItem(at: myDir.appendingPathComponent("\(item.id).json"))
                try? fm.removeItem(at: myDir.appendingPathComponent(item.file))
                if let index = engine.settings.shareLog.firstIndex(where: { $0.id == item.id }),
                   engine.settings.shareLog[index].deliveredAt == nil {
                    engine.settings.shareLog[index].deliveredAt = Date()
                    Navigation.shared.showToast("Your wallpaper was delivered")
                }
            } else {
                stillThere.append(item)
            }
        }
        mine = stillThere.sorted { $0.sharedAt > $1.sharedAt }
        checkUpload(of: stillThere, in: myDir)

        // Confirm what I have already dealt with, and tidy my confirmations once the sender has cleared the share.
        let othersIDs = Set(others.map { $0.id })
        for item in others where handled(item.id) && myAckFiles[item.id] == nil { writeAck(item.id) }
        if !sawStub {
            for (id, url) in myAckFiles where !othersIDs.contains(id) { try? fm.removeItem(at: url) }
        }

        let handledSet = Set(engine.settings.handledShares)
        var ready: [SharedWallpaper] = []
        for item in others.sorted(by: { $0.sharedAt > $1.sharedAt }) where !handledSet.contains(item.id) {
            if let image = imageURL(item), fm.fileExists(atPath: image.path) { ready.append(item) }
        }
        let all = (ready + readyInbox()).sorted { $0.sharedAt > $1.sharedAt }
        incoming = all
        announce(all)
        autoAddIfWanted(all)
        scanStyles(in: root)
    }

    /// Banners for shares you have not been told about. Each is announced once.
    private func announce(_ ready: [SharedWallpaper]) {
        let announced = Set(engine.settings.notifiedShares)
        let fresh = ready.filter { !notified.contains($0.id) && !announced.contains($0.id) }
        guard !fresh.isEmpty else { return }
        for item in fresh { notified.insert(item.id) }
        // A pile of old shares must not become a pile of banners: announce the newest three.
        for item in fresh.prefix(3) { notify(item) }
        engine.settings.notifiedShares = Array((engine.settings.notifiedShares + fresh.map { $0.id }).suffix(200))
    }

    // MARK: - Nearby inbox

    /// Pictures that came straight from a paired Mac wait here until you add them or say not now.
    private lazy var inboxDir: URL = {
        let dir = Store.root.appendingPathComponent("inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func receiveLocal(shareID: String, from: String, fromID: String, ext: String, sourceURL: String, data: Data) -> Bool {
        let safeExt = ["jpg", "jpeg", "png", "heic", "tiff", "webp"].contains(ext.lowercased()) ? ext.lowercased() : "jpg"
        let dir = inboxDir
        let image = dir.appendingPathComponent("\(shareID).\(safeExt)")
        guard !fm.fileExists(atPath: image.path) else { return true }
        do { try data.write(to: image, options: .atomic) } catch { return false }
        guard let size = Images.pixelSize(image) else {
            try? fm.removeItem(at: image)
            return false
        }
        let item = SharedWallpaper(id: shareID, from: String(from.prefix(60)), fromID: fromID, file: image.lastPathComponent,
                                   sourceURL: sourceURL, width: size.width, height: size.height, sharedAt: Date())
        do {
            try encoder.encode(item).write(to: dir.appendingPathComponent("\(shareID).json"), options: .atomic)
        } catch {
            try? fm.removeItem(at: image)
            return false
        }
        scan()
        return true
    }

    private func readyInbox() -> [SharedWallpaper] {
        let dir = inboxDir
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let done = Set(engine.settings.handledShares)
        var out: [SharedWallpaper] = []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), let item = try? decoder.decode(SharedWallpaper.self, from: data),
                  isSafe(item) else { continue }
            let image = dir.appendingPathComponent(item.file)
            if done.contains(item.id) {
                // Added or declined: the inbox copy is no longer needed.
                try? fm.removeItem(at: url)
                try? fm.removeItem(at: image)
            } else if fm.fileExists(atPath: image.path) {
                out.append(item)
            }
        }
        return out
    }

    func imageURL(_ item: SharedWallpaper) -> URL? {
        guard isSafe(item) else { return nil }
        let local = inboxDir.appendingPathComponent(item.file)
        if fm.fileExists(atPath: local.path) { return local }
        return folderURL.map { memberDir($0, item.fromID).appendingPathComponent(item.file) }
    }

    private func handled(_ id: String) -> Bool { engine.settings.handledShares.contains(id) }

    /// With the switch on in Devices, what your household shares goes straight into your library.
    private func autoAddIfWanted(_ items: [SharedWallpaper]) {
        guard engine.settings.autoAddShared, !autoAdding, !items.isEmpty else { return }
        autoAdding = true
        for item in items where !handled(item.id) { accept(item) }
        autoAdding = false
    }

    /// Tells the sender "I have it", so they can clear it out of the shared folder.
    private func writeAck(_ shareID: String) {
        guard let root = folderURL, Net.isPlainID(shareID) else { return }
        let dir = memberDir(root, engine.settings.deviceID)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let ack = ShareAck(id: shareID, by: engine.settings.deviceID, at: Date())
        try? encoder.encode(ack).write(to: dir.appendingPathComponent("ack-\(shareID).json"), options: .atomic)
    }

    /// Looks at the files you shared and says so when iCloud is not taking them.
    private func checkUpload(of items: [SharedWallpaper], in dir: URL) {
        var problem: String?
        var hint = ""
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey,
                                         .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey]
        for item in items {
            let url = URL(fileURLWithPath: dir.appendingPathComponent(item.file).path)   // fresh, so nothing is cached
            guard let values = try? url.resourceValues(forKeys: keys), values.isUbiquitousItem == true else { continue }
            let age = Date().timeIntervalSince(item.sharedAt)
            if values.ubiquitousItemIsUploaded == true { continue }   // it reached iCloud: any old error is stale
            if age > 180, let err = values.ubiquitousItemUploadingError as NSError? {   // brief errors fix themselves
                // Only blame storage when iCloud says so (4354 = not uploaded due to quota).
                let quota = err.domain == NSCocoaErrorDomain && err.code == 4354
                let offline = err.domain == NSCocoaErrorDomain && err.code == 4355
                if quota {
                    problem = "iCloud says your storage is full."
                    hint = "Free some space in System Settings > Apple ID > iCloud > Manage, or switch to a different folder with Leave, then Use another folder. It sends again by itself once there is room."
                } else if offline {
                    problem = "iCloud is not reachable right now."
                    hint = "Check your internet connection and that iCloud Drive is not paused in Finder. It sends again by itself once iCloud is back."
                } else {
                    problem = "iCloud could not upload what you shared (\(err.localizedDescription) [\(err.domain) \(err.code)])."
                    hint = "Try turning iCloud Drive off and on in System Settings > Apple ID > iCloud. It sends again by itself afterwards."
                }
                break
            }
            if values.ubiquitousItemIsUploaded != true, age > 600 {
                if values.ubiquitousItemIsUploading == true {
                    problem = "Your shared wallpaper is taking a long time to upload."
                    hint = "Large pictures need a good connection. Check your internet; it keeps going by itself."
                } else {
                    problem = "iCloud has not started uploading your shared wallpaper."
                    hint = "Make sure iCloud Drive is on and not paused, then give it a few minutes."
                }
                break
            }
        }
        if let problem, uploadProblem == nil {
            Navigation.shared.showToast("Sharing is stuck. Open Devices to see why.")
            engine.status = problem
        } else if problem == nil, let old = uploadProblem, engine.status == old {
            engine.status = "Ready"    // it sorted itself out: do not leave the old warning behind
        }
        uploadHint = hint
        uploadProblem = problem
    }

    /// True while you have shared pictures the others have not collected yet.
    var waitingCount: Int { mine.count }

    func accept(_ item: SharedWallpaper) {
        guard let url = imageURL(item) else { return }
        // Already in this library (same web address, or same file size and pixel size)? Do not add a second copy.
        let bytes = Images.fileSize(url)
        let duplicate = engine.entries.contains { e in
            (!item.sourceURL.isEmpty && e.sourceURL == item.sourceURL)
                || (bytes > 0 && e.bytes == bytes && e.width == item.width && e.height == item.height)
        }
        if duplicate {
            markHandled(item)
            Navigation.shared.showToast("You already have this one")
            return
        }
        // Only confirm once the picture is safely in your own library. A failed copy leaves it waiting.
        if engine.importFile(url, id: "shared-\(item.id)", sourceURL: item.sourceURL) {
            markHandled(item)
        } else {
            Navigation.shared.showToast("Could not add it. Is there enough space on this Mac?")
        }
    }

    func dismiss(_ item: SharedWallpaper) {
        markHandled(item)
    }

    private func markHandled(_ item: SharedWallpaper) {
        engine.settings.handledShares.append(item.id)
        if !fm.fileExists(atPath: inboxDir.appendingPathComponent("\(item.id).json").path) { writeAck(item.id) }
        scan()
    }

    private func notify(_ item: SharedWallpaper) {
        guard engine.settings.shareNotifications, canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(item.from) shared a wallpaper"
        content.body = "Add it to your library, or leave it for later."
        content.categoryIdentifier = "SHARE"
        content.userInfo = ["id": item.id]
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id, content: content, trigger: nil))
    }

    // MARK: - Notification callbacks

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["id"] as? String
        let action = response.actionIdentifier
        Task { @MainActor in
            if let id, let item = self.incoming.first(where: { $0.id == id }) {
                if action == "ADD" {
                    self.accept(item)
                } else if action != "LATER" {
                    AppWindows.shared.showMain(.devices)
                }
            }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}


// MARK: - Sharing styles

extension Household {
    /// Sends one style (its words and settings, no pictures) to everyone in the household.
    func shareStyle(_ style: Style) {
        guard let root = folderURL else {
            Navigation.shared.showToast("Set up a household in Devices first")
            return
        }
        ensureMember(in: root)
        let dir = memberDir(root, engine.settings.deviceID)
        let id = UUID().uuidString
        let item = SharedStyle(id: id, from: engine.settings.deviceName, fromID: engine.settings.deviceID,
                               name: style.name, query: style.query, exclude: style.exclude, colour: style.colour,
                               minSaves: style.minSaves, schedule: style.schedule, sharedAt: Date())
        do {
            try encoder.encode(item).write(to: dir.appendingPathComponent("style-\(id).json"), options: .atomic)
            Navigation.shared.showToast("Shared \(style.displayName) with your household")
        } catch {
            Navigation.shared.showToast("Could not share the style. Is the folder still there?")
        }
    }

    /// Finds styles others shared. Your own are tidied away after 30 days.
    func scanStyles(in root: URL) {
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        let dirs = (try? fm.contentsOfDirectory(at: membersDir(root), includingPropertiesForKeys: nil)) ?? []
        var found: [SharedStyle] = []
        for dir in dirs {
            let memberID = dir.lastPathComponent
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for url in files where url.lastPathComponent.hasPrefix("style-") && url.pathExtension == "json" {
                guard let data = try? Data(contentsOf: url),
                      let item = try? decoder.decode(SharedStyle.self, from: data),
                      Net.isPlainID(item.id), item.fromID == memberID else { continue }
                if memberID == engine.settings.deviceID {
                    if item.sharedAt < cutoff { try? fm.removeItem(at: url) }
                } else if !engine.settings.handledShares.contains(item.id) {
                    found.append(item)
                }
            }
        }
        incomingStyles = found.sorted { $0.sharedAt > $1.sharedAt }
        let fresh = found.filter { !notified.contains($0.id) }
        for item in fresh { notified.insert(item.id) }
        if let first = fresh.first, engine.settings.shareNotifications {
            Navigation.shared.showToast("\(first.from) shared a style: \(Self.plainWords(first.name, max: 40))")
        }
    }

    /// Anyone who can open the folder can write to it, so only plain words are used.
    static func plainWords(_ text: String, max: Int) -> String {
        let kept = text.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }
        return String(kept.prefix(max)).trimmingCharacters(in: .whitespaces)
    }

    func acceptStyle(_ item: SharedStyle) {
        engine.settings.handledShares.append(item.id)
        incomingStyles.removeAll { $0.id == item.id }
        let name = Self.plainWords(item.name, max: 40)
        let query = Self.plainWords(item.query, max: 60)
        guard let style = engine.addCustomStyle(name: name, query: query) else { return }
        engine.setTweak(style.id) { tweak in
            tweak.exclude = item.exclude.map { Self.plainWords($0, max: 60) }
            if let colour = item.colour, WallColors.hexes.contains(colour) { tweak.colour = colour }
            if let saves = item.minSaves { tweak.minSaves = min(2000, max(0, saves)) }
            if let schedule = item.schedule, ["day", "night", "light", "dark"].contains(schedule) { tweak.schedule = schedule }
        }
        Navigation.shared.showToast("Added \(style.displayName)")
    }

    func dismissStyle(_ item: SharedStyle) {
        engine.settings.handledShares.append(item.id)
        incomingStyles.removeAll { $0.id == item.id }
    }
}
