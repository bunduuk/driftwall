import Foundation

/// Where wallpapers can come from. All are free. Wallhaven is the default.
enum ImageSource: String, CaseIterable, Identifiable {
    case wallhaven, pexels, commons, unsplash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wallhaven: return "Wallhaven"
        case .pexels: return "Pexels"
        case .commons: return "Wikimedia Commons"
        case .unsplash: return "Unsplash"
        }
    }

    var detail: String {
        switch self {
        case .wallhaven: return "Wallpapers people have saved and rated. Best match for abstract and illustrated styles."
        case .pexels: return "Free photos. Needs a free key from pexels.com/api. Good for nature, flowers and landscapes."
        case .commons: return "Featured pictures chosen by the Wikimedia community. No key needed. Great for nature, space and landscapes."
        case .unsplash: return "Free, high quality photos. Needs a free key from unsplash.com/developers. Good for nature, cities and moody scenes."
        }
    }

    var needsKey: Bool { self == .pexels || self == .unsplash }

    var keyPage: String {
        switch self {
        case .pexels: return "https://www.pexels.com/api/"
        case .unsplash: return "https://unsplash.com/developers"
        default: return ""
        }
    }
}

/// Asks one source for pictures matching a style. Every source answers in the same shape.
enum Sources {
    /// Photos from Pexels, Unsplash and Commons: 4K when upscaling is off, otherwise a little smaller is fine.
    private static var minPhotoWidth: Int { Wallhaven.allowSmaller.value ? 2560 : 3840 }

    private struct PexelsResponse: Decodable {
        struct Photo: Decodable {
            struct Src: Decodable { let original: String; let large: String; let medium: String }
            let id: Int
            let width: Int
            let height: Int
            let src: Src
        }
        let photos: [Photo]
    }

    private struct UnsplashResponse: Decodable {
        struct Photo: Decodable {
            struct Urls: Decodable { let raw: String; let regular: String; let small: String }
            struct User: Decodable {
                struct Links: Decodable { let html: String }
                let name: String
                let links: Links
            }
            let id: String
            let width: Int
            let height: Int
            let urls: Urls
            let user: User?
        }
        let results: [Photo]
    }

    private struct CommonsResponse: Decodable {
        struct Page: Decodable {
            struct Info: Decodable {
                let url: String
                let thumburl: String?
                let width: Int
                let height: Int
                let mime: String?
            }
            let pageid: Int
            let index: Int?
            let imageinfo: [Info]?
        }
        struct Query: Decodable { let pages: [String: Page] }
        let query: Query?
    }

    enum SourceError: LocalizedError {
        case missingKey(String)
        case badStatus(String, Int)
        var errorDescription: String? {
            switch self {
            case .missingKey(let name): return "\(name) needs a key. Add it in Settings."
            case .badStatus(let name, let code): return "\(name) answered with error \(code)"
            }
        }
    }

    static func search(_ source: ImageSource, style: Style, page: Int, colors: String?, pexelsKey: String, unsplashKey: String = "", lenient: Bool = false) async throws -> [Wallhaven.Item] {
        switch source {
        case .wallhaven: return try await Wallhaven.search(style: style, page: page, colors: colors, lenient: lenient)
        case .pexels: return try await pexels(style, page, key: pexelsKey)
        case .commons: return try await commons(style, page)
        case .unsplash: return try await unsplash(style, page, key: unsplashKey)
        }
    }

    private static func fetch(_ url: URL, key: String? = nil, name: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Driftwall/0.1", forHTTPHeaderField: "User-Agent")
        if let key { request.setValue(key, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await Net.data(for: request, limit: 5_000_000)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SourceError.badStatus(name, http.statusCode)
        }
        return data
    }

    private static func pexels(_ style: Style, _ page: Int, key: String) async throws -> [Wallhaven.Item] {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SourceError.missingKey("Pexels") }
        var components = URLComponents(string: "https://api.pexels.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: style.query),
            URLQueryItem(name: "orientation", value: "landscape"),
            URLQueryItem(name: "size", value: "large"),
            URLQueryItem(name: "per_page", value: "40"),
            URLQueryItem(name: "page", value: String(page)),
        ]
        let data = try await fetch(components.url!, key: trimmed, name: "Pexels")
        let decoded = try JSONDecoder().decode(PexelsResponse.self, from: data)
        return decoded.photos
            .filter { $0.width >= minPhotoWidth }
            .map {
                Wallhaven.Item(id: "pexels-\($0.id)", path: $0.src.original, resolution: "\($0.width)x\($0.height)",
                               favorites: 0, views: 0,
                               thumbs: Wallhaven.Thumbs(large: $0.src.large, small: $0.src.medium))
            }
    }

