import SwiftUI
import Network
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Vision

/// An iPhone or iPad that has been paired with this Mac.
struct PairedPhone: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var model: String
    var width: Int
    var height: Int
    let pairedAt: Date
    var lastSeen: Date?

    var sizeText: String { "\(width) × \(height)" }
}

/// A phone that is asking to be paired, waiting for you to say yes.
struct PairRequest: Identifiable, Equatable {
    let id = UUID()
    let phoneID: String
    let name: String
    let model: String
    let width: Int
    let height: Int
}

/// Talks to the Driftwall iPhone app. Nothing is listening until you press Add iPhone, and it stops again
/// when no phone is paired. Pictures go straight to the phone, encrypted, and are kept on the phone: nothing
/// is put in iCloud or sent over the internet.
@MainActor
final class PhoneLink: ObservableObject {
    static let shared = PhoneLink()

    @Published private(set) var phones: [PairedPhone] = []
    @Published private(set) var offer: PairingLink?
    @Published private(set) var offerEnds: Date?
    @Published private(set) var request: PairRequest?
    @Published private(set) var justPaired: PairedPhone?
    @Published private(set) var problem: String?

    private var listener: NWListener?
    private var decision: CheckedContinuation<Bool, Never>?
    private var started = false

    private var engine: Engine { Engine.shared }

    /// Tells this Mac apart from others on the network. Made once.
    private lazy var macID: String = {
        if let saved = UserDefaults.standard.string(forKey: "phoneLinkMacID"), saved.count >= 12 { return saved }
        let fresh = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(fresh, forKey: "phoneLinkMacID")
        return fresh
    }()

    private init() {
        phones = Store.load([PairedPhone].self, from: "phones.json") ?? []
    }

    func start() {
        guard !started else { return }
        started = true
        if !phones.isEmpty { startListening() }
        prune()
    }

    // MARK: - Listening

    private func startListening() {
        guard listener == nil else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.includePeerToPeer = true      // a phone nearby can connect without sharing the Wi-Fi
            let listener = try NWListener(using: parameters)
            listener.service = NWListener.Service(name: PhoneProtocol.serviceName(for: macID), type: PhoneProtocol.service)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.handle(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    Task { @MainActor in
                        self?.problem = "Could not listen for iPhones: \(error.localizedDescription)"
                        self?.listener?.cancel()
                        self?.listener = nil
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            problem = "Could not listen for iPhones: \(error.localizedDescription)"
        }
    }

    private func stopIfIdle() {
        guard phones.isEmpty, offer == nil else { return }
        listener?.cancel()
        listener = nil
    }

    // MARK: - Pairing

    func beginPairing() {
        problem = nil
        justPaired = nil
        startListening()
        let link = PairingLink(macID: macID, macName: engine.settings.deviceName, secret: PhoneProtocol.randomBytes(32))
        offer = link
        offerEnds = Date().addingTimeInterval(300)
        Task {
            try? await Task.sleep(nanoseconds: 300 * 1_000_000_000)
            if self.offer == link { self.endPairing() }
        }
    }

    func endPairing() {
        if request != nil { answer(allow: false) }
        offer = nil
        offerEnds = nil
        stopIfIdle()
    }

    /// The person's answer to "Allow this phone?"
    func answer(allow: Bool) {
        decision?.resume(returning: allow)
        decision = nil
    }

    func unpair(_ phone: PairedPhone) {
        Secrets.shared.set("", for: "phone-\(phone.id)")
        phones.removeAll { $0.id == phone.id }
        Store.save(phones, to: "phones.json")
        prune()
        stopIfIdle()
    }

    private func secret(for who: String) -> Data? {
        if who == "pair" { return offer.map { $0.secret } }
        let text = Secrets.shared.value("phone-\(who)")
        guard !text.isEmpty, phones.contains(where: { $0.id == who }) else { return nil }
        return Data(base64URL: text)
    }

    // MARK: - One phone talking to us

    private func handle(_ connection: NWConnection) {
        Task {
            // Pairing waits for a person, so it gets longer than a normal visit.
            let timer = connection.armTimeout(150)
            defer {
                timer.cancel()
                connection.cancel()
            }
            do {
                try await connection.linkReady()
                let (link, who) = try await SecureLink.accept(connection) { who in await self.secret(for: who) }
                if who == "pair" {
                    try await pair(link)
                } else {
                    try await serve(link, phoneID: who)
                }
            } catch {
                // A phone going away part way through is normal.
            }
        }
    }

    private func pair(_ link: SecureLink) async throws {
        let (message, _) = try await link.receive()
        guard message.type == "pair", offer != nil, request == nil,
              let phoneID = message.phoneID, !phoneID.isEmpty, phoneID.count <= 64, phoneID != "pair",
              let width = message.width, let height = message.height, (200...6000).contains(width), (200...6000).contains(height)
        else {
            try await link.send(PhoneMessage(type: "error", error: "This pairing code is no longer valid. Make a new one on the Mac."))
            return
        }
        let name = String((message.name ?? "iPhone").prefix(60))
        let pending = PairRequest(phoneID: phoneID, name: name, model: String((message.model ?? "iPhone").prefix(30)),
                                  width: width, height: height)
        request = pending
        NSApp.activate(ignoringOtherApps: true)

        // Waits for Allow or Don't allow, but not forever.
        let timeout = Task {
            try? await Task.sleep(nanoseconds: 90 * 1_000_000_000)
            if self.request == pending { self.answer(allow: false) }
        }
        let allowed = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in decision = cont }
        timeout.cancel()
        request = nil

        guard allowed, offer != nil else {
            try await link.send(PhoneMessage(type: "error", error: "The Mac did not allow this phone."))
            return
        }
        let secret = PhoneProtocol.randomBytes(32)
        Secrets.shared.set(secret.base64URL, for: "phone-\(phoneID)")
        let phone = PairedPhone(id: phoneID, name: name, model: pending.model, width: width, height: height,
                                pairedAt: Date(), lastSeen: Date())
        phones.removeAll { $0.id == phoneID }
        phones.append(phone)
        Store.save(phones, to: "phones.json")
        justPaired = phone
        try await link.send(PhoneMessage(type: "paired", secret: secret.base64URL, macName: engine.settings.deviceName, macID: macID))
        offer = nil
        offerEnds = nil
    }

