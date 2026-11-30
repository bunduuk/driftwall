import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case now = "Now", library = "Library", styles = "Styles", create = "Create", devices = "Devices", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .now: return "sparkles.tv"
        case .library: return "square.grid.2x2"
        case .styles: return "paintpalette"
        case .create: return "wand.and.stars"
        case .devices: return "macbook.and.iphone"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// What is open large on top of the main window.
enum Expanded {
    case local(String)
    case remote(Wallhaven.Item)
    case generated(GeneratedItem)

    var key: String {
        switch self {
        case .local(let id): return "l-" + id
        case .remote(let item): return "r-" + item.id
        case .generated(let item): return "g-" + item.id
        }
    }
}

@MainActor
final class Navigation: ObservableObject {
    static let shared = Navigation()
    @Published var page: Page = .now
    @Published var expanded: Expanded?
    @Published var open = false
    @Published var controlsVisible = false
    @Published var libraryFilter: LibraryFilter = .all
    @Published var selectMine = false
    @Published var toast: String?
    @Published var toastUndo: String?
    private var toastAction: (() -> Void)?
    private var toastToken = 0
    var expandOrigin: CGRect?
    var expandRadius: CGFloat = 18      // corner radius of the small version the picture grows from
    private var closeToken = 0

    /// A short message at the bottom of the window.
    func showToast(_ text: String, undo: String? = nil, action: (() -> Void)? = nil) {
        toastToken += 1
        let token = toastToken
        toastAction = action
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            toast = text
            toastUndo = action == nil ? nil : (undo ?? "Undo")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 2.4 : 6)) {
            if self.toastToken == token {
                withAnimation(.easeOut(duration: 0.25)) { self.toast = nil; self.toastUndo = nil }
            }
        }
    }

    /// Runs what the toast's button offers, such as Undo.
    func runToastAction() {
        let action = toastAction
        toastAction = nil
        toastToken += 1
        withAnimation(.easeOut(duration: 0.25)) { toast = nil; toastUndo = nil }
        action?()
    }

    /// Opens a picture large. It grows out of `origin`, where the small version sits.
    func expand(_ item: Expanded, from origin: CGRect? = nil, radius: CGFloat = 18) {
        closeToken += 1
        expandRadius = radius
        expandOrigin = (origin?.isEmpty == false) ? origin : nil
        open = false
        controlsVisible = false
        expanded = item
        DispatchQueue.main.async { self.open = true }
        // The buttons fade in once the card has finished growing, so they never get squashed.
        let token = closeToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if self.closeToken == token && self.open {
                withAnimation(.easeOut(duration: 0.2)) { self.controlsVisible = true }
            }
        }
    }

    /// Shrinks the picture back to where it came from.
    func collapse() {
        guard expanded != nil, open else { return }
        // The buttons vanish in their own update, before the card starts to shrink,
        // so they are never left floating while it moves.
        controlsVisible = false
        closeToken += 1
        let token = closeToken
        DispatchQueue.main.async { self.open = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if self.closeToken == token { self.expanded = nil }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var nav = Navigation.shared

    var body: some View {
        ZStack {
            FluidBackground()
            HStack(spacing: 0) {
                Sidebar()
                    .frame(width: 222)
                    .padding(12)
                Group {
                    switch nav.page {
                    case .now: NowPage()
                    case .library: LibraryPage()
                    case .styles: StylesPage()
                    case .create: CreatePage()
                    case .devices: DevicesPage()
                    case .settings: SettingsPage()
                    }
                }
                .id(nav.page)
                .transition(.opacity.combined(with: .offset(y: 10)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: nav.page)

            if let expanded = nav.expanded {
                ExpandedLayer(expanded: expanded)
                    .zIndex(10)
            }

            if !engine.settings.onboarded {
                WelcomeView()
                    .zIndex(15)
                    .transition(.opacity)
            }

            if let toast = nav.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 14) {
                        Label(toast, systemImage: "checkmark.circle.fill")
                            .font(Typo.bodyStrong)
                        if let undo = nav.toastUndo {
                            Button(undo) { nav.runToastAction() }
                                .buttonStyle(.plain)
                                .font(Typo.bodyStrong)
                                .foregroundColor(Theme.orange)
                        }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .glass(Capsule())
                    .padding(.bottom, 28)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(nav.toastUndo != nil)
                .zIndex(18)
            }

            TipOverlay().zIndex(20)
        }
        .animation(.easeInOut(duration: 0.3), value: engine.settings.onboarded)
        .coordinateSpace(name: appSpace)
        .liveFrame(FrameBox.root)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            ImageDrop.load(providers) { ImageDrop.report($0) }
            return true
        }
        .font(Typo.body)
        .foregroundColor(Theme.text)
        .frame(minWidth: 980, minHeight: 640)
    }
}

struct Sidebar: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var nav = Navigation.shared
    @ObservedObject private var household = Household.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 38, height: 38)
                Text("Driftwall")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
            }
            .padding(.top, 40)
            .padding(.horizontal, 12)
            .padding(.bottom, 18)

            ForEach(Page.allCases) { page in
                SidebarItem(page: page, selected: nav.page == page,
                            badge: page == .devices ? household.incoming.count : 0) {
                    nav.page = page
                }
            }

            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                Text(engine.status)
                    .font(Typo.small)
                    .foregroundColor(Theme.text2)
                    .lineLimit(2)
                Button {
                    Task { await engine.next() }
                } label: {
                    Label("Next wallpaper", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(12)
        }
        .padding(6)
        .frame(maxHeight: .infinity)
        .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

struct SidebarItem: View {
    let page: Page
    let selected: Bool
    let badge: Int
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.icon)
                    .frame(width: 22)
                Text(page.rawValue)
                    .font(.system(size: 14, weight: .medium))
                Spacer()
                if badge > 0 {
                    Text("\(badge)")
                        .font(Typo.label)
                        .foregroundColor(Theme.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                }
            }
            .foregroundColor(selected ? Theme.orange : Color.white.opacity(0.78))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(selected ? Theme.orange.opacity(0.2) : (hover ? Color.white.opacity(0.07) : Color.clear), in: Capsule())
            .contentShape(Capsule())
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.18), value: hover)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
    }
}

