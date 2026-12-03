import SwiftUI
import ImageIO

struct ContentView: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        // The glow is the root's background: it never changes the size of the pages
        // (as a ZStack sibling it did, which pushed the pages under the status bar and bar off the screen).
        Group {
            if library.isPaired {
                MainTabs()   // the glow behind it (below) shows through the pages
            } else {
                OnboardingView()
            }
        }
        // Behind everything: anything a page's own glow does not reach (the strip under the tab bar) shows this one.
        .background { Ambient(kind: .rootGlow) }
        .background { DebugProbe() }
        // .overlay(alignment: .top) { DebugPanel() }   // switch back on to get the layer switches again
    }
}

// MARK: - TEMPORARY: finding the bottom strip

/// Switches for every layer that could paint the strip. Nothing is changed until you switch something.
final class DebugSwitches: ObservableObject {
    static let shared = DebugSwitches()

    enum Layer: String, CaseIterable, Identifiable {
        case appBackdrop = "App backdrop (SwiftUI gradient)"
        case rootGlow = "Root glow (SwiftUI, behind everything)"
        case pageGlow = "Page glow (SwiftUI, each page)"
        case windowColour = "Window colour (UIKit navy)"
        var id: String { rawValue }
    }

    struct Row: Identifiable {
        let id: ObjectIdentifier
        let title: String
        weak var view: UIView?
        let original: UIColor
        var cleared = false
    }

    @Published var hidden: Set<Layer> = []
    @Published var rows: [Row] = []

    func visible(_ layer: Layer) -> Bool { !hidden.contains(layer) }

    func setLayer(_ layer: Layer, shown: Bool) {
        if shown { hidden.remove(layer) } else { hidden.insert(layer) }
    }

    func setCleared(_ id: ObjectIdentifier, _ on: Bool) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[i].cleared = on
        if let view = rows[i].view { view.backgroundColor = on ? .clear : rows[i].original }
    }

    func setAllCleared(_ on: Bool) {
        for row in rows { setCleared(row.id, on) }
    }
}

struct AppBackdrop: View {
    @ObservedObject private var debug = DebugSwitches.shared

    var body: some View {
        if debug.visible(.appBackdrop) { Palette.background.ignoresSafeArea() } else { Color.clear }
    }
}

/// Looks through the UIKit views under the app and lists every one that reaches the bottom edge and has a
/// background colour. A row switched on is made see-through (and kept so, because the system repaints it).
struct DebugProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> ProbeView { ProbeView() }
    func updateUIView(_ view: ProbeView, context: Context) { DispatchQueue.main.async { view.scan() } }

    final class ProbeView: UIView {
        private var timer: Timer?
        private let navy = UIColor(red: 0.035, green: 0.065, blue: 0.115, alpha: 1)

        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            timer?.invalidate()
            guard window != nil else { return }
            scan()
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.scan() }
        }

        func scan() {
            guard let window else { return }
            let debug = DebugSwitches.shared
            window.backgroundColor = debug.visible(.windowColour) ? navy : nil

            var found: [DebugSwitches.Row] = []
            collect(window, in: window, depth: 0, into: &found)

            var rows = debug.rows.filter { $0.view != nil }
            for new in found where !rows.contains(where: { $0.id == new.id }) { rows.append(new) }
            for row in rows where row.cleared { row.view?.backgroundColor = .clear }   // the system repaints them
            if rows.count != debug.rows.count || zip(rows, debug.rows).contains(where: { $0.id != $1.id }) {
                debug.rows = rows
            }
        }

        private func collect(_ view: UIView, in window: UIWindow, depth: Int, into rows: inout [DebugSwitches.Row]) {
            for sub in view.subviews {
                if sub === self { continue }
                if sub is UILabel || sub is UIImageView || sub is UIControl || sub is UIVisualEffectView { continue }
                let f = sub.convert(sub.bounds, to: window)
                if f.height >= 20, f.maxY >= window.bounds.maxY - 1, let c = sub.backgroundColor {
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    if c.getRed(&r, green: &g, blue: &b, alpha: &a), a > 0.01, rows.count < 24 {
                        let title = "\(short(sub)) < \(sub.superview.map(short) ?? "-")  y\(Int(f.minY))-\(Int(f.maxY))  \(String(format: "%.2f,%.2f,%.2f,%.2f", r, g, b, a))"
                        // The current colour is not the original if the row is already cleared, so keep the first one seen.
                        // The tab controller's container and each page's hosting view are the two that paint the strip.
                        let culprit = isCulprit(sub, parent: view) && a > 0.5 && max(r, g, b) < 0.12
                        rows.append(DebugSwitches.Row(id: ObjectIdentifier(sub), title: title, view: sub, original: c, cleared: culprit))
                    }
                }
                collect(sub, in: window, depth: depth + 1, into: &rows)
            }
        }

        private func isCulprit(_ view: UIView, parent: UIView) -> Bool {
            let name = String(describing: type(of: view))
            let parentName = String(describing: type(of: parent))
            return name.contains("UILayoutContainerView")
                || (name.contains("HostingView") && parentName.contains("UIViewControllerWrapperView"))
        }

        private func short(_ view: UIView) -> String {
            String(describing: type(of: view)).split(separator: "<").first.map(String.init) ?? "?"
        }
    }
}

