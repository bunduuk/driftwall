import Foundation
import Security
import UIKit

struct StoredPicture: Codable, Identifiable, Hashable {
    let id: String
    var liked: Bool
}

struct PairedMac: Codable {
    var macID: String
    var name: String
}

struct StoredState: Codable {
    var pictures: [StoredPicture] = []
    var currentID: String?
    var currentBy: String?        // "mac" or "phone"
    var currentAt: Date?
    var syncedAt: Date?
    /// A choice or heart made while the Mac could not be reached. It is sent next time.
    var pendingChoice: String?
    var pendingLikes: [String: Bool] = [:]
    /// A picture picked in the app that the shortcut should put on this phone next.
    var pendingApply: String?
    /// The picture last handed to the phone's wallpaper.
    var phoneShownID: String?
}

/// Where a change of wallpaper should land.
enum WallpaperTarget: String, CaseIterable {
    case phone, mac, both

    var title: String {
        switch self { case .phone: return "Phone"; case .mac: return "Mac"; case .both: return "Both" }
    }
    var icon: String {
        switch self { case .phone: return "iphone"; case .mac: return "laptopcomputer"; case .both: return "square.on.square" }
    }
    var setsPhone: Bool { self != .mac }
    var pushesToMac: Bool { self != .phone }
}

/// Everything the phone keeps: its pictures (in the app's own storage, not iCloud and not in backups),
/// which Mac it is paired with, and the secret for that Mac (in the Keychain).
enum Storage {
    private static let lock = NSLock()

    static let folder: URL = {
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Pictures can always be fetched again, so they are left out of iCloud and device backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()

    private static var stateFile: URL { folder.appendingPathComponent("state.json") }

    static func state() -> StoredState {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: stateFile),
              let state = try? JSONDecoder().decode(StoredState.self, from: data) else { return StoredState() }
        return state
    }

    static func update(_ change: (inout StoredState) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var state = (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(StoredState.self, from: $0) } ?? StoredState()
        change(&state)
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: stateFile, options: .atomic) }
    }

    static func url(for id: String) -> URL { folder.appendingPathComponent(PhoneProtocol.safeName(id) + ".jpg") }
    static func data(for id: String) -> Data? { try? Data(contentsOf: url(for: id)) }
    static func exists(_ id: String) -> Bool { FileManager.default.fileExists(atPath: url(for: id).path) }
    static func save(_ data: Data, for id: String) throws { try data.write(to: url(for: id), options: .atomic) }
    static func remove(_ id: String) { try? FileManager.default.removeItem(at: url(for: id)) }

    static func removeEverything() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    static var bytesUsed: Int64 {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.reduce(0) { total, name in
            let size = (try? folder.appendingPathComponent(name).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return total + Int64(size)
        }
    }

    // MARK: Settings

    /// When the shortcut runs by itself (an automation, or from the Shortcuts app) and the app has not picked
    /// anything, move on to the next picture instead of setting the same one again.
    static var rotateOnRun: Bool {
        get { UserDefaults.standard.bool(forKey: "rotateOnRun") }
        set { UserDefaults.standard.set(newValue, forKey: "rotateOnRun") }
    }

    static var target: WallpaperTarget {
        get { WallpaperTarget(rawValue: UserDefaults.standard.string(forKey: "target") ?? "") ?? .both }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "target") }
    }

    /// How many wallpapers to keep on the phone.
    static var keepCount: Int {
        get { let n = UserDefaults.standard.integer(forKey: "keepCount"); return n == 0 ? 40 : n }
        set { UserDefaults.standard.set(newValue, forKey: "keepCount") }
    }

    /// This phone's own id, made once.
    static var phoneID: String {
        if let saved = UserDefaults.standard.string(forKey: "phoneID") { return saved }
        let fresh = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(fresh, forKey: "phoneID")
        return fresh
    }

    static var phoneName: String {
        get { UserDefaults.standard.string(forKey: "phoneName") ?? "My iPhone" }
        set { UserDefaults.standard.set(newValue, forKey: "phoneName") }
    }

    static var mac: PairedMac? {
        get { UserDefaults.standard.data(forKey: "mac").flatMap { try? JSONDecoder().decode(PairedMac.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "mac") }
    }

    /// The pixel size of this screen, which is what the Mac cuts pictures to.
    static var screenSize: (width: Int, height: Int) {
        let bounds = UIScreen.main.nativeBounds
        let w = Int(min(bounds.width, bounds.height)), h = Int(max(bounds.width, bounds.height))
        return (w, h)
    }

    // MARK: Keychain (readable after the first unlock, so a wallpaper automation can run with the phone locked)

    private static func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.nivra.phone",
         kSecAttrAccount as String: "mac-secret"]
    }

    static var secret: Data? {
        get {
            var q = query()
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }
            return result as? Data
        }
        set {
            SecItemDelete(query() as CFDictionary)
            guard let newValue else { return }
            var q = query()
            q[kSecValueData as String] = newValue
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
