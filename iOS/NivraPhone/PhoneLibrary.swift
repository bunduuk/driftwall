import SwiftUI
import UIKit

/// What the screens show: the pictures stored on this phone and the link to the Mac.
@MainActor
final class PhoneLibrary: ObservableObject {
    @Published private(set) var state = Storage.state()
    @Published private(set) var mac = Storage.mac
    @Published private(set) var syncing = false
    @Published private(set) var progress: (done: Int, total: Int)?
    @Published var message: String?
    /// A short note about something just done, such as "Sent to your Mac".
    @Published var notice: String?
    @Published var phoneName = Storage.phoneName

    /// Kept up to date in reload(), so screens do not ask the Keychain every time they redraw.
    @Published private(set) var isPaired = Storage.mac != nil && Storage.secret != nil
    var pictures: [StoredPicture] { state.pictures }
    var current: StoredPicture? { state.pictures.first { $0.id == state.currentID } ?? state.pictures.first }

    func reload() {
        state = Storage.state()
        mac = Storage.mac
        let paired = mac != nil && Storage.secret != nil
        if paired != isPaired { isPaired = paired }
    }

    /// Opened from the QR code scanner.
    func pair(text: String, name: String) async -> Bool {
        guard let code = PairingLink(text: text) else {
            message = "That is not a Nivra code. Scan the one shown on your Mac."
            return false
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        syncing = true
        do {
            try await MacLink.pair(code, phoneName: clean.isEmpty ? "My iPhone" : String(clean.prefix(40)))
        } catch {
            syncing = false
            message = error.localizedDescription
            return false
        }
        syncing = false
        phoneName = Storage.phoneName
        reload()
        await sync()
        return true
    }

    func sync() async {
        guard isPaired, !syncing else { return }
        syncing = true
        progress = nil
        message = nil
        defer { syncing = false; progress = nil; reload() }
        do {
            try await MacLink.sync { [weak self] done, total in
                Task { @MainActor in self?.progress = (done, total); self?.reload() }
            }
        } catch {
            message = error.localizedDescription
        }
    }

    @Published var target = Storage.target

    /// A picture shown on the Now page that has not been set yet (the person pressed Next).
    @Published var previewID: String?

    /// What the Now page shows: the preview if there is one, otherwise the picture in use.
    var shown: StoredPicture? {
        previewID.flatMap { id in state.pictures.first { $0.id == id } } ?? current
    }

    /// Moves the Now page on to the next picture without setting it anywhere.
    func showNext() {
        let list = state.pictures
        guard !list.isEmpty else { return }
        let index = list.firstIndex { $0.id == shown?.id } ?? -1
        previewID = list[(index + 1) % list.count].id
    }

    func setTarget(_ new: WallpaperTarget) {
        target = new
        Storage.target = new
    }

    /// Puts a picture where the switch says: on this phone (through the shortcut), on the Mac, or both.
    func apply(_ picture: StoredPicture) {
        let t = target
        Storage.update { state in
            if state.currentID != picture.id {
                state.currentID = picture.id
                state.currentBy = "phone"
                state.currentAt = Date()
            }
            // Always tell the Mac, even when this picture is already the one in use here: the Mac may not have it.
            if t.pushesToMac { state.pendingChoice = picture.id }
            if t.setsPhone { state.pendingApply = picture.id }
        }
        previewID = nil
        reload()
        if t.pushesToMac {
            notice = "Sending to your Mac…"
            Task {
                let sent = await MacLink.push()
                reload()
                if sent {
                    notice = "Sent to your Mac"
                } else {
                    notice = nil
                    message = "Could not reach your Mac. Open Nivra there and keep both on the same Wi-Fi, then try again."
                }
            }
        }
        if t.setsPhone { runShortcut() }
    }

    var actionTitle: String {
        switch target { case .phone: return "Set on phone"; case .mac: return "Send to Mac"; case .both: return "Set on both" }
    }

    func toggleLike(_ picture: StoredPicture) {
        let want = !picture.liked
        Storage.update { state in
            if let i = state.pictures.firstIndex(where: { $0.id == picture.id }) { state.pictures[i].liked = want }
            state.pendingLikes[picture.id] = want
        }
        reload()
        Task { await MacLink.like(picture.id, want); reload() }
    }

    func next() -> StoredPicture? {
        let list = state.pictures
        guard !list.isEmpty else { return nil }
        let index = list.firstIndex { $0.id == state.currentID } ?? -1
        return list[(index + 1) % list.count]
    }

    func setKeepCount(_ n: Int) {
        Storage.keepCount = n
        objectWillChange.send()
    }

    var keepCount: Int { Storage.keepCount }

    func rename(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        Storage.phoneName = String(clean.prefix(40))
        phoneName = Storage.phoneName
    }

    func forgetMac() {
        Storage.secret = nil
        Storage.mac = nil
        Storage.removeEverything()
        Storage.update { $0 = StoredState() }
        reload()
    }

    var storageText: String {
        ByteCountFormatter.string(fromByteCount: Storage.bytesUsed, countStyle: .file)
    }

    /// Opens the Nivra shortcut, which sets the wallpaper. iPhone apps cannot do that themselves.
    func runShortcut() {
        var parts = URLComponents(string: "shortcuts://run-shortcut")!
        parts.queryItems = [URLQueryItem(name: "name", value: Config.shortcutName),
                            URLQueryItem(name: "x-success", value: "nivraphone://done"),
                            URLQueryItem(name: "x-cancel", value: "nivraphone://done"),
                            URLQueryItem(name: "x-error", value: "nivraphone://done")]
        if let url = parts.url { UIApplication.shared.open(url) }
    }

    /// Hands the bundled shortcut to the Shortcuts app, which shows its own Add Shortcut screen for you to confirm.
    func installShortcut() {
        guard let file = Config.shortcutFile else {
            // No ready-made file in this build: the steps are shown in Settings, so open Shortcuts to follow them.
            openShortcuts()
            return
        }
        // Shortcuts opens it from a copy outside the app bundle.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Nivra.shortcut")
        try? FileManager.default.removeItem(at: copy)
        do { try FileManager.default.copyItem(at: file, to: copy) } catch {
            message = "Could not prepare the shortcut: \(error.localizedDescription)"
            return
        }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              let top = Self.topController(from: window.rootViewController) else { return }
        let controller = UIDocumentInteractionController(url: copy)
        controller.uti = "com.apple.shortcuts.shortcut"
        Self.holder = controller
        let anchor = CGRect(x: window.bounds.midX, y: window.bounds.maxY - 60, width: 1, height: 1)
        if !controller.presentOpenInMenu(from: anchor, in: top.view, animated: true) {
            message = "Could not open Shortcuts. Open the app Shortcuts once and try again."
        }
    }

    private static var holder: UIDocumentInteractionController?

    private static func topController(from root: UIViewController?) -> UIViewController? {
        var top = root
        while let next = top?.presentedViewController { top = next }
        return top
    }

    func openShortcuts() {
        if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
    }

    @Published var rotateOnRun = Storage.rotateOnRun {
        didSet { Storage.rotateOnRun = rotateOnRun }
    }

    /// Whether the person has said they added the shortcut. The app cannot see Shortcuts' list.
    @Published var shortcutAdded = UserDefaults.standard.bool(forKey: "shortcutAdded")

    func markShortcutAdded(_ added: Bool) {
        shortcutAdded = added
        UserDefaults.standard.set(added, forKey: "shortcutAdded")
    }
}