/// The switches. Tap "debug" to open it. ON for a SwiftUI layer means shown; ON for a UIKit view means
/// made see-through. Start from how the strip looks now and change one thing at a time.
struct DebugPanel: View {
    @ObservedObject private var debug = DebugSwitches.shared
    @State private var open = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Button { open.toggle() } label: {
                Text(open ? "debug  (close)" : "debug")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.yellow, in: Capsule()).foregroundStyle(.black)
            }
            if open {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("SwiftUI layers (on = shown)").font(.system(size: 10, weight: .bold, design: .monospaced))
                        ForEach(DebugSwitches.Layer.allCases) { layer in
                            Toggle(isOn: Binding(get: { debug.visible(layer) }, set: { debug.setLayer(layer, shown: $0) })) {
                                Text(layer.rawValue).font(.system(size: 10, design: .monospaced))
                            }
                        }
                        Divider()
                        HStack {
                            Text("UIKit views at the bottom edge (on = see-through)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                            Spacer()
                        }
                        HStack(spacing: 8) {
                            Button("all on") { debug.setAllCleared(true) }
                            Button("all off") { debug.setAllCleared(false) }
                        }
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        ForEach(Array(debug.rows.enumerated()), id: \.element.id) { index, row in
                            Toggle(isOn: Binding(get: { row.cleared }, set: { debug.setCleared(row.id, $0) })) {
                                Text("\(index + 1). \(row.title)").font(.system(size: 9, design: .monospaced))
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 360)
                .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
            }
        }
        .padding(.top, 50).padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - Look

extension View {
    /// Frosted glass with a thin bright edge.
    func glass(_ radius: CGFloat = 22) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}

/// The wallpaper on show, blown up and blurred into a soft glow.
/// Use it as a page's `.background { Ambient() }`, never as a ZStack sibling: its picture would stretch the layout.
struct Ambient: View {
    @EnvironmentObject var library: PhoneLibrary
    @ObservedObject private var debug = DebugSwitches.shared
    var kind: DebugSwitches.Layer = .pageGlow

    var body: some View {
        if debug.visible(kind) { glow } else { Color.clear }
    }

    private var glow: some View {
        ZStack {
            Palette.background
            if let id = library.current?.id, library.isPaired {
                PictureView(id: id, maxPixel: 120)
                    .scaleEffect(1.7)
                    .blur(radius: 60)
                    .opacity(0.6)
                    .id(id)
                    .transition(.opacity)
            }
            Circle().fill(Palette.orange.opacity(0.2)).frame(width: 300, height: 300).blur(radius: 80)
                .offset(x: 110, y: -230)
            Circle().fill(Palette.teal.opacity(0.4)).frame(width: 340, height: 340).blur(radius: 90)
                .offset(x: -120, y: 260)
            LinearGradient(colors: [.black.opacity(0.30), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
        }
        .clipped()   // the blown-up picture must not paint outside the glow's own frame, without the gradient on top
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.9), value: library.current?.id)
    }
}

struct GlowButton: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .headline).foregroundStyle(.black)
            .padding(.vertical, compact ? 11 : 16).frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [Palette.orange, Color(red: 1, green: 0.36, blue: 0.32)],
                                       startPoint: .leading, endPoint: .trailing), in: Capsule())
            .shadow(color: Palette.orange.opacity(0.5), radius: 18, y: 8)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25), value: configuration.isPressed)
    }
}