    private func serve(_ link: SecureLink, phoneID: String) async throws {
        while true {
            let (message, _) = try await link.receive()
            switch message.type {
            case "sync":
                touch(phoneID, message)
                let limit = min(200, max(5, message.limit ?? 40))
                try await link.send(PhoneMessage(type: "list", pictures: plan(limit: limit), now: engine.currentID))

            case "get":
                guard let id = message.id, let phone = phones.first(where: { $0.id == phoneID }),
                      let entry = engine.entries.first(where: { $0.id == id && !$0.disliked }) else {
                    try await link.send(PhoneMessage(type: "error", id: message.id, error: "That picture is not in the library."))
                    continue
                }
                let source = engine.url(for: entry)
                let data = await PhoneCrop.data(for: id, source: source, width: phone.width, height: phone.height)
                if let data {
                    try await link.send(PhoneMessage(type: "picture", id: id), body: data)
                } else {
                    try await link.send(PhoneMessage(type: "error", id: id, error: "That picture could not be prepared."))
                }

            case "choose":
                if let id = message.id, !engine.settings.paused {
                    let name = phones.first(where: { $0.id == phoneID })?.name ?? "iPhone"
                    engine.show(id, reason: " from \(name)")
                }
                try await link.send(PhoneMessage(type: "done"))

            case "like":
                if let id = message.id, let want = message.liked,
                   let entry = engine.entries.first(where: { $0.id == id }), (entry.liked ?? false) != want {
                    engine.toggleLike(entry)
                }
                try await link.send(PhoneMessage(type: "done"))

            default:
                return
            }
        }
    }

    private func touch(_ phoneID: String, _ message: PhoneMessage) {
        guard let index = phones.firstIndex(where: { $0.id == phoneID }) else { return }
        phones[index].lastSeen = Date()
        // A phone can change its screen setting, so keep the size it reports now.
        if let w = message.width, let h = message.height, (200...6000).contains(w), (200...6000).contains(h) {
            phones[index].width = w
            phones[index].height = h
        }
        Store.save(phones, to: "phones.json")
    }

    /// The pictures a phone should have: the one on screen, then hearted ones, then the newest.
    private func plan(limit: Int) -> [PhonePictureInfo] {
        let all = engine.entries.filter { !$0.disliked }
        var chosen: [LibraryEntry] = []
        if let current = engine.currentID, let entry = all.first(where: { $0.id == current }) { chosen.append(entry) }
        let rest = all.filter { $0.id != engine.currentID }.sorted { a, b in
            if (a.liked ?? false) != (b.liked ?? false) { return a.liked ?? false }
            return a.addedAt > b.addedAt
        }
        chosen += rest.prefix(max(0, limit - chosen.count))
        return chosen.map { PhonePictureInfo(id: $0.id, liked: $0.liked ?? false) }
    }

