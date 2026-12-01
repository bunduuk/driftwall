import SwiftUI
import Combine
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Vision

/// Keeps phone-shaped copies of the library in iCloud Drive for the Driftwall iPhone app,
/// and keeps the wallpaper the same on both: whichever device changed last wins.
@MainActor
final class PhoneSync: ObservableObject {
    static let shared = PhoneSync()

    @Published private(set) var readyCount = 0
    @Published private(set) var progress: (done: Int, total: Int)?
    @Published private(set) var problem: String?

    /// The most phone copies kept. Hearted pictures come first, then the newest.
    static let limit = 300

    private let fm = FileManager.default
    private var bag: Set<AnyCancellable> = []
    private var timer: Timer?
    private var working = false
    private var again = false
    private var started = false

    private var engine: Engine { Engine.shared }
    private var enabled: Bool { engine.settings.phoneSync }

    var folder: URL {
        fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            .appendingPathComponent(SyncFormat.folderName, isDirectory: true)
    }
    private var pictures: URL { folder.appendingPathComponent(SyncFormat.pictureFolder, isDirectory: true) }
    var iCloudAvailable: Bool { fm.fileExists(atPath: folder.deletingLastPathComponent().path) }

    /// The last change from the phone that has been acted on.
    private var seenPhoneChange: Date {
        get { UserDefaults.standard.object(forKey: "phoneSyncSeen") as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: "phoneSyncSeen") }
    }

    func start() {
        guard !started else { return }
        started = true
        engine.$settings.map(\.phoneSync).removeDuplicates()
            .sink { [weak self] _ in Task { @MainActor in self?.switched() } }
            .store(in: &bag)
        engine.$currentID.removeDuplicates().dropFirst()
            .sink { [weak self] id in Task { @MainActor in self?.currentChanged(id) } }
            .store(in: &bag)
        // A light check when the library changes: new pictures, removals, hearts.
        engine.$entries
            .map { e in "\(e.count)-\(e.filter { $0.liked ?? false }.count)-\(e.filter(\.disliked).count)" }
            .removeDuplicates().debounce(for: .seconds(20), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in self?.syncSoon() } }
            .store(in: &bag)
    }

    private func switched() {
        timer?.invalidate()
        timer = nil
        guard enabled else {
            progress = nil
            problem = nil
            return
        }
        guard iCloudAvailable else {
            problem = "iCloud Drive is off on this Mac. Turn it on in System Settings, then try again."
            return
        }
        problem = nil
        // Once a minute: has the phone picked a wallpaper?
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readPhoneChoice() }
        }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if let id = engine.currentID { writeNow(id) }
        readPhoneChoice()
        syncSoon()
    }

    func showInFinder() {
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    // MARK: - Which wallpaper is on screen

    private func currentChanged(_ id: String?) {
        guard enabled, let id else { return }
        writeNow(id)
    }

    private func writeNow(_ id: String) {
        let now = NowShowing(id: id, changedAt: Date(), by: "mac")
        let file = folder.appendingPathComponent(SyncFormat.nowFile)
        // If the phone just asked for this same picture, there is nothing new to say.
        if let current = readNow(), current.id == id { return }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try SyncFormat.encoder.encode(now).write(to: file, options: .atomic)
        } catch {
            problem = "Could not write to iCloud Drive: \(error.localizedDescription)"
        }
    }

    private func readNow() -> NowShowing? {
        let file = folder.appendingPathComponent(SyncFormat.nowFile)
        if !fm.fileExists(atPath: file.path) {
            try? fm.startDownloadingUbiquitousItem(at: file)
            return nil
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? SyncFormat.decoder.decode(NowShowing.self, from: data)
    }

    private func readPhoneChoice() {
        guard enabled, let now = readNow(), now.by == "phone", now.changedAt > seenPhoneChange else { return }
        seenPhoneChange = now.changedAt
        guard now.id != engine.currentID, !engine.settings.paused else { return }
        engine.show(now.id, reason: " from iPhone")
    }

    // MARK: - Phone-shaped copies

    private func syncSoon() {
        guard enabled, iCloudAvailable else { return }
        if working { again = true; return }
        working = true
        Task {
            await syncPictures()
            working = false
            if again { again = false; syncSoon() }
        }
    }

    private func syncPictures() async {
        let wanted = engine.entries
            .filter { !$0.disliked }
            .sorted { a, b in
                if (a.liked ?? false) != (b.liked ?? false) { return a.liked ?? false }
                return a.addedAt > b.addedAt
            }
            .prefix(Self.limit)
        let folder = self.folder, pictures = self.pictures
        do {
            try fm.createDirectory(at: pictures, withIntermediateDirectories: true)
        } catch {
            problem = "Could not make the iCloud Drive folder: \(error.localizedDescription)"
            return
        }

        let existing = Set((try? fm.contentsOfDirectory(atPath: pictures.path)) ?? [])
        var list: [PhonePicture] = []
        let missing = wanted.filter { !existing.contains(SyncFormat.fileName(for: $0.id)) }
        progress = missing.isEmpty ? nil : (0, missing.count)

        for entry in wanted {
            let name = SyncFormat.fileName(for: entry.id)
            if !existing.contains(name) {
                guard enabled else { progress = nil; return }
                let source = engine.url(for: entry)
                let target = pictures.appendingPathComponent(name)
                let made = await Task.detached(priority: .utility) {
                    autoreleasepool { PhoneSync.makePhoneCopy(from: source, to: target) }
                }.value
                if let done = progress { progress = (done.done + 1, done.total) }
                guard made else { continue }
            }
            list.append(PhonePicture(id: entry.id, file: name, addedAt: entry.addedAt, liked: entry.liked ?? false))
        }
        progress = nil

        // Copies of pictures that have gone from the library, or dropped out of the newest few hundred.
        let keep = Set(list.map(\.file))
        for name in existing where name.hasSuffix(".jpg") && !keep.contains(name) {
            try? fm.removeItem(at: pictures.appendingPathComponent(name))
        }

        let indexFile = folder.appendingPathComponent(SyncFormat.indexFile)
        let old = (try? Data(contentsOf: indexFile)).flatMap { try? SyncFormat.decoder.decode(PhoneIndex.self, from: $0) }
        if old?.pictures != list {
            let index = PhoneIndex(updatedAt: Date(), pictures: list)
            try? SyncFormat.encoder.encode(index).write(to: indexFile, options: .atomic)
        }
        readyCount = list.count
    }

    /// Cuts a wallpaper to the shape of an iPhone screen, keeping the most eye-catching part, and saves it as a JPEG.
    nonisolated static func makePhoneCopy(from source: URL, to target: URL) -> Bool {
        guard let image = CIImage(contentsOf: source, options: [.applyOrientationProperty: true]) else { return false }
        let extent = image.extent.integral
        guard extent.width > 0, extent.height > 0 else { return false }
        let aspect = CGFloat(SyncFormat.phoneWidth) / CGFloat(SyncFormat.phoneHeight)

        var crop = extent
        if extent.width / extent.height > aspect {
            // Wider than a phone: take a tall slice where the interesting part is.
            let width = (extent.height * aspect).rounded(.down)
            let centre = interestingX(of: source) ?? 0.5
            let x = min(max(extent.minX + centre * extent.width - width / 2, extent.minX), extent.maxX - width)
            crop = CGRect(x: x.rounded(), y: extent.minY, width: width, height: extent.height)
        } else {
            let height = (extent.width / aspect).rounded(.down)
            crop = CGRect(x: extent.minX, y: extent.minY + (extent.height - height) / 2, width: extent.width, height: height)
        }

        var picture = image.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        let scale = CGFloat(SyncFormat.phoneWidth) / crop.width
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
        picture = picture.cropped(to: CGRect(x: 0, y: 0, width: SyncFormat.phoneWidth, height: SyncFormat.phoneHeight))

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
    nonisolated private static func interestingX(of url: URL) -> CGFloat? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        do {
            try VNImageRequestHandler(cgImage: small, options: [:]).perform([request])
        } catch {
            return nil
        }
        guard let boxes = request.results?.first?.salientObjects?.map(\.boundingBox), !boxes.isEmpty else { return nil }
        let union = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        return union.midX
    }
}

