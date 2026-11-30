import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO

// MARK: - Engines

/// Where AI wallpapers are made. You can switch any time in Create.
enum AIEngine: String, CaseIterable, Identifiable {
    case pollinations, local, cloudflare, siliconflow, fal, openai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pollinations: return "Free"
        case .local: return "On this Mac"
        case .cloudflare: return "Cloudflare"
        case .siliconflow: return "SiliconFlow"
        case .fal: return "fal.ai"
        case .openai: return "OpenAI"
        }
    }

    var detail: String {
        switch self {
        case .pollinations: return "Free, no account. Small pictures enlarged to 4K, so a little soft. About one a minute."
        case .local: return "Made on this Mac with SD-Turbo. Free and private, nothing is sent anywhere. Needs a one-off 2.5 GB download. About half a minute each."
        case .cloudflare: return "FLUX.1 schnell. Free, about 100 a day, no card. Needs a free Cloudflare account and token."
        case .siliconflow: return "FLUX.1 schnell. About a tenth of a penny each, with free credit on sign-up. True 16:9."
        case .fal: return "FLUX on fal.ai. Pay as you go, a fraction of a penny each. Much sharper than the free one."
        case .openai: return "OpenAI image model. Pay per picture, so billing must be on. Good quality."
        }
    }

    var needsKey: Bool { self != .pollinations && self != .local }
    var needsAccount: Bool { self == .cloudflare }

    var keyPage: String {
        switch self {
        case .cloudflare: return "https://dash.cloudflare.com/?to=/:account/ai/workers-ai"
        case .siliconflow: return "https://cloud.siliconflow.com/account/ak"
        case .fal: return "https://fal.ai/dashboard/keys"
        case .openai: return "https://platform.openai.com/api-keys"
        case .pollinations, .local: return ""
        }
    }

    var termsPage: String {
        switch self {
        case .pollinations: return "https://pollinations.ai"
        case .local: return "https://huggingface.co/stabilityai/sd-turbo"
        case .cloudflare: return "https://www.cloudflare.com/service-specific-terms-application-services/"
        case .siliconflow: return "https://www.siliconflow.com/terms-of-service"
        case .fal: return "https://fal.ai/terms"
        case .openai: return "https://openai.com/policies/"
        }
    }

    /// Paid engines get a monthly limit, so a switched-on daily run can never run up a surprise bill.
    var isPaid: Bool { self == .fal || self == .openai || self == .siliconflow }

    /// Seconds to leave between pictures when making several, so a service is never hammered.
    var gap: UInt64 { self == .pollinations ? 50 : (self == .local ? 15 : 5) }

    /// What to do to get going, one short step each.
    var steps: [String] {
        switch self {
        case .cloudflare:
            return ["Press Get a key. It opens Workers AI in your Cloudflare account (sign up first if you need to).",
                    "Click REST API, top right.",
                    "Under Get Account ID, press copy and paste it into the Account ID box.",
                    "Press Create a Workers AI API Token, then Create API Token, then Copy API Token. Cloudflare shows it once, so paste it into the key box straight away."]
        case .siliconflow:
            return ["Make an account on the international site, siliconflow.com.",
                    "Press Get a key and create an API key.",
                    "Paste it into the key box."]
        case .fal:
            return ["Make an account on fal.ai and add a little credit.",
                    "Press Get a key and create a key.",
                    "Paste it into the key box."]
        case .openai:
            return ["Press Get a key and create a key in your OpenAI account.",
                    "Make sure billing is on. OpenAI may ask you to verify your organisation first.",
                    "Paste it into the key box."]
        case .pollinations, .local: return []
        }
    }
}

struct GeneratedItem: Codable, Identifiable, Hashable {
    let id: String
    let file: String
    let prompt: String
    let engine: String
    let createdAt: Date
}

/// Everything a provider might need to sign in.
struct AICredentials {
    var openAI = ""
    var openAIModel = "gpt-image-1"
    var fal = ""
    var cloudflareToken = ""
    var cloudflareAccount = ""
    var siliconflow = ""
}

enum AIError: LocalizedError {
    case needsKey(String)
    case busy
    case refused(String, Int, String)
    case notAnImage