    private static func unsplash(_ style: Style, _ page: Int, key: String) async throws -> [Wallhaven.Item] {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SourceError.missingKey("Unsplash") }
        var components = URLComponents(string: "https://api.unsplash.com/search/photos")!
        components.queryItems = [
            URLQueryItem(name: "query", value: style.query),
            URLQueryItem(name: "orientation", value: "landscape"),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page)),
        ]
        let data = try await fetch(components.url!, key: "Client-ID \(trimmed)", name: "Unsplash")
        let decoded = try JSONDecoder().decode(UnsplashResponse.self, from: data)
        return decoded.results
            .filter { $0.width >= minPhotoWidth }
            .map {
                // "raw" can be enormous: ask Unsplash's image service for a 3840-wide copy.
                let full = $0.urls.raw + ($0.urls.raw.contains("?") ? "&" : "?") + "w=3840&q=85&fm=jpg&fit=max"
                return Wallhaven.Item(id: "unsplash-\($0.id)", path: full, resolution: "\($0.width)x\($0.height)",
                                      favorites: 0, views: 0,
                                      thumbs: Wallhaven.Thumbs(large: $0.urls.regular, small: $0.urls.small),
                                      credit: $0.user?.name,
                                      creditURL: $0.user.map { $0.links.html + "?utm_source=Driftwall&utm_medium=referral" })
            }
    }

    /// Wikimedia asks apps to say who they are in the User-Agent.
    private static let commonsAgent = "Driftwall/0.1 (https://github.com/bunduuk/driftwall)"

    private static func commons(_ style: Style, _ page: Int) async throws -> [Wallhaven.Item] {
        // Featured pictures first, then ones the community marked as good quality.
        for category in ["Featured pictures on Wikimedia Commons", "Quality images"] {
            let found = try await commonsSearch(style, page, category: category)
            if !found.isEmpty { return found }
        }
        return []
    }

    private static func commonsSearch(_ style: Style, _ page: Int, category: String) async throws -> [Wallhaven.Item] {
        var components = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrnamespace", value: "6"),
            URLQueryItem(name: "gsrlimit", value: "40"),
            URLQueryItem(name: "gsroffset", value: String((page - 1) * 40)),
            URLQueryItem(name: "gsrsearch", value: "\(style.query) incategory:\"\(category)\""),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url|size|mime"),
            URLQueryItem(name: "iiurlwidth", value: "1280"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(commonsAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await Net.data(for: request, limit: 5_000_000)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SourceError.badStatus("Wikimedia Commons", http.statusCode)
        }
        let decoded = try JSONDecoder().decode(CommonsResponse.self, from: data)
        let pages = (decoded.query?.pages.values.map { $0 } ?? []).sorted { ($0.index ?? 0) < ($1.index ?? 0) }
        return pages.compactMap { page in
            guard let info = page.imageinfo?.first, info.mime == "image/jpeg",
                  info.width >= minPhotoWidth, info.height > 0, Double(info.width) / Double(info.height) >= 1.3,
                  let thumb = info.thumburl else { return nil }
            // Big originals can be tens of megabytes: ask Wikimedia for a 4K-wide copy instead.
            var path = info.url
            if info.width >= 3840, thumb.contains("/1280px-") {
                path = thumb.replacingOccurrences(of: "/1280px-", with: "/3840px-")
            }
            return Wallhaven.Item(id: "commons-\(page.pageid)", path: path, resolution: "\(info.width)x\(info.height)",
                                  favorites: 0, views: 0,
                                  thumbs: Wallhaven.Thumbs(large: thumb, small: thumb))
        }
    }
}
