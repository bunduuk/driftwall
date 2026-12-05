import Foundation
import Security

/// API keys (Pexels, Unsplash, OpenAI, fal) live in the macOS Keychain, not in the settings file.
/// They share one Keychain item, so macOS asks for permission at most once.
final class Secrets: @unchecked Sendable {
    static let shared = Secrets()

    private let lock = NSLock()
    private var values: [String: String] = [:]
    private var loaded = false
    private var readFailed = false      // the Keychain said no (for example access was denied): write nothing
    private let service = "app.nivra.mac"
    private let account = "api-keys"

    /// True once keys from an older settings file were moved in, so the file can be rewritten without them.
    private(set) var migrated = false

    private init() {}

    func value(_ name: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return values[name] ?? ""
    }

    func set(_ value: String, for name: String) {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard (values[name] ?? "") != value else { return }
        values[name] = value.isEmpty ? nil : value
        // Writing after a failed read would replace every saved key with just this one.
        guard !readFailed else { return }
        write(values)
    }

    /// Moves a key found in an older settings file into the Keychain, unless one is already there.
    func migrate(_ name: String, _ value: String) {
        guard self.value(name).isEmpty else { return }
        set(value, for: name)
        migrated = true
    }

    private func loadIfNeeded() {
        guard !loaded || readFailed else { return }
        loaded = true
        values = read()
    }

    private func read() -> [String: String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            readFailed = false
            // Keys saved before the rename sit under the old name. Copy them across once.
            if let old = readOld(), !old.isEmpty { write(old); return old }
            return [:]
        }
        guard status == errSecSuccess, let data = result as? Data,
              let stored = try? JSONDecoder().decode([String: String].self, from: data) else {
            readFailed = true
            return values
        }
        readFailed = false
        return stored
    }

    private func readOld() -> [String: String]? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Migration.oldBundleID,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    private func write(_ dictionary: [String: String]) {
        guard let data = try? JSONEncoder().encode(dictionary) else { return }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