    var errorDescription: String? {
        switch self {
        case .needsKey(let name): return "\(name) needs a key. Paste it above."
        case .busy: return "The service is busy or you have reached its limit. Try again in a minute."
        case .refused(let name, let code, let note):
            return "\(name) answered with error \(code)\(note.isEmpty ? "" : ": \(note)")"
        case .notAnImage: return "The service did not send back a picture."
        }
    }
}

/// Asks an engine for one picture and hands back its bytes.
enum AIProvider {
    private static var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }()

    static func image(_ engine: AIEngine, prompt: String, credentials: AICredentials) async throws -> Data {
        let data: Data
        switch engine {
        case .pollinations: data = try await pollinations(prompt)
        case .local: data = try await LocalPainter.shared.image(prompt: prompt)
        case .cloudflare: data = try await cloudflare(prompt, token: credentials.cloudflareToken, account: credentials.cloudflareAccount)
        case .siliconflow: data = try await siliconflow(prompt, key: credentials.siliconflow)
        case .fal: data = try await fal(prompt, key: credentials.fal)
        case .openai: data = try await openAI(prompt, key: credentials.openAI, model: credentials.openAIModel)
        }
        guard CGImageSourceCreateWithData(data as CFData, nil) != nil else { throw AIError.notAnImage }
        return data
    }

    private static func check(_ response: URLResponse, _ data: Data, name: String) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode != 200 else { return }
        if http.statusCode == 402 || http.statusCode == 429 { throw AIError.busy }
        let note = String(data: data.prefix(160), encoding: .utf8)?
            .replacingOccurrences(of: "\n", with: " ") ?? ""
        throw AIError.refused(name, http.statusCode, note)
    }

    private static func pollinations(_ prompt: String) async throws -> Data {
        let encoded = prompt.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "abstract"
        // The free service allows pictures up to about 768 x 768 in area: 1024 x 576 is the widest 16:9.
        let url = URL(string: "https://image.pollinations.ai/prompt/\(encoded)?width=1024&height=576&model=flux&nologo=true&safe=true&seed=\(Int.random(in: 1...9_999_999))")!
        var request = URLRequest(url: url)
        request.setValue("Driftwall/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try check(response, data, name: "Pollinations")
        return data
    }

    /// FLUX.1 schnell on Cloudflare Workers AI. The answer holds the picture as base64 text.
    private static func cloudflare(_ prompt: String, token: String, account: String) async throws -> Data {
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !id.isEmpty else { throw AIError.needsKey("Cloudflare") }
        // An Account ID is plain hex. Anything else would change where the request goes.
        guard id.count <= 64, id.allSatisfy({ $0.isHexDigit }) else { throw AIError.refused("Cloudflare", 0, "The Account ID should be letters and numbers only") }
        var request = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/accounts/\(id)/ai/run/@cf/black-forest-labs/flux-1-schnell")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["prompt": String(prompt.prefix(2000)), "steps": 6]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        try check(response, data, name: "Cloudflare")
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let text = result["image"] as? String,
              let picture = Data(base64Encoded: text) else { throw AIError.notAnImage }
        return picture
    }

    /// FLUX.1 schnell on SiliconFlow. The answer links to the picture, which is only kept for an hour, so it is fetched at once.
    private static func siliconflow(_ prompt: String, key: String) async throws -> Data {
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AIError.needsKey("SiliconFlow") }
        var request = URLRequest(url: URL(string: "https://api.siliconflow.com/v1/images/generations")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["model": "black-forest-labs/FLUX.1-schnell", "prompt": prompt, "image_size": "1024x576"]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        try check(response, data, name: "SiliconFlow")
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = root["images"] as? [[String: Any]],
              let address = images.first?["url"] as? String,
              let url = URL(string: address), Net.isSafe(url) else { throw AIError.notAnImage }
        let (picture, pictureResponse) = try await session.data(from: url)
        try check(pictureResponse, picture, name: "SiliconFlow")
        return picture
    }

    /// FLUX.1 [schnell] through fal.ai: the answer names where the finished picture is, which is then fetched.
    private static func fal(_ prompt: String, key: String) async throws -> Data {
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AIError.needsKey("fal.ai") }
        var request = URLRequest(url: URL(string: "https://fal.run/fal-ai/flux-1/schnell")!)
        request.httpMethod = "POST"
        request.setValue("Key \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "prompt": prompt,
            "image_size": ["width": 1344, "height": 768],
            "num_inference_steps": 4,
            "num_images": 1,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        try check(response, data, name: "fal.ai")
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = root["images"] as? [[String: Any]],
              let address = images.first?["url"] as? String,
              let url = URL(string: address) else { throw AIError.notAnImage }
        let (picture, pictureResponse) = try await session.data(from: url)
        try check(pictureResponse, picture, name: "fal.ai")
        return picture
    }

    private static func openAI(_ prompt: String, key: String, model: String) async throws -> Data {
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AIError.needsKey("OpenAI") }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/images/generations")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["model": model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "gpt-image-1" : model.trimmingCharacters(in: .whitespacesAndNewlines), "prompt": prompt, "size": "1536x1024", "quality": "medium", "n": 1]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        try check(response, data, name: "OpenAI")
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]],
              let text = list.first?["b64_json"] as? String,
              let picture = Data(base64Encoded: text) else { throw AIError.notAnImage }
        return picture
    }
}

