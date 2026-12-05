import Foundation

/// Wallhaven public API: finds safe-for-work wallpapers, best-loved first.
enum Wallhaven {
    struct Response: Decodable { let data: [Item] }

    struct Item: Decodable, Identifiable {
        let id: String
        let path: String         // full-size image URL
        let resolution: String
        let favorites: Int
        let views: Int
        let thumbs: Thumbs
        var credit: String? = nil        // photographer, when the source asks for it
        var creditURL: String? = nil
    }

    struct Thumbs: Decodable {
        let large: String
        let small: String
    }

    enum WallhavenError: LocalizedError {
        case badStatus(Int)
        case noNewResults
        case badImage

        var errorDescription: String? {
            switch self {
            case .badStatus(429): return "Wallhaven says too many requests, waiting before retrying"
            case .badStatus(let code): return "Wallhaven answered with error \(code)"
            case .noNewResults: return "No new wallpapers matched the quality setting"
            case .badImage: return "Bad image link"
            }
        }
    }

    /// One way of asking. If a style finds nothing the first way, the next ways are tried.
    private struct Attempt {
        let sorting: String
        let range: String?
        let minResolution: String
    }

    /// Switched by the "Upscale smaller wallpapers" setting. When on, pictures a little under 4K are
    /// accepted and made 4K afterwards; when off, only real 4K is used.
    final class Flag: @unchecked Sendable { var value = true }
    static let allowSmaller = Flag()
    /// On while the AI enlarger is in use: it copes well with smaller pictures, so photo sources accept 1080p.
    static let aiEnlarge: Flag = {
        let flag = Flag()
        flag.value = false
        return flag
    }()

    private static var attempts: [Attempt] {
        var list = [
            Attempt(sorting: "toplist", range: "1y", minResolution: "3840x2160"),
            Attempt(sorting: "favorites", range: nil, minResolution: "3840x2160"),
        ]
        if allowSmaller.value {
            list.append(Attempt(sorting: "favorites", range: nil, minResolution: "2560x1440"))   // upscaled to 4K later
            list.append(Attempt(sorting: "favorites", range: nil, minResolution: "1920x1080"))   // last resort, doubled
        }
        return list
    }

    /// Previews only need to look good on screen, so they may fall back to smaller pictures
    /// when a style has no 4K results.
    private static let lenientAttempts = [
        Attempt(sorting: "favorites", range: nil, minResolution: "1920x1080"),
        Attempt(sorting: "relevance", range: nil, minResolution: "1920x1080"),
    ]

    private static func combos(for style: Style, lenient: Bool) -> [(query: String, attempt: Attempt)] {
        var queries = [style.query]
        let words = style.query.split(separator: " ")
        if words.count > 2 { queries.append(words.prefix(2).joined(separator: " ")) }
        // A narrow search can come back empty: the most specific word on its own still finds something.
        if words.count > 1, let last = words.last { queries.append(String(last)) }
        let tries = lenient ? attempts + lenientAttempts : attempts
        return queries.flatMap { q in tries.map { (query: q, attempt: $0) } }
    }

    /// Keeps requests under Wallhaven's limit (45 a minute): one at a time with a short gap,
    /// results remembered for ten minutes, and the way that worked remembered per style.
    private actor Gate {
        private var last = Date.distantPast
        private var cache: [String: (Date, [Item])] = [:]
        private var plan: [String: Int] = [:]

        func cached(_ key: String) -> [Item]? {
            guard let (when, items) = cache[key], Date().timeIntervalSince(when) < 600 else { return nil }
            return items
        }
        func store(_ key: String, _ items: [Item]) { cache[key] = (Date(), items) }
        func plan(for key: String) -> Int? { plan[key] }
        func setPlan(_ key: String, _ index: Int) { plan[key] = index }

        func wait() async {
            let gap = 1.4 - Date().timeIntervalSince(last)
            if gap > 0 { try? await Task.sleep(nanoseconds: UInt64(gap * 1_000_000_000)) }
            last = Date()
        }
    }
    private static let gate = Gate()

