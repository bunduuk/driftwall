import Foundation
import CryptoKit

/// One network session for every download. HTTPS only, no cookies, no disk cache, sensible timeouts,
/// and a size cap so a bad server can never fill memory.
enum Net {
    enum NetError: LocalizedError {
        case unsafe, tooLarge
        var errorDescription: String? {
            switch self {
            case .unsafe: return "Blocked a download that was not over a secure connection"
            case .tooLarge: return "The download was larger than Driftwall allows"
            }
        }
    }

    /// The largest single download accepted (a big 4K or 5K picture is 5 to 30 MB).
    static let maxDownload = 60_000_000

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        config.httpMaximumConnectionsPerHost = 4
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(configuration: config)
    }()

    static func isSafe(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// Fetches over HTTPS and refuses anything larger than `limit`.
    static func data(for request: URLRequest, limit: Int = maxDownload) async throws -> (Data, URLResponse) {
        guard isSafe(request.url) else { throw NetError.unsafe }
        let (data, response) = try await session.data(for: request)
        if response.expectedContentLength > Int64(limit) || data.count > limit { throw NetError.tooLarge }
        return (data, response)
    }

    /// A short, fixed-length file name for any address.
    static func fileName(for address: String, ext: String = "img") -> String {
        let digest = SHA256.hash(data: Data(address.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined() + "." + ext
    }

    /// True for a plain file name: no folders, no hidden files, nothing that climbs out of a folder.
    static func isPlainName(_ name: String, max: Int = 120) -> Bool {
        guard !name.isEmpty, name.count <= max, !name.hasPrefix("."), name != ".." else { return false }
        return !name.contains("/") && !name.contains("\\") && !name.contains(":") && !name.contains("\0")
    }

    /// Letters, digits, dash and underscore only. For ids that end up in file names.
    static func isPlainID(_ id: String, max: Int = 80) -> Bool {
        guard !id.isEmpty, id.count <= max else { return false }
        return id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-" || $0 == "_" }
    }

    static let pictureExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "gif", "bmp"]

    /// A picture extension we know, or jpg.
    static func safeExtension(_ ext: String) -> String {
        let lower = ext.lowercased()
        return pictureExtensions.contains(lower) ? lower : "jpg"
    }
}
