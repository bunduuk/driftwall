import Foundation

/// A wallpaper style: a Wallhaven search plus how often it is used.
struct Style: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let query: String
    let categories: String   // Wallhaven bits: general, anime, people
    let weight: Int          // default share of the library
    var exclude: String?     // words to leave out of the search
    var colour: String?      // a Wallhaven colour (hex) to ask for
    var minSaves: Int?       // only pictures saved this often on Wallhaven
    var schedule: String?    // nil = always, or day, night, light, dark

    static let starters: [Style] = [
        Style(id: "geometric", name: "Geometric patterns", query: "abstract geometric", categories: "100", weight: 3),
        Style(id: "fluid", name: "Fluid abstract", query: "abstract fluid", categories: "100", weight: 3),
        Style(id: "flat", name: "Flat illustration", query: "minimal illustration", categories: "100", weight: 2),
        Style(id: "animals", name: "Animals and characters", query: "animal illustration", categories: "100", weight: 1),
    ]

    /// Ready-made ideas for the Styles page. Dismiss one and another takes its place.
    static let examples: [Style] = [
        Style(id: "example-flower-macro", name: "Dreamy flowers", query: "flower macro", categories: "100", weight: 2),
        Style(id: "example-orange-teal", name: "Orange and teal", query: "orange teal", categories: "100", weight: 2),
        Style(id: "example-pastel-gradient", name: "Pastel gradients", query: "pastel gradient", categories: "100", weight: 2),
        Style(id: "example-dark-minimal", name: "Dark and minimal", query: "dark minimal", categories: "100", weight: 2),
        Style(id: "example-paper-art", name: "Paper art", query: "paper art", categories: "100", weight: 2),
        Style(id: "example-nebula", name: "Space and nebula", query: "nebula", categories: "100", weight: 2),
        Style(id: "example-aurora-borealis", name: "Northern lights", query: "aurora borealis", categories: "100", weight: 2),
        Style(id: "example-misty-forest", name: "Misty forest", query: "misty forest", categories: "100", weight: 2),
        Style(id: "example-mountain-lake", name: "Mountain lake", query: "mountain lake", categories: "100", weight: 2),
        Style(id: "example-ocean-waves", name: "Ocean waves", query: "ocean waves", categories: "100", weight: 2),
        Style(id: "example-desert-dunes", name: "Desert dunes", query: "desert dunes", categories: "100", weight: 2),
        Style(id: "example-city-night", name: "City at night", query: "city night", categories: "100", weight: 2),
        Style(id: "example-neon-synthwave", name: "Neon synthwave", query: "neon synthwave", categories: "100", weight: 2),
        Style(id: "example-low-poly", name: "Low poly", query: "low poly", categories: "100", weight: 2),
        Style(id: "example-geometric-pattern", name: "Geometric pattern", query: "geometric pattern", categories: "100", weight: 2),
        Style(id: "example-japanese-art", name: "Japanese art", query: "japanese art", categories: "100", weight: 2),
        Style(id: "example-watercolor-abstract", name: "Watercolour abstract", query: "watercolor abstract", categories: "100", weight: 2),
        Style(id: "example-marble-texture", name: "Marble texture", query: "marble texture", categories: "100", weight: 2),
        Style(id: "example-fractal", name: "Fractal art", query: "fractal", categories: "100", weight: 2),
        Style(id: "example-cherry-blossom", name: "Cherry blossom", query: "cherry blossom", categories: "100", weight: 2),
        Style(id: "example-golden-hour", name: "Golden hour", query: "golden hour", categories: "100", weight: 2),
        Style(id: "example-foggy-mountains", name: "Foggy mountains", query: "foggy mountains", categories: "100", weight: 2),
        Style(id: "example-tropical-leaves", name: "Tropical leaves", query: "tropical leaves", categories: "100", weight: 2),
        Style(id: "example-starry-sky", name: "Starry sky", query: "starry sky", categories: "100", weight: 2),
        Style(id: "example-retro-sunset", name: "Retro sunset", query: "retro sunset", categories: "100", weight: 2),
        Style(id: "example-vaporwave", name: "Vaporwave", query: "vaporwave", categories: "100", weight: 2),
        Style(id: "example-minimal-landscape", name: "Minimal landscape", query: "minimal landscape", categories: "100", weight: 2),
        Style(id: "example-liquid-gradient", name: "Liquid gradient", query: "liquid gradient", categories: "100", weight: 2),
        Style(id: "example-glass-abstract", name: "Glass abstract", query: "glass abstract", categories: "100", weight: 2),
        Style(id: "example-autumn-forest", name: "Autumn forest", query: "autumn forest", categories: "100", weight: 2),
        Style(id: "example-snow-mountains", name: "Snowy peaks", query: "snow mountains", categories: "100", weight: 2),
        Style(id: "example-cyberpunk-city", name: "Cyberpunk city", query: "cyberpunk city", categories: "100", weight: 2),
        Style(id: "example-origami", name: "Origami", query: "origami", categories: "100", weight: 2),
        Style(id: "example-moody-ocean", name: "Moody ocean", query: "moody ocean", categories: "100", weight: 2),
    ]

    var isCustom: Bool { id.hasPrefix("custom-") }

    /// "paper art" -> "Paper Art", "Animals and characters" -> "Animals And Characters"
    var displayName: String { name.titleCased }
}