// MARK: - Turning a result into a wallpaper

extension Upscaler {
    /// Crops a picture to 16:9, enlarges it to at least 3840 x 2160 and saves it as a JPEG.
    /// AI pictures are smooth, so a bigger enlargement than for photos is acceptable.
    static func makeWallpaper(from data: Data, to output: URL, grain: Bool = false, trim: Double = 0) async throws {
        try await Task.detached(priority: .utility) { () async throws -> Void in
            guard var image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { throw UpscaleError.failed }
            // The free service stamps a logo in the bottom right corner: cut that strip off the bottom and right.
            if trim > 0 {
                let e = image.extent
                let kept = CGRect(x: e.minX, y: e.minY + e.height * trim, width: e.width * (1 - trim), height: e.height * (1 - trim))
                image = image.cropped(to: kept).transformed(by: CGAffineTransform(translationX: -kept.minX, y: -kept.minY))
            }
            let width = image.extent.width, height = image.extent.height
            guard width > 16, height > 16 else { throw UpscaleError.failed }

            // Centre crop to 16:9.
            let target = 16.0 / 9.0
            var crop = image.extent
            if width / height > target {
                crop.size.width = (height * target).rounded(.down)
                crop.origin.x += ((width - crop.size.width) / 2).rounded(.down)
            } else {
                crop.size.height = (width / target).rounded(.down)
                crop.origin.y += ((height - crop.size.height) / 2).rounded(.down)
            }
            image = image.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.origin.x, y: -crop.origin.y))

            let scale = max(1, max(Double(Images.minWidth) / crop.width, Double(Images.minHeight) / crop.height) * 1.001)
            var aiResult: CIImage?
            if let ai = Enlarger.active.value {
                aiResult = try? await AIEnlarger.shared.enlarge(image, with: ai, scaleTo: scale)
            }
            var plain: CIImage
            if let aiResult {
                plain = aiResult
            } else {
                let resize = CIFilter.lanczosScaleTransform()
                resize.inputImage = image
                resize.scale = Float(scale)
                resize.aspectRatio = 1
                guard let large = resize.outputImage else { throw UpscaleError.failed }

                let sharpen = CIFilter.unsharpMask()
                sharpen.inputImage = large
                sharpen.radius = 2.0
                sharpen.intensity = 0.6
                guard let sharpened = sharpen.outputImage?.cropped(to: large.extent) else { throw UpscaleError.failed }
                plain = sharpened
            }

            plain = Upscaler.extraSharpen(plain)