    // MARK: - Tidying

    /// Removes cut pictures for phones that are gone, pictures that left the library, and old ones.
    func prune() {
        let ids = Set(engine.entries.map { PhoneProtocol.safeName($0.id) })
        let sizes = Set(phones.map { PhoneCrop.sizeFolderName($0.width, $0.height) })
        let task = Task.detached(priority: .utility) { PhoneCrop.prune(keepSizes: sizes, keepIDs: ids) }
        _ = task
    }
}

// MARK: - Cutting a picture to a phone's screen

enum PhoneCrop {
    private static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Driftwall/phone", isDirectory: true)
    }

    static func sizeFolderName(_ w: Int, _ h: Int) -> String { "\(w)x\(h)" }

    /// The cut picture as JPEG data. Cut once and kept in the cache, which is cleared as pictures leave.
    static func data(for id: String, source: URL, width: Int, height: Int) async -> Data? {
        let folder = root.appendingPathComponent(sizeFolderName(width, height), isDirectory: true)
        let file = folder.appendingPathComponent(PhoneProtocol.safeName(id) + ".jpg")
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            if let cached = try? Data(contentsOf: file) { return cached }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard autoreleasepool(invoking: { make(from: source, to: file, width: width, height: height) }) else { return nil }
            return try? Data(contentsOf: file)
        }.value
    }

    static func prune(keepSizes: Set<String>, keepIDs: Set<String>) {
        let fm = FileManager.default
        guard let sizes = try? fm.contentsOfDirectory(atPath: root.path) else { return }
        let oldest = Date().addingTimeInterval(-14 * 86_400)
        for size in sizes {
            let folder = root.appendingPathComponent(size, isDirectory: true)
            guard keepSizes.contains(size) else { try? fm.removeItem(at: folder); continue }
            for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
                let url = folder.appendingPathComponent(name)
                let stem = (name as NSString).deletingPathExtension
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
                if !keepIDs.contains(stem) || modified < oldest { try? fm.removeItem(at: url) }
            }
        }
    }

    /// Cuts a wallpaper to the exact shape and size of the phone's screen, around the most eye-catching part.
    static func make(from source: URL, to target: URL, width: Int, height: Int) -> Bool {
        guard let image = CIImage(contentsOf: source, options: [.applyOrientationProperty: true]) else { return false }
        let extent = image.extent.integral
        guard extent.width > 0, extent.height > 0, width > 0, height > 0 else { return false }
        let aspect = CGFloat(width) / CGFloat(height)

        var crop = extent
        if extent.width / extent.height > aspect {
            let cropWidth = (extent.height * aspect).rounded(.down)
            let centre = interestingX(of: source) ?? 0.5
            let x = min(max(extent.minX + centre * extent.width - cropWidth / 2, extent.minX), extent.maxX - cropWidth)
            crop = CGRect(x: x.rounded(), y: extent.minY, width: cropWidth, height: extent.height)
        } else {
            let cropHeight = (extent.width / aspect).rounded(.down)
            crop = CGRect(x: extent.minX, y: extent.minY + (extent.height - cropHeight) / 2, width: extent.width, height: cropHeight)
        }

        var picture = image.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        let scale = CGFloat(width) / crop.width
        if abs(scale - 1) > 0.001 {
            let resize = CIFilter.lanczosScaleTransform()
            resize.inputImage = picture
            resize.scale = Float(scale)
            resize.aspectRatio = 1
            guard let scaled = resize.outputImage else { return false }
            picture = scaled
            if scale > 1.1 {
                let sharpen = CIFilter.unsharpMask()
                sharpen.inputImage = picture
                sharpen.radius = 1.4
                sharpen.intensity = 0.4
                picture = sharpen.outputImage ?? picture
            }
        }
        picture = picture.cropped(to: CGRect(x: 0, y: 0, width: width, height: height))

        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let temp = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).jpg")
        do {
            try Upscaler.context.writeJPEGRepresentation(
                of: picture, to: temp, colorSpace: space,
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.86])
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temp, to: target)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
    }

    /// Where, left to right (0 to 1), the eye is drawn in the picture. Worked out on a small copy.
    private static func interestingX(of url: URL) -> CGFloat? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        do { try VNImageRequestHandler(cgImage: small, options: [:]).perform([request]) } catch { return nil }
        guard let boxes = request.results?.first?.salientObjects?.map(\.boundingBox), !boxes.isEmpty else { return nil }
        return boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }.midX
    }
}

