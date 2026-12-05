import SwiftUI

private struct GitHubRelease: Decodable {
    let tag_name: String
    let html_url: String
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
}

/// Checks the GitHub releases of the project for a newer version, and can install it in one click:
/// it downloads the release zip, checks it is really Nivra and newer, swaps the app and reopens it.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// owner/name of the GitHub repository. Change this if the repository is renamed.
    static let repo = "bunduuk/driftwall"

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL)
        case failed(String)
    }

    @Published var state: State = .idle
    @Published var lastChecked: Date?
    /// What the one-click install is doing right now ("Downloading...", "Checking..."), nil when idle.
    @Published var progress: String?
    @Published var installError: String?
    /// The release zip of the newest version, when GitHub lists one.
    private(set) var zipURL: URL?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// Checks shortly after launch, then once a day, if automatic checking is on.
    func start() {
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if Engine.shared.settings.autoCheckUpdates { await check() }
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { _ in
            Task { @MainActor in
                if Engine.shared.settings.autoCheckUpdates { await Updater.shared.check() }
            }
        }
        timer?.tolerance = 3600
        // A Mac that sleeps through the day misses the timer, so look again after waking if it has been a while.
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { _ in
                Task { @MainActor in await Updater.shared.checkIfDue() }
            }
        }
    }

    /// Checks if automatic checking is on and the last check was more than 12 hours ago.
    func checkIfDue() async {
        guard Engine.shared.settings.autoCheckUpdates, progress == nil else { return }
        if let last = lastChecked, Date().timeIntervalSince(last) < 12 * 3600 { return }
        await check()
    }

    func check(manual: Bool = false) async {
        guard progress == nil else { return }
        let before = state
        state = .checking
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Nivra/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        do {
            let (data, response) = try await Net.data(for: request, limit: 2_000_000)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            lastChecked = Date()
            if code == 404 {
                state = manual ? .failed("No release is published yet") : .upToDate
                return
            }
            guard code == 200 else { state = manual ? .failed("GitHub answered with error \(code)") : .idle; return }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let remote = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            if Self.isNewer(remote, than: currentVersion) {
                let zip = release.assets.first { $0.name.lowercased().hasSuffix(".zip") }?.browser_download_url
                // Only ever use a secure GitHub address.
                func trusted(_ text: String?) -> URL? {
                    guard let text, let url = URL(string: text), Net.isSafe(url),
                          let host = url.host?.lowercased(), host == "github.com" || host.hasSuffix(".github.com") else { return nil }
                    return url
                }
                zipURL = trusted(zip)
                let link = zipURL ?? trusted(release.html_url) ?? URL(string: "https://github.com/\(Self.repo)/releases")!
                state = .available(version: remote, url: link)
                if !manual, before != state { Navigation.shared.showToast("Nivra \(remote) is available. Open Settings to install it.") }
            } else {
                zipURL = nil
                state = .upToDate
            }
        } catch {
            state = manual ? .failed("Could not reach GitHub") : .idle
        }
    }

    /// True when this copy of the app can replace itself: it is an .app in a folder you can write to,
    /// and not one macOS is running from a read-only, temporary place (a freshly downloaded, unmoved app).
    var canInstallInPlace: Bool {
        let app = Bundle.main.bundleURL
        let fm = FileManager.default
        return app.pathExtension == "app" && zipURL != nil
            && !app.path.contains("/AppTranslocation/")
            && fm.isWritableFile(atPath: app.path)
            && fm.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Downloads the newest release, checks it, swaps the app and reopens it.
    func install() async {
        guard progress == nil, case .available(let version, let page) = state else { return }
        guard canInstallInPlace, let zip = zipURL else {
            // Cannot swap in place (for example it runs from Downloads): open the download instead.
            NSWorkspace.shared.open(page)
            installError = "Move Nivra into your Applications folder first, then update again. The download page is open."
            return
        }
        installError = nil
        progress = "Downloading Nivra \(version)..."
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("NivraUpdate-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            var request = URLRequest(url: zip)
            request.setValue("Nivra/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 120
            let (data, response) = try await Net.data(for: request, limit: 150_000_000)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count > 100_000 else { throw UpdateError.download }
            let zipFile = work.appendingPathComponent("update.zip")
            try data.write(to: zipFile)

            progress = "Checking the download..."
            let extracted = work.appendingPathComponent("new")
            let wantedID = Bundle.main.bundleIdentifier ?? "app.driftwall.mac"
            let verdict = await Task.detached(priority: .userInitiated) { () -> UpdateError? in
                guard Self.run("/usr/bin/ditto", ["-x", "-k", zipFile.path, extracted.path]) == 0 else { return .unpack }
                let app = ["Nivra.app", "Driftwall.app"].map { extracted.appendingPathComponent($0) }
                    .first { FileManager.default.fileExists(atPath: $0.path) } ?? extracted.appendingPathComponent("Nivra.app")
                guard let bundle = Bundle(url: app), bundle.bundleIdentifier == wantedID,
                      let found = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                      found == version else { return .wrongApp }
                guard Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0 else { return .signature }
                return nil
            }.value
            if let verdict { throw verdict }

            progress = "Installing..."
            let script = work.appendingPathComponent("swap.sh")
            let text = """
            #!/bin/sh
            # Waits for Nivra to quit, swaps in the new copy (keeping the old one until it works), reopens it.
            while kill -0 "$1" 2>/dev/null; do sleep 0.3; done
            OLD="$2"; NEW="$3"; BAK="$OLD.previous"
            rm -rf "$BAK"
            if mv "$OLD" "$BAK"; then
              if mv "$NEW" "$OLD"; then rm -rf "$BAK"; else mv "$BAK" "$OLD"; fi
            fi
            xattr -dr com.apple.quarantine "$OLD" 2>/dev/null
            open "$OLD"
            rm -rf "$4"
            """
            try text.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

            let newApp = ["Nivra.app", "Driftwall.app"].map { extracted.appendingPathComponent($0) }
                .first { FileManager.default.fileExists(atPath: $0.path) } ?? extracted.appendingPathComponent("Nivra.app")
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier),
                                Bundle.main.bundleURL.path,
                                newApp.path, work.path]
            helper.standardInput = FileHandle.nullDevice
            helper.standardOutput = FileHandle.nullDevice
            helper.standardError = FileHandle.nullDevice
            try helper.run()
            NSApp.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: work)
            progress = nil
            installError = (error as? LocalizedError)?.errorDescription ?? "The update could not be installed. You can still download it from the release page."
        }
    }

    private enum UpdateError: LocalizedError {
        case download, unpack, wrongApp, signature
        var errorDescription: String? {
            switch self {
            case .download: return "The download did not finish. Try again."
            case .unpack: return "The download could not be unpacked."
            case .wrongApp: return "The download was not the expected version of Nivra, so it was not installed."
            case .signature: return "The download failed its integrity check, so it was not installed."
            }
        }
    }

    private nonisolated static func run(_ tool: String, _ args: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func isNewer(_ remote: String, than local: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 } }
        let a = parts(remote), b = parts(local)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// Shown on the Now page when a newer version exists.
struct UpdateBanner: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        if case .available(let version, let url) = updater.state {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                    Text("Version \(version) is available").font(Typo.cardTitle)
                    Spacer()
                    if let progress = updater.progress {
                        ProgressView().controlSize(.small)
                        Text(progress).font(Typo.small).foregroundColor(Theme.text2)
                    } else if updater.canInstallInPlace {
                        Button("Install and restart") { Task { await updater.install() } }
                            .buttonStyle(PrimaryButtonStyle(compact: true))
                            .tip("Downloads it, replaces Nivra and opens it again")
                    } else {
                        Button("Download") { NSWorkspace.shared.open(url) }
                            .buttonStyle(PrimaryButtonStyle(compact: true))
                            .tip("Opens the download from GitHub")
                    }
                }
                if let error = updater.installError {
                    Text(error).font(Typo.small).foregroundColor(Theme.text2)
                }
            }
            .card(padding: 14)
        }
    }
}