// MARK: - Now

struct NowPage: View {
    @EnvironmentObject var engine: Engine
    @State private var hero: NSImage?
    @State private var heroBox = FrameBox()
    @ObservedObject private var nav = Navigation.shared

    private var heroLifted: Bool { current.map { nav.expanded?.key == "l-" + $0.id } ?? false }
    private var current: LibraryEntry? { engine.entries.first { $0.id == engine.currentID } }
    private var visible: [LibraryEntry] { engine.entries.filter { !$0.disliked } }
    private var recent: [LibraryEntry] { Array(visible.sorted { $0.addedAt > $1.addedAt }.prefix(10)) }
    private var favourites: [LibraryEntry] { visible.filter { $0.liked == true } }

    var body: some View {
        PageScaffold {
            PageHeader(title: "Now showing", subtitle: engine.status)
            UpdateBanner()
            heroCard
            statsRow
            mixCard
            WallStrip(title: "Fresh in your library", entries: recent,
                      icon: "sparkles", emptyTitle: "New wallpapers land here",
                      emptyDetail: "Driftwall is fetching them. They appear as soon as they are ready.")
            WallStrip(title: "Your favourites", entries: favourites,
                      icon: "heart", emptyTitle: "No favourites yet",
                      emptyDetail: "Tap the heart on a wallpaper to keep it forever.")
        }
        .task(id: engine.currentID) {
            guard let entry = current else { hero = nil; return }
            hero = await Thumbnails.load(engine.url(for: entry), maxPixel: 1800)
        }
    }

    private var heroCard: some View {
        ZStack(alignment: .bottomLeading) {
            if let hero {
                Image(nsImage: hero)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 360)
                    .clipped()
                    .allowsHitTesting(false)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(visible.isEmpty ? "Fetching your first wallpapers..." : "Nothing on screen yet")
                        .foregroundColor(Theme.text2)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 360)
                .background(Color.white.opacity(0.05))
            }