            // A touch of film grain hides the softness of a big enlargement and stops banding in smooth gradients.
            var grainy: CIImage?
            if grain, let noise = CIFilter.randomGenerator().outputImage {
                let tint = CIFilter.colorMatrix()
                tint.inputImage = noise.cropped(to: plain.extent)
                tint.rVector = CIVector(x: 0, y: 1, z: 0, w: 0)
                tint.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
                tint.bVector = CIVector(x: 0, y: 1, z: 0, w: 0)
                tint.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
                tint.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0.045)
                if let speckle = tint.outputImage { grainy = speckle.composited(over: plain).cropped(to: plain.extent) }
            }

            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.92]
            // Core Image sometimes refuses a render on the graphics card ("CINonLocalizedDescriptionKey error 1").
            // Try with grain, then without, then on the processor, so the picture is never lost.
            let software = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
            var attempts: [(CIContext, CIImage)] = []
            if let grainy { attempts.append((Upscaler.context, grainy)) }
            attempts.append((Upscaler.context, plain))
            attempts.append((software, plain))
            var lastError: Error = UpscaleError.failed
            var written = false
            for (context, picture) in attempts {
                do {
                    try context.writeJPEGRepresentation(of: picture, to: output, colorSpace: space, options: options)
                    written = true
                    break
                } catch {
                    lastError = error
                    try? FileManager.default.removeItem(at: output)
                }
            }
            if !written { throw lastError }
            guard let size = Images.pixelSize(output), size.width >= Images.minWidth, size.height >= Images.minHeight else {
                try? FileManager.default.removeItem(at: output)
                throw UpscaleError.tooSmall
            }
        }.value
    }
}

// MARK: - The studio

/// Makes AI wallpapers, from your own words or from what you tend to like. New ones wait in a tray
/// until you keep or bin them. After you have kept enough, you can let them go straight in.
@MainActor
final class AIStudio: ObservableObject {
    static let shared = AIStudio()

    @Published var tray: [GeneratedItem] = []
    @Published var busy = false
    @Published var message: String?

    static let unlockAfter = 10
    private static let trayLimit = 30
    private var timer: Timer?
    private var started = false
    private var engine: Engine { Engine.shared }
    private let fm = FileManager.default

    private init() {}