// MARK: - The card on the Devices page

struct PhoneSyncCard: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var sync = PhoneSync.shared

    private var status: String {
        if !engine.settings.phoneSync { return "Off. Turn on to use Driftwall on your iPhone." }
        if let problem = sync.problem { return problem }
        if let progress = sync.progress { return "Preparing for iPhone, \(progress.done) of \(progress.total)..." }
        return "On. \(sync.readyCount) wallpapers ready, in iCloud Drive, Driftwall Sync."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "iPhone")
            VStack(alignment: .leading, spacing: 12) {
                SettingRow(title: "Sync with iPhone", detail: status) {
                    Toggle("", isOn: $engine.settings.phoneSync)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                if engine.settings.phoneSync {
                    Divider().overlay(Color.white.opacity(0.08))
                    SettingRow(title: "Sync folder", detail: "Pick this folder in the iPhone app. It uses your own iCloud, so sign in with the same Apple ID on both.") {
                        Button("Show in Finder") { sync.showInFinder() }
                            .buttonStyle(GhostButtonStyle())
                    }
                }
                SettingsNote(text: "Saves a copy of each wallpaper cut to fit an iPhone screen. Change the wallpaper on either one and the other follows: the Mac within a minute, the iPhone when its Shortcuts automation runs.",
                             icon: "iphone")
            }
            .card()
        }
    }
}
