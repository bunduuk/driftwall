import AppKit

/// Nivra used to be called Driftwall. The first time Nivra opens it carries over what Driftwall kept:
/// the library folder (moved in `Store.root`), the settings and API keys. Paired iPhones pair again,
/// because the pairing keys changed with the name.
enum Migration {
    static let oldName = "Driftwall"
    static let oldBundleID = "app.driftwall.mac"
    private static let doneKey = "migratedFromDriftwall"

    /// Runs before anything reads the library or the settings.
    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)

        // Small settings macOS kept for the old app, such as when the wallpaper last changed.
        if let old = defaults.persistentDomain(forName: oldBundleID) {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }

        _ = Store.root
        if Store.movedFromOldName {
            try? FileManager.default.removeItem(at: Store.root.appendingPathComponent("phones.json"))
        }

        // Caches can always be made again.
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: caches.appendingPathComponent(oldName))

        // A copy of the old app still running would fight over the wallpaper.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID) {
            app.terminate()
        }
    }
}