    private lazy var folder: URL = {
        let dir = Store.root.appendingPathComponent("generated", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func fileURL(_ item: GeneratedItem) -> URL { folder.appendingPathComponent(item.file) }

    var current: AIEngine { AIEngine(rawValue: engine.settings.aiEngine) ?? .pollinations }
    var unlocked: Bool { engine.settings.aiKept >= Self.unlockAfter }
    var automatic: Bool { engine.settings.aiAuto && unlocked }

    private func key(for engine: AIEngine) -> String {
        switch engine {
        case .openai: return self.engine.settings.openaiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .fal: return self.engine.settings.falKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .cloudflare:
            let account = self.engine.settings.cloudflareAccount.trimmingCharacters(in: .whitespacesAndNewlines)
            let token = self.engine.settings.cloudflareKey.trimmingCharacters(in: .whitespacesAndNewlines)
            return account.isEmpty ? "" : token
        case .siliconflow: return self.engine.settings.siliconflowKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .pollinations: return "-"
        case .local: return "-"
        }
    }

    /// False while the chosen engine still needs a key.
    var ready: Bool {
        if current == .local { return LocalModel.isInstalled }
        return !current.needsKey || !key(for: current).isEmpty
    }

    // MARK: Start up

    func start() {
        guard !started else { return }
        started = true
        tray = (Store.load([GeneratedItem].self, from: "generated.json") ?? []).filter { fm.fileExists(atPath: fileURL($0).path) }
        // Pictures in the folder that are not in the tray (left by a crash) are removed.
        let known = Set(tray.map { $0.file })
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where !known.contains(name) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
        // The daily run is checked at launch and every few hours after that.
        timer = Timer.scheduledTimer(withTimeInterval: 4 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.runDaily() }
        }
        timer?.tolerance = 1800
        Task { await runDaily() }
    }

    private func saveTray() { Store.save(tray, to: "generated.json") }

    // MARK: Prompts

    /// A prompt built from your enabled styles and the words you keep liking, avoiding ones you do not.
    func autoPrompt() -> String {
        // Your own saved prompts get about one turn in three.
        if let mine = engine.settings.myPrompts.randomElement(), Int.random(in: 0..<3) == 0 { return mine }
        let styles = engine.allStyles.filter { engine.settings.enabledStyles.contains($0.id) }
        let base = (styles.randomElement() ?? Style.starters[0]).query
        let bias = engine.settings.learnFromLikes ? engine.settings.wordBias : [:]
        let liked = bias.filter { $0.value >= 0.8 }.sorted { $0.value > $1.value }.prefix(8).map { $0.key }
        let disliked = Set(bias.filter { $0.value <= -0.8 }.map { $0.key })
        var words: [String] = []
        for word in base.split(separator: " ").map(String.init) + liked.shuffled().prefix(2) where !disliked.contains(word) && !words.contains(word) {
            words.append(word)
        }
        let moods = ["soft glowing light", "deep rich colours", "smooth flowing gradients", "delicate texture",
                     "calm and balanced composition", "bold contrast", "gentle depth and haze"]
        return "\(words.joined(separator: ", ")), \(moods.randomElement() ?? moods[0])"
    }

    private var credentials: AICredentials {
        let s = engine.settings
        return AICredentials(openAI: s.openaiKey, openAIModel: s.openaiModel, fal: s.falKey,
                             cloudflareToken: s.cloudflareKey, cloudflareAccount: s.cloudflareAccount, siliconflow: s.siliconflowKey)
    }

    private func finalPrompt(_ subject: String) -> String {
        "\(subject), abstract desktop wallpaper art, wide 16:9, ultra detailed, high quality, no text, no watermark, no people"
    }

    /// SD-Turbo makes square pictures and has no way to be told what to leave out, so its prompt is shorter.
    private func prompt(for engine: AIEngine, _ subject: String) -> String {
        engine == .local ? "\(subject), abstract wallpaper art, smooth, detailed, high quality" : finalPrompt(subject)
    }

    // MARK: Making

    /// Makes one wallpaper. Leave `custom` empty to use a prompt built from your likes.
    func generate(prompt custom: String?) async {
        guard !busy else { return }
        guard ready else {
            message = current == .local ? LocalError.notInstalled.localizedDescription : AIError.needsKey(current.title).localizedDescription
            return
        }
        // A paid engine has a monthly limit, so nothing can quietly run up a bill.
        let month = String(ISO8601DateFormatter().string(from: Date()).prefix(7))
        if engine.settings.aiMonth != month {
            engine.settings.aiMonth = month
            engine.settings.aiMonthCount = 0
        }
        if current.isPaid, engine.settings.aiMonthCount >= engine.settings.aiMonthlyCap {
            message = "You have reached your limit of \(engine.settings.aiMonthlyCap) pictures this month on \(current.title). Raise it below if you want more."
            return
        }
        busy = true
        message = nil
        defer { busy = false }

        let typed = custom?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subject = typed.isEmpty ? autoPrompt() : typed
        let used = current
        do {
            var data: Data
            do {
                data = try await AIProvider.image(used, prompt: prompt(for: used, subject), credentials: credentials)
            } catch AIError.busy where used == .pollinations {
                // The free service allows about one picture a minute: wait, then try once more.
                message = "The free service is busy. Waiting a minute, then trying again..."
                try await Task.sleep(nanoseconds: 50_000_000_000)
                message = nil
                data = try await AIProvider.image(used, prompt: prompt(for: used, subject), credentials: credentials)
            }
            if used.isPaid { engine.settings.aiMonthCount += 1 }
            let id = String(UUID().uuidString.prefix(8)).lowercased()
            let output = folder.appendingPathComponent("\(id).jpg")
            try await Upscaler.makeWallpaper(from: data, to: output, grain: used == .pollinations || used == .local, trim: used == .pollinations ? 0.07 : 0)
            let item = GeneratedItem(id: id, file: output.lastPathComponent, prompt: subject, engine: used.rawValue, createdAt: Date())
            if automatic {
                if engine.importPhotos([output], kind: "made") > 0 {
                    engine.learnWords(from: subject, 0.3)
                    Navigation.shared.showToast("Added a new AI wallpaper")
                }
                try? fm.removeItem(at: output)
            } else {
                tray.insert(item, at: 0)
                saveTray()
                Navigation.shared.showToast("A new AI wallpaper is ready to review")
            }
        } catch {
            message = error.localizedDescription
        }
    }

    /// A picture made with Apple's Image Playground: bring it to 4K and put it in the review tray.
    func addFromApple(file url: URL, prompt: String) async {
        do {
            let data = try Data(contentsOf: url)
            let id = String(UUID().uuidString.prefix(8)).lowercased()
            let output = folder.appendingPathComponent("\(id).jpg")
            try await Upscaler.makeWallpaper(from: data, to: output, grain: false)
            tray.insert(GeneratedItem(id: id, file: output.lastPathComponent, prompt: prompt, engine: "apple", createdAt: Date()), at: 0)
            saveTray()
            Navigation.shared.showToast("Your Apple picture is ready to review")
        } catch {
            message = "Could not use that picture: \(error.localizedDescription)"
        }
    }

    /// Makes the day's wallpapers if that is switched on and today's number has not been reached.
    func runDaily() async {
        let settings = engine.settings
        guard settings.aiDaily, ready else { return }
        let today = ISO8601DateFormatter().string(from: Date()).prefix(10)
        if settings.aiDay != String(today) {
            engine.settings.aiDay = String(today)
            engine.settings.aiDayCount = 0
        }
        while engine.settings.aiDaily, engine.settings.aiDayCount < engine.settings.aiPerDay, !Task.isCancelled {
            // Do not pile up work nobody has looked at.
            if !automatic && tray.count >= Self.trayLimit { return }
            let before = tray.count + engine.entries.count
            await generate(prompt: nil)
            guard message == nil || before != tray.count + engine.entries.count else { return }   // stopped on an error
            engine.settings.aiDayCount += 1
            try? await Task.sleep(nanoseconds: current.gap * 1_000_000_000)
        }
    }

    // MARK: Reviewing

    func keep(_ item: GeneratedItem) {
        guard engine.importPhotos([fileURL(item)], kind: "made") > 0 else {
            Navigation.shared.showToast("Could not add it. Is there space on this Mac?")
            return
        }
        engine.settings.aiKept += 1
        engine.learnWords(from: item.prompt, 0.8)
        remove(item)
        Navigation.shared.showToast(unlocked && engine.settings.aiKept == Self.unlockAfter
                                    ? "Kept. You can now let new ones be added automatically." : "Added to your library")
    }

    func discard(_ item: GeneratedItem) {
        engine.learnWords(from: item.prompt, -0.5)
        remove(item)
    }

    private func remove(_ item: GeneratedItem) {
        if Net.isPlainName(item.file) { try? fm.removeItem(at: fileURL(item)) }
        tray.removeAll { $0.id == item.id }
        saveTray()
    }
}

// MARK: - Views

struct AICard: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var ai = AIStudio.shared
    @State private var prompt = ""
    @State private var showSteps = false