/// How you treat the pictures of one style: what you keep (heart) and what you remove.
struct StyleStat: Codable {
    var kept = 0
    var skipped = 0
}

/// Your own settings for one style. Built-in styles cannot be edited, so every style keeps its tweaks here.
struct StyleTweak: Codable {
    var exclude: String?
    var colour: String?
    var minSaves: Int?
    var schedule: String?

    var isEmpty: Bool { (exclude ?? "").isEmpty && colour == nil && minSaves == nil && schedule == nil }
}

/// One line in the Recent changes strip.
struct StyleChange: Codable, Identifiable {
    let id: String
    let date: Date
    let text: String
    let kind: String            // added, removed or swapped
    var removed: Style?         // what to bring back when you undo
    var addedID: String?        // what to take out when you undo
}

/// A named group of wallpapers you put together.
struct WallCollection: Codable, Identifiable, Hashable {
    let id: String
    var name: String
}

/// A note that you shared a wallpaper. The picture itself leaves the shared folder once everyone has it.
struct ShareRecord: Codable, Identifiable {
    let id: String          // the share's id
    let entryID: String     // the library picture it came from
    let sentAt: Date
    var deliveredAt: Date?
}

private enum LegacyKeys: String, CodingKey {
    case pexelsKey, unsplashKey, openaiKey
}

struct AppSettings: Codable {
    var intervalMinutes = 60
    var changeOnPlugIn = true
    var changeOnUnplug = false
    var storageLimitGB = 5.0
    var enabledStyles: [String] = Style.starters.map { $0.id }
    var weights: [String: Int] = [:]
    var paused = false
    var refillPaused = false
    var targetUnseen = 12        // how many unseen wallpapers the app tries to keep
    var minUnseen = 8            // refill starts when unseen drops below this
    var upscaleModel = "upscayl-standard-4x"
    var minFavorites = 150       // only wallpapers at least this many people saved on Wallhaven
    var customStyles: [Style] = []
    var deviceName = Host.current().localizedName ?? "My Mac"
    var deviceID = UUID().uuidString
    var householdFolder: String?
    var shareNotifications = true
    var disabledDisplays: [String] = []
    var independentDisplays = false
    var handledShares: [String] = []
    var dailyArt = false
    var learnFromLikes = true
    var styleBias: [String: Double] = [:]
    var changeOnWake = false
    var shortcutsEnabled = true
    var nextKey = "N"
    var likeKey = "L"
    var autoCheckUpdates = true
    var upscaleImports = true
    var onboarded = false
    var colorBias: [String: Double] = [:]
    var lastArtDay = ""
    var enabledSources: [String] = ["wallhaven"]
    // Keys live in the Keychain (see Secrets), so they are never written to the settings file.
    var pexelsKey: String { get { Secrets.shared.value("pexels") } set { Secrets.shared.set(newValue, for: "pexels") } }
    var unsplashKey: String { get { Secrets.shared.value("unsplash") } set { Secrets.shared.set(newValue, for: "unsplash") } }
    var openaiKey: String { get { Secrets.shared.value("openai") } set { Secrets.shared.set(newValue, for: "openai") } }
    var falKey: String { get { Secrets.shared.value("fal") } set { Secrets.shared.set(newValue, for: "fal") } }
    var cloudflareKey: String { get { Secrets.shared.value("cloudflare") } set { Secrets.shared.set(newValue, for: "cloudflare") } }
    var siliconflowKey: String { get { Secrets.shared.value("siliconflow") } set { Secrets.shared.set(newValue, for: "siliconflow") } }
    var cloudflareAccount = ""
    var openaiModel = "gpt-image-1"
    var aiMonth = ""
    var aiMonthCount = 0
    var appleAI = false                       // show Apple Image Playground on the Create page
    var myPrompts: [String] = []              // your own prompt ideas
    var aiMonthlyCap = 30                    // pictures a month on a paid engine, as a spending guard
    var aiEngine = "pollinations"
    var aiDaily = false
    var aiPerDay = 2
    var aiDay = ""
    var aiDayCount = 0
    var aiKept = 0                           // AI wallpapers you chose to keep; unlocks adding them automatically
    var aiAuto = false
    var localSharing = false                 // find and send to paired Macs on this network
    var pairedDevices: [PairedDevice] = []
    var hiddenItems: [String] = []     // previews you removed from a style
    var dismissedIdeas: [String] = []  // ideas you said no to
    var wordBias: [String: Double] = [:]   // search words you tend to like (+) or not (-)
    var removedStyles: [String] = []   // built-in styles you deleted
    var shareLog: [ShareRecord] = []   // what you shared, kept after it leaves the folder
    var notifiedShares: [String] = []  // shares already announced, so a restart never repeats them
    var styleOrder: [String] = []      // the order you arranged your styles in
    var pinnedStyles: [String] = []    // styles kept at the top
    var styleStats: [String: StyleStat] = [:]
    var autoTune = true                // let hearts and removals nudge how often each style appears
    var autoSwapDry = true             // replace a style that has run out of new wallpapers
    var styleTweaks: [String: StyleTweak] = [:]
    var styleLog: [StyleChange] = []
    var tagBias: [String: Double] = [:]    // Wallhaven tags on pictures you kept
    var autoAddShared = false          // add wallpapers your household shares without asking
    var collections: [WallCollection] = []
    var playCollection: String?        // only change to wallpapers in this collection
    var matchMode = "off"              // off, appearance (Light/Dark mode) or time (day and night)
    var aiEnlarge = false              // enlarge pictures with the downloaded AI model
    var enlargeModel = "fast"          // which model: fast or best
    var enlargeSharpen = "off"         // extra sharpening after enlarging: off, light, medium, strong