            LinearGradient(colors: [.clear, Color.black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)

            // Click anywhere on the picture to see it large.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { if let entry = current { Navigation.shared.expand(.local(entry.id), from: heroBox.frame, radius: 28) } }

            HStack(spacing: 10) {
                Button {
                    Task { await engine.next() }
                } label: {
                    Label("Next", systemImage: "arrow.right")
                }
                .buttonStyle(PrimaryButtonStyle())
                .tip("Next wallpaper")

                if let entry = current {
                    Button { engine.toggleLike(entry) } label: {
                        Image(systemName: entry.liked == true ? "heart.fill" : "heart")
                            .foregroundColor(entry.liked == true ? .red : .white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("Keep forever")

                    Button { engine.dislikeCurrent() } label: {
                        Image(systemName: "hand.thumbsdown").foregroundColor(.white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("Dislike and skip")

                    Button { Household.shared.share(entry) } label: {
                        Image(systemName: "person.2").foregroundColor(.white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("Share with your household")
                }

                Button { engine.settings.paused.toggle() } label: {
                    Image(systemName: engine.settings.paused ? "play.fill" : "pause.fill").foregroundColor(.white)
                }
                .buttonStyle(IconButtonStyle())
                .tip(engine.settings.paused ? "Resume changing" : "Pause changing")

                Spacer()

                if let entry = current {
                    Button { Navigation.shared.expand(.local(entry.id), from: heroBox.frame, radius: 28) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundColor(.white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("View it large")
                }
            }
            .padding(18)
        }
        .frame(height: 360)
        .liveFrame(heroBox)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
        .opacity(heroLifted ? 0 : 1)
        .animation(nil, value: heroLifted)
    }

    private var statsRow: some View {
        HStack(spacing: 14) {
            StatCard(title: "Wallpapers", value: "\(visible.count)",
                     detail: "\(engine.unseenCount) not shown yet")
            VStack(alignment: .leading, spacing: 8) {
                Text("STORAGE").font(Typo.label).foregroundColor(Theme.text2).tracking(1)
                Text(String(format: "%.1f of %.0f GB", engine.usedGB, engine.settings.storageLimitGB))
                    .font(Typo.stat)
                ProgressView(value: min(engine.usedGB, engine.settings.storageLimitGB),
                             total: max(1, engine.settings.storageLimitGB))
                    .tint(Theme.orange)
            }
            .card()
            StatCard(title: "Changes", value: "Every \(intervalLabel(engine.settings.intervalMinutes))",
                     detail: engine.settings.changeOnPlugIn ? "and when the charger connects" : "charger trigger off")
        }
    }

    private var mixCard: some View {
        let active = engine.allStyles.filter { engine.settings.enabledStyles.contains($0.id) }
        let total = max(0.001, active.reduce(0.0) { $0 + engine.effectiveWeight($1) })
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Your mix")
            VStack(alignment: .leading, spacing: 12) {
                if active.isEmpty {
                    Text("No styles are on. Turn some on in Styles.").foregroundColor(Theme.text2)
                }
                ForEach(active) { style in
                    let share = engine.effectiveWeight(style) / total
                    HStack(spacing: 12) {
                        Text(style.displayName)
                            .frame(width: 190, alignment: .leading)
                            .lineLimit(1)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule().fill(Theme.accent).frame(width: max(8, geo.size.width * share))
                            }
                        }
                        .frame(height: 8)
                        Text("\(Int((share * 100).rounded()))%")
                            .font(Typo.small).monospacedDigit().foregroundColor(Theme.text2)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
            .card()
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(Typo.label).foregroundColor(Theme.text2).tracking(1)
            Text(value).font(Typo.stat)
            Text(detail).font(Typo.small).foregroundColor(Theme.text2)
        }
        .card()
    }
}

/// A titled row of wallpapers, or a friendly empty state.
struct WallStrip: View {
    let title: String
    let entries: [LibraryEntry]
    let icon: String
    let emptyTitle: String
    let emptyDetail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: title)
            if entries.isEmpty {
                EmptyState(icon: icon, title: emptyTitle, detail: emptyDetail)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(entries) { entry in
                            WallTile(entry: entry).frame(width: 230)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }
}

// MARK: - Settings

struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(Typo.label).foregroundColor(Theme.text2).tracking(1)
            VStack(alignment: .leading, spacing: 14) { content }
                .card()
        }
    }
}

/// A short callout at the top of a settings group, set apart from the rows.
struct SettingsNote: View {
    let text: String
    var icon = "info.circle"

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.orange)
            Text(text)
                .font(Typo.body).foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Theme.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.orange.opacity(0.25)))
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.bodyStrong)
                if let detail {
                    Text(detail).font(Typo.small).foregroundColor(Theme.text2)
                }
            }
            Spacer()
            control
        }
    }
}

struct SettingsPage: View {
    @EnvironmentObject var engine: Engine
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    private let intervals = [15, 30, 60, 120, 360, 720, 1440]

    private func confirmReplace() {
        let mine = engine.myPhotoCount
        let alert = NSAlert()
        alert.messageText = "Replace your library?"
        if mine == 0 {
            alert.informativeText = "Deletes downloaded wallpapers except the one on screen and your liked ones, then downloads new ones."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { engine.replaceLibrary() }
            return
        }
        alert.informativeText = "You added \(mine) photo\(mine == 1 ? "" : "s") yourself. Downloaded wallpapers are replaced except the one on screen and your liked ones. What about your photos?"
        alert.addButton(withTitle: "Keep my photos")
        alert.addButton(withTitle: "Delete my photos too")
        alert.addButton(withTitle: "Let me choose")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal().rawValue {
        case 1000:
            engine.replaceLibrary(keepMine: true)
        case 1001:
            engine.replaceLibrary(keepMine: false)
        case 1002:
            engine.replaceLibrary(keepMine: true)
            Navigation.shared.libraryFilter = .mine
            Navigation.shared.selectMine = true
            Navigation.shared.page = .library
        default:
            break
        }
    }