struct GlassButton: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .headline).foregroundStyle(.white)
            .padding(.vertical, compact ? 11 : 16).padding(.horizontal, compact ? 16 : 22)
            .glass(30)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25), value: configuration.isPressed)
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
                Image(systemName: "wind").font(.system(size: 40, weight: .semibold)).foregroundStyle(Palette.orange)
                    .shadow(color: Palette.orange.opacity(0.6), radius: 14)
                Text("Driftwall").font(.system(size: 46, weight: .bold, design: .rounded))
                Text("Your Mac's wallpapers, cut to fit this iPhone, kept on the phone, and the same wallpaper on both.")
                    .font(.title3).foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 14) {
                    Step(number: 1, text: "On your Mac, open Driftwall, go to Devices and press Add iPhone.")
                    Step(number: 2, text: "Name this phone, then scan the code.")
                    Step(number: 3, text: "Press Allow on the Mac. Nothing goes through iCloud or the internet.")
                }
                .padding(18)
                .glass(24)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Name of this phone").font(.footnote).foregroundStyle(.secondary)
                    TextField("My iPhone", text: $name)
                        .focused($typing)
                        .textInputAutocapitalization(.words)
                        .padding(14)
                        .glass(16)
                }

                Button {
                    typing = false
                    library.message = nil
                    scanning = true
                } label: {
                    Label("Scan the code", systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(GlowButton())
                .disabled(library.syncing)
                .opacity(library.syncing ? 0.5 : 1)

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
                            .glass(14)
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

// MARK: - Tabs

enum AppTab: String, CaseIterable, Identifiable {
    case now, library, settings
    var id: String { rawValue }
    var title: String {
        switch self { case .now: return "Now"; case .library: return "Library"; case .settings: return "Settings" }
    }
    var icon: String {
        switch self { case .now: return "sparkles"; case .library: return "square.grid.2x2"; case .settings: return "slider.horizontal.3" }
    }
}

struct MainTabs: View {
    @EnvironmentObject var library: PhoneLibrary
    @Environment(\.scenePhase) private var phase
    @State private var lastAuto = Date.distantPast
    @State private var tab: AppTab = .now
    @State private var libraryPath: [StoredPicture] = []

    var body: some View {
        // The system tab bar. The glow comes from the root behind it (see ContentView): a glow drawn per page left a strip at the bottom.
        TabView(selection: $tab) {
            NowScreen()
                .tabItem { Label(AppTab.now.title, systemImage: AppTab.now.icon) }
                .tag(AppTab.now)
            LibraryScreen(path: $libraryPath)
                // The picture page needs the room for its own buttons.
                .toolbar(libraryPath.isEmpty ? .visible : .hidden, for: .tabBar)
                .tabItem { Label(AppTab.library.title, systemImage: AppTab.library.icon) }
                .tag(AppTab.library)
            SettingsView()
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.icon) }
                .tag(AppTab.settings)
        }
        .tint(Palette.orange)
        .onAppear { auto() }
        .onChange(of: phase) { _, new in if new == .active { auto() } }
    }

    private func auto() {
        guard Date().timeIntervalSince(lastAuto) > 60 else { return }
        lastAuto = Date()
        library.reload()
        Task { await library.sync() }
    }
}

struct SyncStatus: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        HStack(spacing: 8) {
            if library.syncing {
                ProgressView().controlSize(.small)
                if let p = library.progress, p.total > 0 {
                    Text("Fetching \(p.done) of \(p.total)")
                } else {
                    Text("Looking for your Mac…")
                }
            } else if let message = library.message {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.orange)
                Text(message).fixedSize(horizontal: false, vertical: true)
            } else if let synced = library.state.syncedAt {
                Image(systemName: "checkmark.circle").foregroundStyle(Palette.orange)
                Text("Synced \(synced.formatted(.relative(presentation: .named)))")
            }
            Spacer(minLength: 0)
        }
        .font(.footnote).foregroundStyle(.white.opacity(0.6))
        .padding(.horizontal, 4)
    }
}

// MARK: - Now

struct NowScreen: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Driftwall").font(.system(size: 36, weight: .bold, design: .rounded))
                        Text(library.mac.map { "Linked to \($0.name)" } ?? "Not linked")
                            .font(.footnote).foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.top, 8)
                    NowCard()
                    SyncStatus()
                    if !library.shortcutAdded { ShortcutCard() }
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .refreshable { await library.sync() }
        }
    }
}

// MARK: - Library

struct LibraryScreen: View {
    @EnvironmentObject var library: PhoneLibrary
    @Binding var path: [StoredPicture]
    @State private var onlyHearts = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    private var shown: [StoredPicture] {
        onlyHearts ? library.pictures.filter { $0.liked } : library.pictures
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Library").font(.system(size: 36, weight: .bold, design: .rounded))
                            Spacer()
                            Text("\(library.pictures.count) on this phone").font(.footnote).foregroundStyle(.white.opacity(0.55))
                        }
                        .padding(.top, 8)