// MARK: - The section on the Devices page

struct PhonesCard: View {
    @ObservedObject private var link = PhoneLink.shared
    @State private var adding = false

    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    private func detail(_ phone: PairedPhone) -> String {
        var text = "\(phone.model) · \(phone.sizeText)"
        if let seen = phone.lastSeen { text += " · seen \(Self.formatter.localizedString(for: seen, relativeTo: Date()))" }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "iPhone and iPad")
            VStack(alignment: .leading, spacing: 14) {
                if link.phones.isEmpty {
                    SettingsNote(text: "Connect the Driftwall app on your iPhone. Press Add iPhone, then scan the code with the app. Wallpapers are cut to fit that phone's screen and stored on the phone.",
                                 icon: "iphone")
                } else {
                    ForEach(Array(link.phones.enumerated()), id: \.element.id) { index, phone in
                        if index > 0 { Divider().overlay(Color.white.opacity(0.08)) }
                        SettingRow(title: phone.name, detail: detail(phone)) {
                            Button("Unpair") { link.unpair(phone) }
                                .buttonStyle(GhostButtonStyle())
                                .tip("This phone stops getting wallpapers from this Mac")
                        }
                    }
                }
                if let problem = link.problem {
                    Text(problem).font(Typo.small).foregroundColor(Theme.orange)
                }
                HStack {
                    Button("Add iPhone") { adding = true }
                        .buttonStyle(PrimaryButtonStyle(compact: true))
                    Spacer()
                }
                Text("Pictures go straight to your phone, encrypted, over Wi-Fi or when it is nearby. Nothing is stored in iCloud or sent over the internet.")
                    .font(Typo.small).foregroundColor(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
        }
        .sheet(isPresented: $adding, onDismiss: { link.endPairing() }) {
            AddPhoneSheet(close: { adding = false })
        }
    }
}

struct AddPhoneSheet: View {
    @ObservedObject private var link = PhoneLink.shared
    let close: () -> Void

    private func qr(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    var body: some View {
        VStack(spacing: 18) {
            if let phone = link.justPaired {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundColor(Theme.orange)
                Text("\(phone.name) is connected").font(Typo.title)
                Text("It will fetch wallpapers cut to \(phone.sizeText). You can close the code now.")
                    .font(Typo.body).foregroundColor(Theme.text2).multilineTextAlignment(.center)
                Button("Done") { close() }.buttonStyle(PrimaryButtonStyle(compact: true))
            } else if let request = link.request {
                Image(systemName: "iphone").font(.system(size: 40)).foregroundColor(Theme.orange)
                Text("Allow “\(request.name)”?").font(Typo.title)
                Text("\(request.model) · \(request.width) × \(request.height). Only allow a phone that is yours.")
                    .font(Typo.body).foregroundColor(Theme.text2).multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Don't allow") { link.answer(allow: false) }.buttonStyle(GhostButtonStyle())
                    Button("Allow") { link.answer(allow: true) }.buttonStyle(PrimaryButtonStyle(compact: true))
                }
            } else if let offer = link.offer, let image = qr(offer.text) {
                Text("Add your iPhone").font(Typo.title)
                Image(nsImage: image)
                    .interpolation(.none).resizable()
                    .frame(width: 210, height: 210)
                    .padding(14).background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open Driftwall on your iPhone.").font(Typo.body)
                    Text("2. Press Scan the code and point the camera here.").font(Typo.body)
                    Text("3. Come back here and press Allow.").font(Typo.body)
                }
                .foregroundColor(Theme.text)
                if let ends = link.offerEnds {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(ends.timeIntervalSince(context.date)))
                        Text("The code works once and stops in \(left / 60):\(String(format: "%02d", left % 60)). Only show it to your own phone.")
                            .font(Typo.small).foregroundColor(Theme.text2).multilineTextAlignment(.center)
                    }
                }
                HStack(spacing: 12) {
                    Button("Copy link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(offer.text, forType: .string)
                    }
                    .buttonStyle(GhostButtonStyle())
                    .tip("For when the phone's camera cannot scan. Only send it to your own phone")
                    Button("Cancel") { close() }.buttonStyle(GhostButtonStyle())
                }
            } else {
                Text("The code has run out").font(Typo.title)
                Button("Make a new code") { link.beginPairing() }.buttonStyle(PrimaryButtonStyle(compact: true))
                Button("Close") { close() }.buttonStyle(GhostButtonStyle())
            }
        }
        .padding(30)
        .frame(width: 400)
        .onAppear { link.beginPairing() }
    }
}
