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

/// Checks the GitHub releases of the project for a newer version. It never installs anything:
/// it tells you and opens the download page.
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
    private var timer: Timer?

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
    }

    func check(manual: Bool = false) async {
        state = .checking
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Driftwall/\(currentVersion)", forHTTPHeaderField: "User-Agent")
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
                // Only ever open a secure GitHub address.
                let candidate = URL(string: zip ?? release.html_url)
                let link = Net.isSafe(candidate) && (candidate?.host?.hasSuffix("github.com") ?? false) ? candidate! : URL(string: "https://github.com/\(Self.repo)/releases")!
                state = .available(version: remote, url: link)
            } else {
                state = .upToDate
            }
        } catch {
            state = manual ? .failed("Could not reach GitHub") : .idle
        }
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
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                Text("Version \(version) is available").font(Typo.cardTitle)
                Spacer()
                Button("Download") { NSWorkspace.shared.open(url) }
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .tip("Opens the download from GitHub")
            }
            .card(padding: 14)
        }
    }
}