                        HStack(spacing: 8) {
                            chip("All", on: !onlyHearts) { onlyHearts = false }
                            chip("Hearts", on: onlyHearts, icon: "heart.fill") { onlyHearts = true }
                            Spacer()
                        }

                        if shown.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: onlyHearts ? "heart" : "photo.on.rectangle.angled")
                                    .font(.largeTitle).foregroundStyle(.secondary)
                                Text(onlyHearts ? "No hearts yet" : (library.syncing ? "Fetching wallpapers…" : "No wallpapers yet"))
                                    .font(.headline)
                                Text(onlyHearts ? "Heart a wallpaper to keep it close." : "Open this app near your Mac and they will arrive.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 40).glass(24)
                        } else {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(shown) { picture in
                                    let isCurrent = picture.id == library.state.currentID
                                    NavigationLink(value: picture) {
                                        PictureView(id: picture.id, maxPixel: 360)
                                            .aspectRatio(phoneRatio, contentMode: .fit)
                                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .strokeBorder(isCurrent ? Palette.orange : Color.white.opacity(0.12), lineWidth: isCurrent ? 2.5 : 1))
                                            .shadow(color: isCurrent ? Palette.orange.opacity(0.45) : .black.opacity(0.35), radius: isCurrent ? 14 : 8, y: 5)
                                            .overlay(alignment: .topTrailing) {
                                                if picture.liked {
                                                    Image(systemName: "heart.fill").font(.caption2).foregroundStyle(Palette.orange)
                                                        .padding(6).background(.ultraThinMaterial, in: Circle()).padding(6)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
                .refreshable { await library.sync() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .background { Ambient() }   // inside the stack: the stack paints an opaque background of its own
            .navigationDestination(for: StoredPicture.self) { picture in
                DetailView(picture: picture)
            }
        }
    }

    private func chip(_ title: String, on: Bool, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(on ? Color.black : .white)
            .background(on ? Palette.orange : Color.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct NowCard: View {
    @EnvironmentObject var library: PhoneLibrary

    private var caption: String {
        if let shown = library.shown, shown.id != library.current?.id { return "Next up, not set yet" }
        let who = library.state.currentBy == "phone" ? "this phone" : (library.mac?.name ?? "your Mac")
        return "Chosen on \(who)"
    }

    var body: some View {
        VStack(spacing: 18) {
            if let shown = library.shown {
                PictureView(id: shown.id, maxPixel: 900)
                    .frame(maxWidth: .infinity)
                    .frame(height: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 42, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 42, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5))
                    .background {
                        RoundedRectangle(cornerRadius: 42, style: .continuous)
                            .fill(Palette.orange.opacity(0.5)).blur(radius: 38).scaleEffect(0.92).offset(y: 14)
                    }
                    .id(shown.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                Text(caption)
                    .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 14).padding(.vertical, 7).glass(20)
                // Picking a place only selects it; the buttons below do the work.
                TargetPicker()
                HStack(spacing: 12) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        library.apply(shown)
                    } label: {
                        Label(library.actionTitle, systemImage: library.target.icon)
                    }
                    .buttonStyle(GlowButton(compact: true))
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.easeInOut(duration: 0.4)) { library.showNext() }
                    } label: {
                        Label("Next", systemImage: "forward.fill")
                    }
                    .buttonStyle(GlassButton(compact: true))
                }
            } else {
                RoundedRectangle(cornerRadius: 42, style: .continuous).fill(Color.white.opacity(0.06))
                    .aspectRatio(phoneRatio, contentMode: .fit).frame(maxHeight: 320)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.5), value: library.shown?.id)
    }
}

/// Shown until the person says the shortcut is added. Apple shows its own confirmation, so this is one tap plus one.
struct ShortcutCard: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("One last step", systemImage: "wand.and.stars").font(.headline).foregroundStyle(Palette.orange)
            Text("iPhone only lets Shortcuts change the wallpaper. Add the ready-made Driftwall shortcut, then confirm it in the screen Apple shows.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button { library.installShortcut() } label: { Text("Add the shortcut") }
                    .buttonStyle(GlowButton())
                Button("Done") { library.markShortcutAdded(true) }
                    .buttonStyle(GlassButton())
            }
        }
        .padding(18)
        .glass(26)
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
            VStack(spacing: 18) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").font(.headline).foregroundStyle(.white)
                            .frame(width: 44, height: 44).glass(22)
                    }
                    Spacer()
                }
                PictureView(id: picture.id, maxPixel: 1200)
                    .aspectRatio(phoneRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 12) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        library.apply(picture)
                    } label: {
                        Label(library.actionTitle, systemImage: library.target.icon)
                    }
                    .buttonStyle(GlowButton())
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        library.toggleLike(picture)
                    } label: {
                        Image(systemName: liked ? "heart.fill" : "heart").foregroundStyle(liked ? Palette.orange : .white)
                    }
                    .buttonStyle(GlassButton())
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .background { Ambient() }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Settings