    init() {}

    /// Missing keys keep their defaults, so new settings never wipe saved ones.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? intervalMinutes
        changeOnPlugIn = try c.decodeIfPresent(Bool.self, forKey: .changeOnPlugIn) ?? changeOnPlugIn
        changeOnUnplug = try c.decodeIfPresent(Bool.self, forKey: .changeOnUnplug) ?? changeOnUnplug
        storageLimitGB = try c.decodeIfPresent(Double.self, forKey: .storageLimitGB) ?? storageLimitGB
        enabledStyles = try c.decodeIfPresent([String].self, forKey: .enabledStyles) ?? enabledStyles
        weights = try c.decodeIfPresent([String: Int].self, forKey: .weights) ?? weights
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? paused
        refillPaused = try c.decodeIfPresent(Bool.self, forKey: .refillPaused) ?? refillPaused
        targetUnseen = try c.decodeIfPresent(Int.self, forKey: .targetUnseen) ?? targetUnseen
        minUnseen = try c.decodeIfPresent(Int.self, forKey: .minUnseen) ?? minUnseen
        upscaleModel = try c.decodeIfPresent(String.self, forKey: .upscaleModel) ?? upscaleModel
        minFavorites = try c.decodeIfPresent(Int.self, forKey: .minFavorites) ?? minFavorites
        customStyles = try c.decodeIfPresent([Style].self, forKey: .customStyles) ?? customStyles
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? deviceName
        deviceID = try c.decodeIfPresent(String.self, forKey: .deviceID) ?? deviceID
        householdFolder = try c.decodeIfPresent(String.self, forKey: .householdFolder)
        shareNotifications = try c.decodeIfPresent(Bool.self, forKey: .shareNotifications) ?? shareNotifications
        disabledDisplays = try c.decodeIfPresent([String].self, forKey: .disabledDisplays) ?? disabledDisplays
        independentDisplays = try c.decodeIfPresent(Bool.self, forKey: .independentDisplays) ?? independentDisplays
        handledShares = try c.decodeIfPresent([String].self, forKey: .handledShares) ?? handledShares
        dailyArt = try c.decodeIfPresent(Bool.self, forKey: .dailyArt) ?? dailyArt
        learnFromLikes = try c.decodeIfPresent(Bool.self, forKey: .learnFromLikes) ?? learnFromLikes
        styleBias = try c.decodeIfPresent([String: Double].self, forKey: .styleBias) ?? styleBias
        changeOnWake = try c.decodeIfPresent(Bool.self, forKey: .changeOnWake) ?? changeOnWake
        shortcutsEnabled = try c.decodeIfPresent(Bool.self, forKey: .shortcutsEnabled) ?? shortcutsEnabled
        nextKey = try c.decodeIfPresent(String.self, forKey: .nextKey) ?? nextKey
        likeKey = try c.decodeIfPresent(String.self, forKey: .likeKey) ?? likeKey
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? autoCheckUpdates
        upscaleImports = try c.decodeIfPresent(Bool.self, forKey: .upscaleImports) ?? upscaleImports
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? onboarded
        colorBias = try c.decodeIfPresent([String: Double].self, forKey: .colorBias) ?? colorBias
        lastArtDay = try c.decodeIfPresent(String.self, forKey: .lastArtDay) ?? lastArtDay
        enabledSources = try c.decodeIfPresent([String].self, forKey: .enabledSources) ?? enabledSources
        // Older versions kept keys in the settings file: move them to the Keychain.
        if let old = try? decoder.container(keyedBy: LegacyKeys.self) {
            for (key, name) in [(LegacyKeys.pexelsKey, "pexels"), (.unsplashKey, "unsplash"), (.openaiKey, "openai")] {
                if let value = try? old.decodeIfPresent(String.self, forKey: key), !value.isEmpty {
                    Secrets.shared.migrate(name, value)
                }
            }
        }
        cloudflareAccount = try c.decodeIfPresent(String.self, forKey: .cloudflareAccount) ?? cloudflareAccount
        openaiModel = try c.decodeIfPresent(String.self, forKey: .openaiModel) ?? openaiModel
        aiMonth = try c.decodeIfPresent(String.self, forKey: .aiMonth) ?? aiMonth
        aiMonthCount = try c.decodeIfPresent(Int.self, forKey: .aiMonthCount) ?? aiMonthCount
        appleAI = try c.decodeIfPresent(Bool.self, forKey: .appleAI) ?? appleAI
        myPrompts = try c.decodeIfPresent([String].self, forKey: .myPrompts) ?? myPrompts
        aiMonthlyCap = try c.decodeIfPresent(Int.self, forKey: .aiMonthlyCap) ?? aiMonthlyCap
        aiEngine = try c.decodeIfPresent(String.self, forKey: .aiEngine) ?? aiEngine
        aiDaily = try c.decodeIfPresent(Bool.self, forKey: .aiDaily) ?? aiDaily
        aiPerDay = try c.decodeIfPresent(Int.self, forKey: .aiPerDay) ?? aiPerDay
        aiDay = try c.decodeIfPresent(String.self, forKey: .aiDay) ?? aiDay
        aiDayCount = try c.decodeIfPresent(Int.self, forKey: .aiDayCount) ?? aiDayCount
        aiKept = try c.decodeIfPresent(Int.self, forKey: .aiKept) ?? aiKept
        aiAuto = try c.decodeIfPresent(Bool.self, forKey: .aiAuto) ?? aiAuto
        localSharing = try c.decodeIfPresent(Bool.self, forKey: .localSharing) ?? localSharing
        pairedDevices = try c.decodeIfPresent([PairedDevice].self, forKey: .pairedDevices) ?? pairedDevices
        hiddenItems = try c.decodeIfPresent([String].self, forKey: .hiddenItems) ?? hiddenItems
        wordBias = try c.decodeIfPresent([String: Double].self, forKey: .wordBias) ?? wordBias
        dismissedIdeas = try c.decodeIfPresent([String].self, forKey: .dismissedIdeas) ?? dismissedIdeas
        notifiedShares = try c.decodeIfPresent([String].self, forKey: .notifiedShares) ?? notifiedShares
        removedStyles = try c.decodeIfPresent([String].self, forKey: .removedStyles) ?? removedStyles
        shareLog = try c.decodeIfPresent([ShareRecord].self, forKey: .shareLog) ?? shareLog
        styleOrder = try c.decodeIfPresent([String].self, forKey: .styleOrder) ?? styleOrder
        pinnedStyles = try c.decodeIfPresent([String].self, forKey: .pinnedStyles) ?? pinnedStyles
        styleStats = try c.decodeIfPresent([String: StyleStat].self, forKey: .styleStats) ?? styleStats
        autoTune = try c.decodeIfPresent(Bool.self, forKey: .autoTune) ?? autoTune
        autoSwapDry = try c.decodeIfPresent(Bool.self, forKey: .autoSwapDry) ?? autoSwapDry
        styleTweaks = try c.decodeIfPresent([String: StyleTweak].self, forKey: .styleTweaks) ?? styleTweaks
        styleLog = try c.decodeIfPresent([StyleChange].self, forKey: .styleLog) ?? styleLog
        tagBias = try c.decodeIfPresent([String: Double].self, forKey: .tagBias) ?? tagBias
        autoAddShared = try c.decodeIfPresent(Bool.self, forKey: .autoAddShared) ?? autoAddShared
        collections = try c.decodeIfPresent([WallCollection].self, forKey: .collections) ?? collections
        playCollection = try c.decodeIfPresent(String.self, forKey: .playCollection)
        matchMode = try c.decodeIfPresent(String.self, forKey: .matchMode) ?? matchMode
        aiEnlarge = try c.decodeIfPresent(Bool.self, forKey: .aiEnlarge) ?? aiEnlarge
        enlargeModel = try c.decodeIfPresent(String.self, forKey: .enlargeModel) ?? enlargeModel
        enlargeSharpen = try c.decodeIfPresent(String.self, forKey: .enlargeSharpen) ?? enlargeSharpen
    }
}

