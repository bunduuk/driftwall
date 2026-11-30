import SwiftUI

/// Where a wallpaper came from, worked out from its id and page link.
/// Links only count when they point at a known source, because shared wallpapers carry a link from someone else.
struct Origin {
    let name: String
    let page: URL?
    let credit: String?
    let creditURL: URL?

    private static let known: [(host: String, name: String)] = [
        ("wallhaven.cc", "Wallhaven"),
        ("pexels.com", "Pexels"),
        ("unsplash.com", "Unsplash"),
        ("wikimedia.org", "Wikimedia Commons"),
    ]

    private static func safe(_ text: String?) -> URL? {
        guard let text, !text.isEmpty, let url = URL(string: text), url.scheme == "https",
              let host = url.host?.lowercased() else { return nil }
        return known.contains { host == $0.host || host.hasSuffix("." + $0.host) } ? url : nil
    }

    private static func name(for url: URL?) -> String? {
        guard let host = url?.host?.lowercased() else { return nil }
        return known.first { host == $0.host || host.hasSuffix("." + $0.host) }?.name
    }

    /// A wallpaper in your library.
    static func of(_ entry: LibraryEntry) -> Origin? {
        switch entry.styleID {
        case "mine": return Origin(name: "Added by you", page: nil, credit: nil, creditURL: nil)
        case "made": return Origin(name: "Made with AI", page: nil, credit: nil, creditURL: nil)
        default: break
        }
        let page = safe(entry.sourceURL)
        guard let name = name(for: page) else {
            return entry.styleID == "shared" ? Origin(name: "Shared with you", page: nil, credit: nil, creditURL: nil) : nil
        }
        return Origin(name: name, page: page, credit: entry.credit, creditURL: safe(entry.creditURL))
    }

    /// A picture from a source that has not been added yet.
    static func of(_ item: Wallhaven.Item) -> Origin {
        let id = item.id
        let link: String
        let name: String
        if id.hasPrefix("pexels-") { link = "https://www.pexels.com/photo/\(id.dropFirst(7))/"; name = "Pexels" }
        else if id.hasPrefix("unsplash-") { link = "https://unsplash.com/photos/\(id.dropFirst(9))"; name = "Unsplash" }
        else if id.hasPrefix("commons-") { link = "https://commons.wikimedia.org/?curid=\(id.dropFirst(8))"; name = "Wikimedia Commons" }
        else { link = "https://wallhaven.cc/w/\(id)"; name = "Wallhaven" }
        return Origin(name: name, page: URL(string: link), credit: item.credit, creditURL: safe(item.creditURL))
    }
}

/// A small label showing the source. Press it to open the original page. Unsplash also shows the photographer.
struct SourceChip: View {
    let origin: Origin

    var body: some View {
        HStack(spacing: 6) {
            if let page = origin.page {
                Button { NSWorkspace.shared.open(page) } label: {
                    HStack(spacing: 4) {
                        Text(origin.name)
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .tip("Open the original page")
            } else {
                Text(origin.name)
            }
            if let credit = origin.credit {
                Text("by").foregroundColor(Theme.text3)
                if let url = origin.creditURL {
                    Button(credit) { NSWorkspace.shared.open(url) }
                        .buttonStyle(.plain)
                        .tip("Open \(credit)'s profile")
                } else {
                    Text(credit)
                }
            }
        }
        .font(Typo.small)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .glass(Capsule())
    }
}
