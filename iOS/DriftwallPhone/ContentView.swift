import SwiftUI
import ImageIO

struct ContentView: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            if library.isPaired {
                HomeView()
            } else {
                OnboardingView()
            }
        }
    }
}

// MARK: - Pictures from the phone's own storage

enum Thumbs {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        return c
    }()

    static func image(for id: String, maxPixel: Int) async -> UIImage? {
        let key = "\(id)-\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let url = Storage.url(for: id)
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
        }.value
        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}

struct PictureView: View {
    let id: String
    var maxPixel = 400
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.06))
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: id) { image = await Thumbs.image(for: id, maxPixel: maxPixel) }
    }
}

private var phoneRatio: CGFloat {
    let s = Storage.screenSize
    return CGFloat(s.width) / CGFloat(s.height)
}

// MARK: - First run

struct OnboardingView: View {
    @EnvironmentObject var library: PhoneLibrary
    @State private var scanning = false
    @State private var name = ""
    @State private var link = ""
    @FocusState private var typing: Bool

    private func connect(_ text: String) {
        scanning = false
        Task {
            if await library.pair(text: text, name: name) == false, library.message == nil {
                library.message = "Could not connect."
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Spacer(minLength: 24)
                Image(systemName: "wind").font(.system(size: 38, weight: .semibold)).foregroundStyle(Palette.orange)
                Text("Driftwall").font(.system(size: 40, weight: .bold, design: .rounded))
                Text("Your Mac's wallpapers, cut to fit this iPhone, kept on the phone, and the same wallpaper on both.")
                    .font(.title3).foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 14) {
                    Step(number: 1, text: "On your Mac, open Driftwall, go to Devices and press Add iPhone.")
                    Step(number: 2, text: "Name this phone, then scan the code.")
                    Step(number: 3, text: "Press Allow on the Mac. Nothing goes through iCloud or the internet.")
                }
                .padding(18)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Name of this phone").font(.footnote).foregroundStyle(.secondary)
                    TextField("My iPhone", text: $name)
                        .focused($typing)
                        .textInputAutocapitalization(.words)
                        .padding(14)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Button {
                    typing = false
                    library.message = nil
                    scanning = true
                } label: {
                    Label("Scan the code", systemImage: "qrcode.viewfinder")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(library.syncing)

                if library.syncing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Waiting for the Mac. Press Allow there.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let message = library.message {
                    Text(message).font(.footnote).foregroundStyle(Palette.orange).fixedSize(horizontal: false, vertical: true)
                }

                DisclosureGroup("Camera not working?") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("On the Mac, press Copy link under the code, send it to this phone, and paste it here.")
                            .font(.footnote).foregroundStyle(.secondary)
                        TextField("driftwall://pair?…", text: $link)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("Connect with this link") { connect(link) }
                            .disabled(link.isEmpty)
                    }
                    .padding(.top, 8)
                }
                .font(.footnote)
                .tint(.secondary)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .fullScreenCover(isPresented: $scanning) {
            ZStack(alignment: .topTrailing) {
                CodeScanner { connect($0) }.ignoresSafeArea()
                Button { scanning = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 32)).foregroundStyle(.white.opacity(0.9)).padding(20)
                }
                VStack {
                    Spacer()
                    Text("Point at the code on your Mac")
                        .font(.headline).padding(.horizontal, 18).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 50)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct Step: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.subheadline.bold()).frame(width: 26, height: 26)
                .background(Palette.orange.opacity(0.2), in: Circle())
                .foregroundStyle(Palette.orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var library: PhoneLibrary
    @Environment(\.scenePhase) private var phase
    @State private var lastAuto = Date.distantPast
    @State private var showSettings = false
    @State private var opened: StoredPicture?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    NowCard()
                    statusLine
                    if !library.shortcutAdded { ShortcutCard() }
                    if library.pictures.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).foregroundStyle(.secondary)
                            Text(library.syncing ? "Fetching wallpapers…" : "No wallpapers yet")
                                .font(.headline)
                            Text("Open this app near your Mac and they will arrive.").font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(library.pictures) { picture in
                                Button { opened = picture } label: {
                                    PictureView(id: picture.id, maxPixel: 360)
                                        .aspectRatio(phoneRatio, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(alignment: .topTrailing) {
                                            if picture.liked {
                                                Image(systemName: "heart.fill").font(.caption).foregroundStyle(Palette.orange).padding(6)
                                            }
                                        }
                                        .overlay {
                                            if picture.id == library.state.currentID {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.orange, lineWidth: 2)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .refreshable { await library.sync() }
            .navigationTitle("Driftwall")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $opened) { picture in DetailView(picture: picture) }
        }
        .onAppear { auto() }
        .onChange(of: phase) { _, new in if new == .active { auto() } }
    }

    private func auto() {
        guard Date().timeIntervalSince(lastAuto) > 60 else { return }
        lastAuto = Date()
        library.reload()
        Task { await library.sync() }
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            if library.syncing {
                ProgressView().controlSize(.small)
                if let p = library.progress, p.total > 0 {
                    Text("Fetching \(p.done) of \(p.total)").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Looking for your Mac…").font(.footnote).foregroundStyle(.secondary)
                }
            } else if let message = library.message {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.orange)
                Text(message).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if let synced = library.state.syncedAt {
                Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                Text("Synced \(synced.formatted(.relative(presentation: .named))) with \(library.mac?.name ?? "your Mac")")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct NowCard: View {
    @EnvironmentObject var library: PhoneLibrary

    private var caption: String {
        let who = library.state.currentBy == "phone" ? "this phone" : (library.mac?.name ?? "your Mac")
        return "Chosen on \(who)"
    }

    var body: some View {
        VStack(spacing: 14) {
            if let current = library.current {
                PictureView(id: current.id, maxPixel: 900)
                    .aspectRatio(phoneRatio, contentMode: .fit)
                    .frame(maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 10)
                Text(caption).font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button {
                        library.runShortcut()
                    } label: {
                        Label("Set wallpaper", systemImage: "iphone.gen3").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        if let next = library.next() { library.choose(next) }
                    } label: {
                        Label("Next", systemImage: "forward.fill").padding(.vertical, 6).padding(.horizontal, 6)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.white.opacity(0.06))
                    .aspectRatio(phoneRatio, contentMode: .fit).frame(maxHeight: 300)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shown until the person says the shortcut is added. Apple shows its own confirmation, so this is one tap plus one.
struct ShortcutCard: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("One last step", systemImage: "wand.and.stars").font(.headline)
            Text("iPhone only lets Shortcuts change the wallpaper. Add the ready-made Driftwall shortcut, then confirm it in the screen Apple shows.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button { library.installShortcut() } label: {
                    Text("Add the shortcut").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                Button("Done") { library.markShortcutAdded(true) }
                    .buttonStyle(.bordered).padding(.vertical, 6)
            }
        }
        .padding(18)
        .background(Palette.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Palette.orange.opacity(0.3)))
    }
}

// MARK: - One picture

struct DetailView: View {
    @EnvironmentObject var library: PhoneLibrary
    @Environment(\.dismiss) private var dismiss
    let picture: StoredPicture

    private var liked: Bool { library.pictures.first { $0.id == picture.id }?.liked ?? picture.liked }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(spacing: 18) {
                PictureView(id: picture.id, maxPixel: 1200)
                    .aspectRatio(phoneRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 10)
                    .padding(.top, 24)
                HStack(spacing: 12) {
                    Button {
                        library.choose(picture)
                        dismiss()
                        library.runShortcut()
                    } label: {
                        Label("Use as wallpaper", systemImage: "iphone.gen3").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { library.toggleLike(picture) } label: {
                        Image(systemName: liked ? "heart.fill" : "heart").padding(.vertical, 6).padding(.horizontal, 6)
                    }
                    .buttonStyle(.bordered)
                }
                Button("Close") { dismiss() }.font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .presentationDetents([.large])
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var library: PhoneLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var confirmForget = false

    var body: some View {
        NavigationStack {
            Form {
                Section("This phone") {
                    TextField("Name", text: $name)
                        .onSubmit { library.rename(name) }
                    let size = Storage.screenSize
                    LabeledContent("Screen", value: "\(size.width) × \(size.height)")
                    LabeledContent("Stored on phone", value: library.storageText)
                    Picker("Keep", selection: Binding(get: { library.keepCount }, set: { library.setKeepCount($0) })) {
                        ForEach([20, 40, 80, 150], id: \.self) { Text("\($0) wallpapers").tag($0) }
                    }
                    Text("Wallpapers live in this app, not in iCloud, and are left out of backups.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Your Mac") {
                    LabeledContent("Connected to", value: library.mac?.name ?? "—")
                    if let synced = library.state.syncedAt {
                        LabeledContent("Last synced", value: synced.formatted(.relative(presentation: .named)))
                    }
                    Button {
                        Task { await library.sync() }
                    } label: {
                        HStack { Text("Sync now"); Spacer(); if library.syncing { ProgressView() } }
                    }
                    if let message = library.message {
                        Text(message).font(.footnote).foregroundStyle(Palette.orange)
                    }
                }

                Section {
                    Button("Add the Driftwall shortcut") { library.installShortcut() }
                    Button("Open Shortcuts") { library.openShortcuts() }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("To change the wallpaper by itself, add an automation once. Apple does not let an app do this for you.")
                        Text("1. In Shortcuts, tap Automation, then +, then Time of Day.")
                        Text("2. Choose a time, tap Next, then Add Action and pick Run Shortcut, then Driftwall.")
                        Text("3. Tap Next, turn off Ask Before Running, and Done.")
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Wallpaper shortcut") }

                Section {
                    Button("Forget this Mac", role: .destructive) { confirmForget = true }
                } footer: {
                    Text("Removes the wallpapers from this phone. Also press Unpair on the Mac.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { library.rename(name); dismiss() } } }
            .onAppear { name = library.phoneName }
            .confirmationDialog("Forget this Mac?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget and remove wallpapers", role: .destructive) { library.forgetMac(); dismiss() }
            }
        }
        .presentationDetents([.large])
    }
}