struct LibraryEntry: Codable, Identifiable {
    let id: String               // Wallhaven id
    var file: String             // file name inside the images folder
    let styleID: String
    let sourceURL: String
    var width: Int
    var height: Int
    var bytes: Int64
    var timesShown: Int
    var disliked: Bool
    let addedAt: Date
    var liked: Bool?             // kept forever: never removed by storage clean-ups
    var credit: String?          // photographer, shown for sources that ask for it
    var creditURL: String?
    var tone: String?            // main colour (a Wallhaven hex), worked out on this Mac
    var luma: Double?            // 0 is very dark, 1 is very bright
    var tags: [String]?          // Wallhaven tags, looked up once for pictures you heart
    var collections: [String]?   // ids of the collections it is in

    /// A photo or piece of art you added or made yourself.
    var isMine: Bool { styleID == "mine" || styleID == "made" }
}

enum Store {
    /// True when this run moved the library across from the folder the app used before its rename.
    private(set) static var movedFromOldName = false

    static let root: URL = {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Nivra")
        let old = base.appendingPathComponent(Migration.oldName)
        if !fm.fileExists(atPath: dir.path), fm.fileExists(atPath: old.path), (try? fm.moveItem(at: old, to: dir)) != nil {
            Store.movedFromOldName = true
        }
        try? fm.createDirectory(at: dir.appendingPathComponent("images"), withIntermediateDirectories: true)
        return dir
    }()