/// Phone, Mac or both: where a change of wallpaper lands.
struct TargetPicker: View {
    @EnvironmentObject var library: PhoneLibrary
    @Namespace private var slide
    /// Called after a place is picked. Without it the picker only changes the setting.
    var onPick: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WallpaperTarget.allCases, id: \.self) { option in
                let selected = library.target == option
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { library.setTarget(option) }
                    onPick?()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: option.icon)
                        Text(option.title).lineLimit(1)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .foregroundStyle(selected ? Color.black : Color.white.opacity(0.85))
                    .background {
                        if selected { Capsule().fill(Palette.orange).matchedGeometryEffect(id: "pill", in: slide) }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.black.opacity(0.25), in: Capsule())
    }
}

struct Panel<Content: View>: View {
    let title: String
    var icon: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).foregroundStyle(Palette.orange) }
                Text(title).font(.headline)
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(26)
    }
}

struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.white.opacity(0.65))
            Spacer()
            Text(value).fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

struct SettingsView: View {
    @EnvironmentObject var library: PhoneLibrary
    @State private var name = ""
    @State private var storage = ""
    @State private var confirmForget = false

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Text("Settings").font(.system(size: 34, weight: .bold, design: .rounded))
                        Spacer()
                    }
                    .padding(.top, 8)

                    Panel(title: "This phone", icon: "iphone") {
                        TextField("Name", text: $name)
                            .padding(12).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onSubmit { library.rename(name) }
                        let size = Storage.screenSize
                        InfoRow(title: "Screen", value: "\(size.width) × \(size.height)")
                        InfoRow(title: "Stored on phone", value: storage)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Keep on this phone").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                            HStack(spacing: 8) {
                                ForEach([20, 40, 80, 150], id: \.self) { count in
                                    let on = library.keepCount == count
                                    Button { library.setKeepCount(count) } label: {
                                        Text("\(count)").font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                                            .foregroundStyle(on ? Color.black : .white)
                                            .background(on ? Palette.orange : Color.black.opacity(0.25), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        note("Wallpapers live in this app, not in iCloud, and are left out of backups.")
                    }

                    Panel(title: "Your Mac", icon: "laptopcomputer") {
                        InfoRow(title: "Linked to", value: library.mac?.name ?? "None")
                        if let synced = library.state.syncedAt {
                            InfoRow(title: "Last synced", value: synced.formatted(.relative(presentation: .named)))
                        }
                        Button { Task { await library.sync() } } label: {
                            HStack(spacing: 8) {
                                if library.syncing { ProgressView() }
                                Text(library.syncing ? "Syncing…" : "Sync now")
                            }
                        }
                        .buttonStyle(GlassButton())
                        .disabled(library.syncing)
                        if let message = library.message {
                            Text(message).font(.footnote).foregroundStyle(Palette.orange).fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Panel(title: "Wallpaper shortcut", icon: "wand.and.stars") {
                        note("iPhone only lets the Shortcuts app change the wallpaper, so Set wallpaper runs a small shortcut called “\(Config.shortcutName)”.")
                        HStack(spacing: 12) {
                            Button { library.installShortcut() } label: { Text("Add the shortcut") }
                                .buttonStyle(GlowButton())
                            Button { library.openShortcuts() } label: { Image(systemName: "arrow.up.forward.app") }
                                .buttonStyle(GlassButton())
                        }
                        Divider().overlay(Color.white.opacity(0.12))
                        Text("To change it by itself").font(.subheadline.weight(.semibold))
                        note("In Shortcuts: Automation, then +, then Time of Day. Pick a time, add Run Shortcut, choose Driftwall, and turn off Ask Before Running. Apple does not allow an app to create this for you.")
                    }

                    Button("Forget this Mac", role: .destructive) { confirmForget = true }
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 8)
                    note("Removes the wallpapers from this phone. Also press Unpair on the Mac.")
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            name = library.phoneName
            storage = library.storageText
        }
        .onChange(of: library.syncing) { _, busy in if !busy { storage = library.storageText } }
        .onDisappear { library.rename(name) }
        .confirmationDialog("Forget this Mac?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget and remove wallpapers", role: .destructive) { library.forgetMac() }
        }
    }
}