    private var keyBinding: Binding<String> {
        switch ai.current {
        case .openai: return $engine.settings.openaiKey
        case .fal: return $engine.settings.falKey
        case .cloudflare: return $engine.settings.cloudflareKey
        case .siliconflow: return $engine.settings.siliconflowKey
        case .pollinations, .local: return .constant("")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "AI wallpapers")
            VStack(alignment: .leading, spacing: 14) {
                FlowLayout(spacing: 8) {
                    ForEach(AIEngine.allCases) { option in
                        FilterChip(title: option.title, selected: ai.current == option) { engine.settings.aiEngine = option.rawValue }
                    }
                }
                Text(ai.current.detail)
                    .font(Typo.small).foregroundColor(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)

                if ai.current == .local {
                    LocalModelRow()
                }
                if ai.current.needsKey {
                    if ai.current.needsAccount {
                        GlassTextField(placeholder: "Cloudflare Account ID", text: $engine.settings.cloudflareAccount)
                    }
                    HStack(spacing: 10) {
                        GlassTextField(placeholder: "Paste your \(ai.current.title) key", text: keyBinding)
                        Button("Get a key") {
                            if let url = URL(string: ai.current.keyPage) { NSWorkspace.shared.open(url) }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    if keyBinding.wrappedValue.isEmpty || showSteps {
                        SetupSteps(steps: ai.current.steps)
                    }
                    if !keyBinding.wrappedValue.isEmpty {
                        Button(showSteps ? "Hide the steps" : "Show the steps") { showSteps.toggle() }
                            .buttonStyle(.plain)
                            .font(Typo.small).foregroundColor(Theme.text3)
                    }
                }
                if ai.current == .openai {
                    GlassTextField(placeholder: "Model name (gpt-image-1 unless OpenAI says otherwise)", text: $engine.settings.openaiModel)
                }

                GlassTextField(placeholder: "Describe it, or leave empty to make one from your likes", text: $prompt)
                HStack(spacing: 12) {
                    Button(ai.busy ? "Making it..." : "Make a wallpaper") {
                        Task { await ai.generate(prompt: prompt) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(ai.busy || !ai.ready)
                    if ai.busy { ProgressView().controlSize(.small) }
                }
                if let message = ai.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(Typo.small).foregroundColor(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if ai.current != .local {
                HStack(spacing: 6) {
                    Text(ai.current.needsKey
                         ? "Only your words are sent. Your key stays in the Keychain."
                         : "Only your words are sent. No photos or library details.")
                        .font(Typo.small).foregroundColor(Theme.text3)
                    Button("Read the terms") {
                        if let url = URL(string: ai.current.termsPage) { NSWorkspace.shared.open(url) }
                    }
                    .buttonStyle(.plain)
                    .font(Typo.small).foregroundColor(Theme.text2)
                    .tip("Each service has its own rules for what you may do with its pictures")
                }
                }

                Divider().overlay(Color.white.opacity(0.08))

                SettingRow(title: "Make new ones each day", detail: "Uses your styles and what you like. They wait below for you to review.") {
                    Toggle("", isOn: $engine.settings.aiDaily)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                if engine.settings.aiDaily {
                    Divider().overlay(Color.white.opacity(0.08))
                    SettingRow(title: "How many a day") {
                        ValueStepper(
                            text: "\(engine.settings.aiPerDay)",
                            onMinus: { engine.settings.aiPerDay = max(1, engine.settings.aiPerDay - 1) },
                            onPlus: { engine.settings.aiPerDay = min(5, engine.settings.aiPerDay + 1) },
                            minusTip: "Fewer", plusTip: "More"
                        )
                    }
                }
                if ai.current.isPaid {
                    Divider().overlay(Color.white.opacity(0.08))
                    SettingRow(title: "Monthly limit on \(ai.current.title)",
                               detail: "\(engine.settings.aiMonthCount) of \(engine.settings.aiMonthlyCap) used this month. Stops there so a daily run can never surprise you.") {
                        ValueStepper(
                            text: "\(engine.settings.aiMonthlyCap)",
                            onMinus: { engine.settings.aiMonthlyCap = max(5, engine.settings.aiMonthlyCap - 5) },
                            onPlus: { engine.settings.aiMonthlyCap = min(300, engine.settings.aiMonthlyCap + 5) },
                            minusTip: "Lower the limit", plusTip: "Raise the limit"
                        )
                    }
                }
Divider().overlay(Color.white.opacity(0.08))
                SettingRow(title: "Add them automatically",
                           detail: ai.unlocked
                           ? "New ones go straight into your library. Remove any you do not like."
                           : "Unlocks once you have kept \(AIStudio.unlockAfter) of them. \(engine.settings.aiKept) so far.") {
                    Toggle("", isOn: $engine.settings.aiAuto)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                        .disabled(!ai.unlocked)
                }
            }
            .card()

            if !ai.tray.isEmpty {
                SectionTitle(text: "Waiting for your review")
                ForEach(ai.tray) { item in
                    AIRow(item: item)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: ai.tray.map { $0.id })
    }
}

struct AIRow: View {
    @ObservedObject private var ai = AIStudio.shared
    let item: GeneratedItem
    @State private var image: NSImage?
    @State private var box = FrameBox()
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            Color.clear
                .frame(width: 160, height: 90)
                .overlay {
                    if let image {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                .overlay {
                    if hovering {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                            .transition(.opacity)
                    }
                }
                .liveFrame(box)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onTapGesture { Navigation.shared.expand(.generated(item), from: box.frame, radius: 12) }
                .tip("Click to see it large")

            VStack(alignment: .leading, spacing: 3) {
                Text(item.prompt).font(Typo.bodyStrong).lineLimit(2)
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(Typo.small).foregroundColor(Theme.text2)
            }
            Spacer()
            Button("Bin") { ai.discard(item) }
                .buttonStyle(GhostButtonStyle())
                .tip("Delete it. Driftwall learns to make fewer like it")
            Button("Keep") { ai.keep(item) }
                .buttonStyle(PrimaryButtonStyle(compact: true))
                .tip("Add it to your library")
        }
        .card(padding: 12)
        .task { image = await Thumbnails.load(ai.fileURL(item), maxPixel: 480) }
    }
}


/// A short numbered list, one step per row.
struct SetupSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 20, height: 20)
                        .background(Color.white.opacity(0.10), in: Circle())
                    Text(text)
                        .font(Typo.small).foregroundColor(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