    static var images: URL { root.appendingPathComponent("images") }

    /// Reads a saved file. If it cannot be read, a copy is kept (name.broken) before anything
    /// can overwrite it, so one bad entry never wipes out the whole library.
    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        let url = root.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch {
            let backup = root.appendingPathComponent(name + ".broken")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: url, to: backup)
            return nil
        }
    }

    private static let writer = DispatchQueue(label: "nivra.store", qos: .utility)
    private static var pending: [String: () -> Data?] = [:]
    private static var scheduled = Set<String>()
    private static let lock = NSLock()

    /// Saves soon, not now: a burst of changes (typing in a field, ticking through options)
    /// becomes one write on a background queue.
    static func save<T: Encodable>(_ value: T, to name: String) {
        // Only the latest value is kept, and it is turned into JSON later, off the main thread.
        let make: () -> Data? = {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            return try? encoder.encode(value)
        }
        lock.lock()
        pending[name] = make
        let alreadyScheduled = scheduled.contains(name)
        scheduled.insert(name)
        lock.unlock()
        if alreadyScheduled { return }
        writer.asyncAfter(deadline: .now() + 0.4) { flush(name) }
    }

    private static func flush(_ name: String) {
        lock.lock()
        let make = pending.removeValue(forKey: name)
        scheduled.remove(name)
        lock.unlock()
        guard let data = make?() else { return }
        try? data.write(to: root.appendingPathComponent(name), options: .atomic)
    }

    /// Writes everything waiting. Called when the app quits.
    static func flushAll() {
        lock.lock()
        let names = Array(pending.keys)
        lock.unlock()
        writer.sync { for name in names { flush(name) } }
    }
}

extension String {
    /// Capital letter on each main word. Small words stay lowercase: "Animals and Characters".
    var titleCased: String {
        let small: Set<String> = ["and", "or", "of", "the", "a", "an", "in", "on", "to", "for", "with", "at", "by"]
        return split(separator: " ", omittingEmptySubsequences: true).enumerated().map { index, word in
            if index > 0 && small.contains(word.lowercased()) { return word.lowercased() }
            return word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }
}