    var body: some View {
        PageScaffold {
            PageHeader(title: "Settings", subtitle: "Everything saves instantly.")

            SettingsGroup(title: "Change wallpaper") {
                SettingRow(title: "How often") {
                    GlassMenu(selection: $engine.settings.intervalMinutes,
                              options: intervals.map { ($0, "Every " + intervalLabel($0)) }, width: 170)
                }
                divider
                VStack(alignment: .leading, spacing: 10) {
                    Text("Also change when").font(Typo.bodyStrong)
                    FlowLayout(spacing: 8) {
                        FilterChip(title: "Charger connects", selected: engine.settings.changeOnPlugIn) {
                            engine.settings.changeOnPlugIn.toggle()
                        }
                        FilterChip(title: "Charger disconnects", selected: engine.settings.changeOnUnplug) {
                            engine.settings.changeOnUnplug.toggle()
                        }
                        FilterChip(title: "Mac wakes or unlocks", selected: engine.settings.changeOnWake) {
                            engine.settings.changeOnWake.toggle()
                        }
                    }
                }
                divider
                SettingRow(title: "Match the light", detail: "Brighter pictures in Light mode or by day, darker at night.") {
                    GlassMenu(selection: $engine.settings.matchMode, options: [
                        (value: "off", label: "Off"),
                        (value: "appearance", label: "Light and Dark mode"),
                        (value: "time", label: "Day and night"),
                    ], width: 190)
                }
            }

            SettingsGroup(title: "Library") {
                SettingRow(title: "Download new wallpapers", detail: "Off keeps only what you have.") {
                    Toggle("", isOn: Binding(
                        get: { !engine.settings.refillPaused },
                        set: { on in
                            engine.settings.refillPaused = !on
                            if on { Task { await engine.refillIfNeeded() } }
                        }
                    ))
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                divider
                SettingRow(title: "Quality", detail: "Fewest Wallhaven saves a picture needs.") {
                    GlassMenu(selection: $engine.settings.minFavorites,
                              options: [(0, "Any"), (50, "Good"), (150, "Great"), (400, "Best")], width: 120)
                }
                divider
                SettingRow(title: "Storage limit",
                           detail: String(format: "Using %.1f GB. You choose what to delete when it fills.", engine.usedGB)) {
                    ValueStepper(
                        text: "\(Int(engine.settings.storageLimitGB)) GB",
                        onMinus: { engine.settings.storageLimitGB = max(1, engine.settings.storageLimitGB - 1) },
                        onPlus: { engine.settings.storageLimitGB = min(200, engine.settings.storageLimitGB + 1) }
                    )
                }
                divider
                SettingRow(title: "Use smaller pictures too", detail: "Also takes pictures a bit under 4K and enlarges them. Your originals are never changed.") {
                    Toggle("", isOn: Binding(
                        get: { engine.settings.upscaleImports },
                        set: { on in
                            engine.settings.upscaleImports = on
                            if on { Task { await engine.upscaleSmallImports() } }
                        }
                    ))
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                divider
                SettingRow(title: "Start fresh", detail: "Keeps liked and on-screen wallpapers.") {
                    Button("Replace library...") { confirmReplace() }
                        .buttonStyle(GhostButtonStyle())
                }
            }

            EnlargerGroup()
            SourcesGroup()
            ShortcutsGroup()
            LearningGroup()

            SettingsGroup(title: "App") {
                SettingRow(title: "Open at login", detail: loginDetail) {
                    Toggle("", isOn: $launchAtLogin)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                        .disabled(!LaunchAtLogin.isAvailable)
                        .onChange(of: launchAtLogin) { on in
                            do {
                                try LaunchAtLogin.set(on)
                                launchError = nil
                            } catch {
                                launchError = error.localizedDescription
                                launchAtLogin = LaunchAtLogin.isEnabled
                            }
                        }
                }
                if let launchError {
                    Text(launchError).font(Typo.small).foregroundColor(.red)
                }
            }

            UpdatesGroup()
        }
    }

    private var divider: some View { Divider().overlay(Color.white.opacity(0.08)) }

    private var loginDetail: String? {
        if !LaunchAtLogin.isAvailable { return "Install the app first: ./build-app.sh" }
        if LaunchAtLogin.needsApproval { return "Allow it in System Settings > General > Login Items." }
        return nil
    }
}
