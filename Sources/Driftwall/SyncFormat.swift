import Foundation

// The files the Mac and the iPhone app share in iCloud Drive, in a folder called "Driftwall Sync".
// This file is used by both apps, so keep it to Foundation only.
//
//   Driftwall Sync/index.json    the pictures ready for the phone (written by the Mac)
//   Driftwall Sync/now.json      the wallpaper on screen, and which device chose it (written by both)
//   Driftwall Sync/phone/*.jpg   each picture cut to an iPhone screen (written by the Mac)

enum SyncFormat {
    static let folderName = "Driftwall Sync"
    static let pictureFolder = "phone"
    static let indexFile = "index.json"
    static let nowFile = "now.json"

    /// The largest iPhone screen. Smaller phones scale it down.
    static let phoneWidth = 1320
    static let phoneHeight = 2868

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// A safe file name for a picture id.
    static func fileName(for id: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cleaned = String(id.map { allowed.contains($0) ? $0 : "_" }.prefix(80))
        return (cleaned.isEmpty ? "picture" : cleaned) + ".jpg"
    }
}

struct PhonePicture: Codable, Identifiable, Hashable {
    let id: String
    let file: String
    let addedAt: Date
    var liked: Bool
}

struct PhoneIndex: Codable {
    var updatedAt: Date
    var pictures: [PhonePicture]
}

struct NowShowing: Codable, Equatable {
    var id: String
    var changedAt: Date
    /// "mac" or "phone"
    var by: String
}