    static func search(style: Style, page: Int = 1, colors: String? = nil, lenient: Bool = false) async throws -> [Item] {
        let options = combos(for: style, lenient: lenient)
        let planKey = style.query + "|" + style.categories + "|" + (colors ?? style.colour ?? "") + "|" + (style.exclude ?? "") + (lenient ? "|lenient" : "")
        if page > 1, let index = await gate.plan(for: planKey), index < options.count {
            return try await request(options[index].query, options[index].attempt, style, page, colors)
        }
        for (index, option) in options.enumerated() {
            let items = try await request(option.query, option.attempt, style, page, colors)
            if !items.isEmpty {
                if page == 1 { await gate.setPlan(planKey, index) }
                return items
            }
        }
        return []
    }

    /// Words you asked to leave out, written the way Wallhaven expects ("-people").
    private static func exclusions(of style: Style) -> [String] {
        (style.exclude ?? "").lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(6).map { "-" + $0 }
    }

    /// Wallpapers Wallhaven considers similar to one you liked.
    static func similar(to id: String) async throws -> [Item] {
        let style = Style(id: "similar", name: "Similar", query: "like:\(id)", categories: "100", weight: 1)
        return try await request(style.query, attempts[min(2, attempts.count - 1)], style, 1)
    }

    private static func request(_ query: String, _ attempt: Attempt, _ style: Style, _ page: Int, _ colors: String? = nil) async throws -> [Item] {
        var components = URLComponents(string: "https://wallhaven.cc/api/v1/search")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "q", value: ([query] + exclusions(of: style)).joined(separator: " ")),
            URLQueryItem(name: "categories", value: style.categories),
            URLQueryItem(name: "purity", value: "100"),            // safe for work only
            URLQueryItem(name: "atleast", value: attempt.minResolution),
            URLQueryItem(name: "ratios", value: "16x9,16x10"),
            URLQueryItem(name: "sorting", value: attempt.sorting),
            URLQueryItem(name: "page", value: String(page)),
        ]
        if let range = attempt.range { items.append(URLQueryItem(name: "topRange", value: range)) }
        if let colour = colors ?? style.colour { items.append(URLQueryItem(name: "colors", value: colour)) }
        components.queryItems = items

        guard let searchURL = components.url else { return [] }
        let key = searchURL.absoluteString
        if let hit = await gate.cached(key) { return hit }

        var tries = 0
        while true {
            await gate.wait()
            var request = URLRequest(url: searchURL)
            request.setValue("Nivra/0.1", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await Net.data(for: request, limit: 5_000_000)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            if code == 429 && tries < 2 {
                tries += 1
                try await Task.sleep(nanoseconds: 20_000_000_000)
                continue
            }
            if code != 200 { throw WallhavenError.badStatus(code) }
            let found = try JSONDecoder().decode(Response.self, from: data).data.sorted { $0.favorites > $1.favorites }
            await gate.store(key, found)
            return found
        }
    }

    static func download(_ path: String) async throws -> Data {
        guard let url = URL(string: path), Net.isSafe(url) else { throw WallhavenError.badImage }
        // Already fetched for a preview: no need to download it again.
        if let cached = try? Data(contentsOf: RemoteImageStore.file(for: path)), !cached.isEmpty { return cached }
        var request = URLRequest(url: url)
        request.setValue(url.host?.contains("wikimedia") == true ? "Nivra/0.1 (https://github.com/bunduuk/nivra)" : "Nivra/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await Net.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw WallhavenError.badStatus(http.statusCode)
        }
        return data
    }
}


extension Wallhaven {
    private struct TagsResponse: Decodable {
        struct Inner: Decodable {
            struct Tag: Decodable { let name: String }
            let tags: [Tag]?
        }
        let data: Inner
    }

    /// The tags people gave one wallpaper. Empty if Wallhaven cannot be reached, so callers can simply carry on.
    static func tags(of id: String) async -> [String] {
        guard Net.isPlainID(id), let url = URL(string: "https://wallhaven.cc/api/v1/w/\(id)") else { return [] }
        await gate.wait()
        var request = URLRequest(url: url)
        request.setValue("Nivra/0.1", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await Net.data(for: request, limit: 1_000_000),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(TagsResponse.self, from: data) else { return [] }
        return (decoded.data.tags ?? []).map { $0.name }
    }
}
