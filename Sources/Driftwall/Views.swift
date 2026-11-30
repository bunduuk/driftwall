import SwiftUI

// MARK: - Menu bar menu

struct MenuView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var household = Household.shared
    @State private var image: NSImage?
    @State private var dropping = false
    @State private var dropNote: String?

    private let intervals = [15, 30, 60, 120, 360, 720, 1440]

    private var current: LibraryEntry? { engine.entries.first { $0.id == engine.currentID } }

    private var title: String {
        guard let entry = current else { return "No wallpaper yet" }
        if let style = engine.allStyles.first(where: { $0.id == entry.styleID }) { return style.displayName }
        switch entry.styleID {
        case "mine": return "Your picture"
        case "made": return "Made for you"
        default: return "Wallpaper"
        }
    }

    private var subtitle: String {
        guard let entry = current else { return engine.status }
        return "\(entry.width) x \(entry.height)" + (entry.liked == true ? " · kept forever" : "")
    }

    private func short(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        if minutes == 1440 { return "1d" }
        return "\(minutes / 60)h"
    }

    var body: some View {
        VStack(spacing: 16) {
            nowShowing
            actions
            schedule
            notices
            dropZone
            places
            footer
        }
        .padding(16)
        .frame(width: 330)
        // The panel is designed dark. Its window follows the system look, so in Light mode the white text
        // sat on a light grey panel. Paint our own dark background and force dark colours inside.
        .background(PanelBackground())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    // The picture on your desktop right now.
    private var nowShowing: some View {
        Color.clear
            .frame(height: 150)
            .overlay {
                ZStack(alignment: .bottomLeading) {
                    Color.white.opacity(0.06)
                    if let image {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").font(.system(size: 28, weight: .light)).foregroundColor(Theme.text3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NOW SHOWING").font(Typo.label).foregroundColor(.white.opacity(0.6))
                        Text(title).font(Typo.cardTitle).foregroundColor(.white)
                        Text(subtitle).font(Typo.small).foregroundColor(.white.opacity(0.75))
                    }
                    .padding(14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.14)))
            .task(id: engine.currentID) {
                guard let entry = current else { image = nil; return }
                image = await Thumbnails.load(engine.url(for: entry), maxPixel: 700)
            }
    }

    // Four things you do all the time.
    private var actions: some View {
        HStack(spacing: 6) {
            PanelAction(icon: "forward.fill", title: "Next") { Task { await engine.next() } }
            PanelAction(icon: current?.liked == true ? "heart.fill" : "heart",
                        title: current?.liked == true ? "Kept" : "Keep",
                        disabled: current == nil || current?.liked == true) { engine.likeCurrent() }
            PanelAction(icon: "hand.thumbsdown", title: "Skip", disabled: engine.currentID == nil) { engine.dislikeCurrent() }
            PanelAction(icon: engine.settings.paused ? "play.fill" : "pause.fill",
                        title: engine.settings.paused ? "Resume" : "Pause") { engine.settings.paused.toggle() }
        }
    }

    private var schedule: some View {
        HStack {
            Text("Change wallpaper").font(Typo.small).foregroundColor(Theme.text2)
            Spacer()
            Menu {
                ForEach(intervals, id: \.self) { minutes in
                    Button {
                        engine.settings.intervalMinutes = minutes
                    } label: {
                        if engine.settings.intervalMinutes == minutes {
                            Label("Every " + intervalLabel(minutes), systemImage: "checkmark")
                        } else {
                            Text("Every " + intervalLabel(minutes))
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Every " + intervalLabel(engine.settings.intervalMinutes))
                        .font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.white.opacity(0.1), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    // Only shows when there is something to say.
    @ViewBuilder private var notices: some View {
        if !household.incoming.isEmpty {
            Button { AppWindows.shared.showMain(.devices) } label: {
                Label("\(household.incoming.count) shared with you", systemImage: "person.2.fill")
                    .font(Typo.bodyStrong).foregroundColor(Theme.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        if case .available(let version, let url) = updater.state {
            Button { NSWorkspace.shared.open(url) } label: {
                Label("Update available: \(version)", systemImage: "arrow.down.circle.fill")
                    .font(Typo.bodyStrong).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var dropZone: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.accent)
            Text(dropNote ?? "Drop pictures here, or click to choose")
                .font(Typo.small).foregroundColor(Theme.text2)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(dropping ? Theme.orange.opacity(0.14) : Color.white.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(dropping ? Theme.orange : Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { ImageDrop.choose { note($0) } }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            ImageDrop.load(providers) { note($0) }
            return true
        }
    }

    private func note(_ count: Int) {
        dropNote = count > 0 ? "Added \(count) picture\(count == 1 ? "" : "s")" : "No pictures found"
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            dropNote = nil
        }
    }

    // Jump to a page.
    private var places: some View {
        VStack(spacing: 12) {
            Button { AppWindows.shared.showMain(.now) } label: {
                Text("Open Driftwall")
                    .font(Typo.bodyStrong).foregroundColor(Theme.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            HStack(spacing: 0) {
                ForEach([Page.library, .styles, .create, .devices, .settings]) { page in
                    PanelAction(icon: page.icon, title: page.rawValue, small: true) { AppWindows.shared.showMain(page) }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(String(format: "%d wallpapers · %.1f of %.0f GB",
                        engine.entries.filter { !$0.disliked }.count, engine.usedGB, engine.settings.storageLimitGB))
                .font(Typo.small).foregroundColor(Theme.text3)
            Spacer()
            FooterButton(label: { Image(systemName: "folder").font(.system(size: 13, weight: .medium)) },
                         help: "Show files in Finder") { engine.openLibraryFolder() }
            FooterButton(label: { Text("Quit").font(.system(size: 12.5, weight: .medium)) },
                         help: "Quit Driftwall") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

/// A small footer button that lights up when you point at it, like the icons above.
private struct FooterButton<Label: View>: View {
    @ViewBuilder let label: () -> Label
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label()
                .foregroundColor(hover ? .white : Theme.text2)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.white.opacity(hover ? 0.12 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help(help)
    }
}

/// A round icon with a label under it.
private struct PanelAction: View {
    let icon: String
    let title: String
    var small = false          // icon only, no circle until you point at it
    var disabled = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: small ? 15 : 16, weight: .medium))
                    .foregroundColor(small && !hover ? Theme.text2 : .white)
                    .frame(width: small ? 38 : 44, height: small ? 38 : 44)
                    .background(Color.white.opacity(small ? (hover ? 0.12 : 0) : (hover && !disabled ? 0.2 : 0.1)), in: Circle())
                if !small {
                    Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(Theme.text2)
                }
            }
            .frame(maxWidth: .infinity)
            .opacity(disabled ? 0.4 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hover = $0 }
        .help(title)
    }
}

// MARK: - Styles

struct StylesPage: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var household = Household.shared
    @State private var words = ""
    @State private var detailID: String?
    @State private var ideaOrder: [String] = []
    @State private var search = ""
    @State private var filter = StyleFilter.all
    @State private var showPaused = false

    enum StyleFilter: String, CaseIterable, Identifiable {
        case all = "All", on = "On", off = "Off", mine = "Mine"
        var id: String { rawValue }
    }

    private static let lookTags = [
        "minimal", "dark", "gradient", "pastel", "neon", "geometric", "fluid", "abstract",
        "retro", "vaporwave", "paper", "pattern", "lowpoly", "3d",
    ]
    private static let subjectTags = [
        "nature", "mountains", "ocean", "forest", "space", "flowers", "city", "sunset", "clouds", "waves",
    ]

    // MARK: Which styles are shown

    private func isOn(_ style: Style) -> Bool { engine.settings.enabledStyles.contains(style.id) }
    private func weightOf(_ style: Style) -> Int { engine.settings.weights[style.id] ?? style.weight }

    private var detailStyle: Style? {
        guard let id = detailID else { return nil }
        return engine.allStyles.first { $0.id == id }
    }

    /// Every style that is switched on, with its share of the picks (they add up to 1).
    private var mixParts: [(style: Style, share: Double)] {
        let on = engine.orderedStyles.filter { isOn($0) }
        let total = Double(on.reduce(0) { $0 + weightOf($1) })
        guard total > 0 else { return [] }
        return on.map { ($0, Double(weightOf($0)) / total) }
    }

    private var searched: [Style] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return engine.orderedStyles }
        return engine.orderedStyles.filter {
            $0.displayName.localizedCaseInsensitiveContains(text) || $0.query.localizedCaseInsensitiveContains(text)
        }
    }

    private var filtered: [Style] {
        switch filter {
        case .all: return searched
        case .on: return searched.filter { isOn($0) }
        case .off: return searched.filter { !isOn($0) }
        case .mine: return searched.filter { $0.isCustom }
        }
    }

    /// With no search and no filter, styles that are on come first and the paused ones fold away.
    private var grouped: Bool { filter == .all && search.trimmingCharacters(in: .whitespaces).isEmpty }

    @ViewBuilder
    private func row(_ style: Style, share: Double?) -> some View {
        StyleRow(style: style, isOpen: detailID == style.id, share: share) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                detailID = detailID == style.id ? nil : style.id
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    private var queryWords: [String] { words.split(separator: " ").map(String.init) }
    private var canAdd: Bool { !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Eight ideas at a time, best first. Adding or dismissing one brings the next in.
    private var ideas: [Style] {
        let order = ideaOrder.isEmpty ? Style.examples.map { $0.id } : ideaOrder
        let byID = Dictionary(Style.examples.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // What you like counts most. The shuffled position only breaks ties. Each idea is scored once.
        let ranked = order.enumerated().compactMap { index, id in
            byID[id].map { ($0, engine.ideaScore($0) + Double(order.count - index) / Double(order.count)) }
        }
        let sorted = ranked.sorted { $0.1 > $1.1 }.map { $0.0 }
        return (engine.dynamicIdeas() + sorted)
            .filter { !engine.settings.dismissedIdeas.contains($0.id) && !engine.hasStyle(query: $0.query) }
            .prefix(8).map { $0 }
    }

    private func toggleTag(_ tag: String) {
        var list = queryWords
        if let index = list.firstIndex(of: tag) { list.remove(at: index) } else { list.append(tag) }
        words = list.joined(separator: " ")
    }

    private func addTyped() {
        let query = words.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return }
        engine.addCustomStyle(name: query.titleCased, query: query)
        words = ""
    }

    private func addPack(_ pack: StylePack) {
        var added: [Style] = []
        for item in pack.styles where !engine.hasStyle(query: item.query) {
            if let style = engine.addCustomStyle(name: item.name, query: item.query) { added.append(style) }
        }
        if added.isEmpty {
            Navigation.shared.showToast("You already have all of these")
            return
        }
        let count = added.count
        Navigation.shared.showToast("Added \(count) style\(count == 1 ? "" : "s") from \(pack.name)", undo: "Undo") {
            Task { @MainActor in Engine.shared.removeStylesQuietly(added) }
        }
    }

    var body: some View {
        GeometryReader { geo in
            pageBody(pushes: geo.size.width > 1150)
        }
    }

    private func pageBody(pushes: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            PageScaffold {
                PageHeader(title: "Styles", subtitle: "What your wallpapers are about. Pick a style to see what it brings next and change how it works.")

                // Styles someone in your household shared.
                if !household.incomingStyles.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "Shared with you")
                        ForEach(household.incomingStyles) { item in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: Household.plainWords(item.name, max: 40).titleCased).font(Typo.bodyStrong)
                                    Text(verbatim: "\(Household.plainWords(item.from, max: 30)) shared this style · \(Household.plainWords(item.query, max: 60))")
                                        .font(Typo.small).foregroundColor(Theme.text2).lineLimit(1)
                                }
                                Spacer()
                                Button("Add") { withAnimation { household.acceptStyle(item) } }
                                    .buttonStyle(PrimaryButtonStyle(compact: true))
                                Button("Not now") { withAnimation { household.dismissStyle(item) } }
                                    .buttonStyle(GhostButtonStyle())
                            }
                        }
                    }
                    .card()
                }

                // Add: one box, the name comes from the words.
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        GlassTextField(placeholder: "Add a style: a few words, like forest fog dark", text: $words)
                        Button("Add") { addTyped() }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!canAdd)
                    }
                    Text("LOOK").font(Typo.label).foregroundColor(Theme.text3).tracking(1)
                    FlowLayout(spacing: 8) {
                        ForEach(Self.lookTags, id: \.self) { tag in
                            HashtagChip(tag: tag, selected: queryWords.contains(tag)) { toggleTag(tag) }
                        }
                    }
                    Text("SUBJECT").font(Typo.label).foregroundColor(Theme.text3).tracking(1)
                    FlowLayout(spacing: 8) {
                        ForEach(Self.subjectTags, id: \.self) { tag in
                            HashtagChip(tag: tag, selected: queryWords.contains(tag)) { toggleTag(tag) }
                        }
                    }
                    Text("STARTER PACKS").font(Typo.label).foregroundColor(Theme.text3).tracking(1)
                    FlowLayout(spacing: 8) {
                        ForEach(StylePack.all) { pack in
                            Button { addPack(pack) } label: {
                                Text(pack.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Color.white.opacity(0.1), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .tip("\(pack.detail). Adds the ones you do not have")
                        }
                    }
                }
                .card()

                // Your styles: the mix at a glance, recent changes, a filter, then one light row each.
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "Your styles (\(engine.allStyles.count))")

                    if mixParts.count > 1 {
                        MixBar(parts: mixParts)
                            .card(padding: 14)
                    }

                    RecentChanges()

                    if engine.allStyles.count > 4 {
                        HStack(spacing: 8) {
                            ForEach(StyleFilter.allCases) { option in
                                FilterChip(title: option.rawValue, selected: filter == option) {
                                    withAnimation(.easeOut(duration: 0.2)) { filter = option }
                                }
                            }
                            Spacer(minLength: 12)
                            GlassTextField(placeholder: "Search styles", text: $search)
                                .frame(maxWidth: 220)
                        }
                    }

                    VStack(spacing: 10) {
                        let shares = Dictionary(mixParts.map { ($0.style.id, $0.share) }, uniquingKeysWith: { first, _ in first })
                        if grouped {
                            let on = engine.orderedStyles.filter { isOn($0) }
                            let paused = engine.orderedStyles.filter { !isOn($0) }
                            ForEach(on) { style in row(style, share: shares[style.id]) }
                            if !paused.isEmpty {
                                Button {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { showPaused.toggle() }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: showPaused ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("Paused (\(paused.count))").font(Typo.bodyStrong)
                                        Text("Switched off, so they are not used")
                                            .font(Typo.small).foregroundColor(Theme.text3)
                                        Spacer()
                                    }
                                    .foregroundColor(Theme.text2)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if showPaused {
                                    ForEach(paused) { style in row(style, share: nil) }
                                }
                            }
                        } else {
                            ForEach(filtered) { style in row(style, share: shares[style.id]) }
                            if filtered.isEmpty {
                                Text("No styles match.").font(Typo.small).foregroundColor(Theme.text2)
                                    .frame(maxWidth: .infinity, minHeight: 60)
                            }
                        }
                    }
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: engine.orderedStyles.map { $0.id })

                    if !engine.settings.removedStyles.isEmpty {
                        Button("Restore removed styles (\(engine.settings.removedStyles.count))") {
                            withAnimation { engine.restoreRemovedStyles() }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }

                // Suggestions: cards with a look at what each would bring.
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        SectionTitle(text: "Suggested for you")
                        Spacer()
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { ideaOrder = Style.examples.map { $0.id }.shuffled() }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(GhostButtonStyle())
                        .tip("Show different suggestions")
                    }
                    if engine.hasLearnedWords {
                        Text("Ordered by what you like, and by the tags and colours of pictures you keep.")
                            .font(Typo.small).foregroundColor(Theme.text2)
                    }
                    if ideas.isEmpty {
                        Button("Bring back dismissed suggestions") {
                            withAnimation { engine.settings.dismissedIdeas = [] }
                        }
                        .buttonStyle(GhostButtonStyle())
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                            ForEach(ideas) { idea in
                                IdeaCard(
                                    idea: idea,
                                    reason: engine.ideaReason(for: idea.id),
                                    onAdd: { withAnimation { _ = engine.addCustomStyle(name: idea.name, query: idea.query) } },
                                    onDismiss: {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                                            engine.settings.dismissedIdeas.append(idea.id)
                                            engine.learnWords(from: idea.query, -0.6)
                                        }
                                    })
                                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                            }
                        }
                        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: ideas.map { $0.id })
                    }
                }
                .onAppear {
                    if ideaOrder.isEmpty { ideaOrder = Style.examples.map { $0.id }.shuffled() }
                }
            }
            .padding(.trailing, (detailStyle == nil || !pushes) ? 0 : 424)

            if let style = detailStyle {
                StyleDetailPanel(style: style) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { detailID = nil }
                }
                .id(style.id)
                .padding(.trailing, 16).padding(.top, 8).padding(.bottom, 16)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.88), value: detailID)
    }
}


struct HashtagChip: View {
    let tag: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("#\(tag)")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(selected ? Theme.ink : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Four previews from the best-loved Wallhaven results. Click one to see it large.
struct StylePreview: View {
    let style: Style
    var refresh = 0
    @EnvironmentObject var engine: Engine
    @State private var items: [Wallhaven.Item] = []
    @State private var state = LoadState.loading
    @State private var waiting = false       // a source asked for a break, so a retry is on its way

    /// The first four you have not removed or already added.
    private var shown: [Wallhaven.Item] {
        let hidden = Set(engine.settings.hiddenItems)
        let owned = Set(engine.entries.map { $0.id })
        return Array(items.filter { !hidden.contains($0.id) && !owned.contains($0.id) }.prefix(4))
    }

    enum LoadState { case loading, ready, empty, failed }

    var body: some View {
        Group {
            switch state {
            case .loading:
                SkeletonRow()
                    .overlay {
                        if waiting {
                            Text("Taking a short break, trying again...")
                                .font(Typo.small).foregroundColor(Theme.text2)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(.black.opacity(0.35), in: Capsule())
                        }
                    }
            case .empty:
                VStack(spacing: 10) {
                    Text("Nothing new for these words. Swapping it for something you are more likely to like...")
                        .font(Typo.small).foregroundColor(Theme.text2)
                    HStack(spacing: 8) {
                        Button("Swap for another idea") {
                            withAnimation { engine.swapStyle(style) }
                        }
                        .buttonStyle(PrimaryButtonStyle(compact: true))
                        .tip("Removes this style and adds one you are likely to like")
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(GhostButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 70)
            case .failed:
                VStack(spacing: 8) {
                    Text("Could not load previews.").font(Typo.small).foregroundColor(Theme.text2)
                    HStack(spacing: 8) {
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(GhostButtonStyle())
                        Button("Swap for another idea") {
                            withAnimation { engine.swapStyle(style) }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 70)
            case .ready:
                HStack(spacing: 10) {
                    ForEach(shown) { item in
                        PreviewThumb(
                            item: item,
                            onAdd: { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { engine.addFromPreview(item, style: style) } },
                            onRemove: {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                                    engine.settings.hiddenItems.append(item.id)
                                }
                            })
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
            }
        }
        // You dismissed or added the last picture shown: that style has nothing left, so replace it.
        .onChange(of: shown.isEmpty) { empty in
            if empty && state == .ready { swapAway() }
        }
        // Loads again when you press Refresh or switch a source on or off.
        .task(id: "\(refresh)|\(engine.activeSources.map { $0.rawValue }.joined(separator: ","))") { await load() }
    }

    /// Takes the best results from every source that is switched on and mixes them.
    /// A source that fails is never mistaken for "nothing found": that shows Try again instead.
    private func load(attempt: Int = 0) async {
        state = .loading
        if attempt == 0 { waiting = false }
        let hidden = Set(engine.settings.hiddenItems)
        let owned = Set(engine.entries.map { $0.id })
        var collected: [Wallhaven.Item] = []
        var failures = 0
        var page = 1

        // Pictures you already have or removed are skipped, so look further down the list until four are left.
        repeat {
            var lists: [[Wallhaven.Item]] = []
            for source in engine.activeSources {
                do {
                    let found = try await Sources.search(source, style: style, page: page, colors: nil,
                                                         pexelsKey: engine.settings.pexelsKey,
                                                         unsplashKey: engine.settings.unsplashKey, lenient: true)
                    lists.append(Array(found.prefix(24)))
                } catch {
                    failures += 1
                }
            }
            var row = 0
            var mixed: [Wallhaven.Item] = []
            while lists.contains(where: { row < $0.count }) {
                for list in lists where row < list.count { mixed.append(list[row]) }
                row += 1
            }
            if mixed.isEmpty { break }
            collected += mixed
            page += 1
        } while collected.filter({ !hidden.contains($0.id) && !owned.contains($0.id) }).count < 4 && page <= 3 && !Task.isCancelled

        if collected.isEmpty && failures > 0 && attempt < 3 {
            // Usually Wallhaven asking for a short break. Wait a little longer each time, then try again by itself.
            waiting = true
            let pause: [UInt64] = [8, 20, 45]
            try? await Task.sleep(nanoseconds: pause[attempt] * 1_000_000_000)
            if !Task.isCancelled { await load(attempt: attempt + 1) }
            return
        }
        waiting = false
        items = refresh > 0 ? collected.shuffled() : collected
        if shown.isEmpty {
            state = failures > 0 ? .failed : .empty
            if failures == 0 { swapAway() }
        } else {
            state = .ready
        }
    }

    /// Nothing new is left for this style: replace it with an idea based on what you like. Undo is offered.
    /// Never done when no source is switched on, because then every style would look empty.
    private func swapAway() {
        guard !engine.activeSources.isEmpty, engine.allStyles.contains(where: { $0.id == style.id }) else { return }
        withAnimation { engine.swapStyle(style, because: "Nothing new left in \(style.displayName)") }
    }
}

/// A single bar showing how your picks are shared between the styles that are switched on.
struct MixBar: View {
    let parts: [(style: Style, share: Double)]

    private static let palette: [Color] = [
        Theme.teal, Theme.orange, Theme.coral, Theme.cream,
        Color(red: 0.55, green: 0.5, blue: 0.85), Color(red: 0.45, green: 0.75, blue: 0.5),
    ]
    private func color(_ index: Int) -> Color { Self.palette[index % Self.palette.count] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("YOUR MIX").font(Typo.label).foregroundColor(Theme.text2).tracking(1)
            GeometryReader { geo in
                let gaps = CGFloat(max(0, parts.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        Rectangle()
                            .fill(color(index).opacity(0.85))
                            .frame(width: max(3, (geo.size.width - gaps) * CGFloat(part.share)))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            FlowLayout(spacing: 12) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    HStack(spacing: 5) {
                        Circle().fill(color(index)).frame(width: 8, height: 8)
                        Text("\(part.style.displayName) \(Int((part.share * 100).rounded()))%")
                            .font(Typo.small).foregroundColor(Theme.text2)
                    }
                }
            }
        }
    }
}

/// One style, one light row: a look at what it brings next, how it is going, and its switch.
/// Click a picture to see it large. Press the name to open the side panel.
struct StyleRow: View {
    @EnvironmentObject var engine: Engine
    let style: Style
    let isOpen: Bool
    var share: Double? = nil
    let onTap: () -> Void

    private var enabled: Binding<Bool> {
        Binding(
            get: { engine.settings.enabledStyles.contains(style.id) },
            set: { on in
                if on {
                    if !engine.settings.enabledStyles.contains(style.id) { engine.settings.enabledStyles.append(style.id) }
                } else {
                    engine.settings.enabledStyles.removeAll { $0 == style.id }
                }
            }
        )
    }

    private var mine: [LibraryEntry] { engine.entries.filter { $0.styleID == style.id && !$0.disliked } }

    private var scheduleIcon: String? {
        switch style.schedule {
        case "day": return "sun.max"
        case "night": return "moon"
        case "light": return "circle.lefthalf.filled"
        case "dark": return "circle.righthalf.filled"
        default: return nil
        }
    }

    /// "5 in library · 2 unseen · You keep 8 in 10", so you can tell how a style is going.
    private var subtitle: String {
        var parts: [String] = []
        let owned = mine
        if !owned.isEmpty {
            parts.append("\(owned.count) in library")
            let unseen = owned.filter { $0.timesShown == 0 }.count
            if unseen > 0 { parts.append("\(unseen) unseen") }
        }
        if let rate = engine.keepRate(for: style) { parts.append("You keep \(rate.kept) in \(rate.total)") }
        return parts.isEmpty ? style.query : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            UpcomingStrip(style: style)
                .fixedSize()
                .opacity(enabled.wrappedValue ? 1 : 0.45)
            Button(action: onTap) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(style.displayName).font(Typo.cardTitle).lineLimit(1)
                            if engine.isPinned(style) {
                                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundColor(Theme.orange)
                            }
                            if let scheduleIcon {
                                Image(systemName: scheduleIcon).font(.system(size: 11)).foregroundColor(Theme.text3)
                            }
                            if engine.settings.styleTweaks[style.id]?.isEmpty == false {
                                Image(systemName: "line.3.horizontal.decrease").font(.system(size: 10)).foregroundColor(Theme.text3)
                            }
                        }
                        Text(subtitle)
                            .font(Typo.small).foregroundColor(Theme.text2)
                            .lineLimit(1)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    if let share {
                        Text("\(Int((share * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.text2)
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(Color.white.opacity(0.08), in: Capsule())
                            .tip("Share of your picks")
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isOpen ? Theme.orange : Theme.text3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Toggle("", isOn: enabled)
                .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                .tip(enabled.wrappedValue ? "Turn off" : "Turn on")
        }
        .card()
        .overlay(alignment: .leading) {
            if isOpen {
                Capsule().fill(Theme.orange).frame(width: 3).padding(.vertical, 16)
            }
        }
    }
}

/// A suggestion with a look at what it would bring.
struct IdeaCard: View {
    let idea: Style
    let reason: String?
    let onAdd: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UpcomingStrip(style: idea, size: CGSize(width: 78, height: 48))
            VStack(alignment: .leading, spacing: 2) {
                Text(idea.displayName).font(Typo.bodyStrong)
                Text(reason ?? idea.query)
                    .font(Typo.small).foregroundColor(Theme.text2)
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                Button(action: onAdd) { Label("Add", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .tip("Add this style")
                Button("Not for me", action: onDismiss)
                    .buttonStyle(GhostButtonStyle())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.08)))
    }
}

/// The last few things that changed in your styles, each with Undo.
struct RecentChanges: View {
    @EnvironmentObject var engine: Engine

    private func icon(_ kind: String) -> String {
        switch kind {
        case "added": return "plus.circle"
        case "removed": return "minus.circle"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    private func ago(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    var body: some View {
        let changes = Array(engine.recentChanges.prefix(3))
        if !changes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("RECENT CHANGES").font(Typo.label).foregroundColor(Theme.text2).tracking(1)
                ForEach(changes) { change in
                    HStack(spacing: 10) {
                        Image(systemName: icon(change.kind)).foregroundColor(Theme.text3)
                        Text(change.text).font(Typo.small).foregroundColor(Theme.text2).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(ago(change.date)).font(Typo.small).foregroundColor(Theme.text3)
                        Button("Undo") { withAnimation { engine.undoChange(id: change.id) } }
                            .buttonStyle(GhostButtonStyle())
                    }
                }
            }
            .card(padding: 14)
        }
    }
}


/// The side panel for one style: what comes next, how it runs, and what to do with it.
struct StyleDetailPanel: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var household = Household.shared
    @ObservedObject private var upcoming = Upcoming.shared
    let style: Style
    let onClose: () -> Void
    @State private var excludeText = ""
    @State private var loaded = false

    private var weight: Int { engine.settings.weights[style.id] ?? style.weight }
    private var tweak: StyleTweak { engine.settings.styleTweaks[style.id] ?? StyleTweak() }

    private var colourBinding: Binding<String?> {
        Binding(get: { tweak.colour },
                set: { value in engine.setTweak(style.id) { $0.colour = value } })
    }
    private var scheduleBinding: Binding<String> {
        Binding(get: { tweak.schedule ?? "" },
                set: { value in engine.setTweak(style.id) { $0.schedule = value.isEmpty ? nil : value } })
    }
    private var savesBinding: Binding<Int> {
        Binding(get: { tweak.minSaves ?? engine.settings.minFavorites },
                set: { value in
                    let clamped = max(0, min(2000, value))
                    // Back at the overall Quality setting means no filter of its own.
                    engine.setTweak(style.id) { $0.minSaves = clamped == engine.settings.minFavorites ? nil : clamped }
                })
    }

    /// The pictures this style would bring next, minus anything you already added or turned down.
    private var coming: [Wallhaven.Item] {
        let hidden = Set(engine.settings.hiddenItems)
        let owned = Set(engine.entries.map { $0.id })
        return (upcoming.items[style.id] ?? []).filter { !hidden.contains($0.id) && !owned.contains($0.id) }
    }

    private func commitWords() {
        let current = tweak.exclude ?? ""
        if excludeText != current { engine.setTweak(style.id) { $0.exclude = excludeText } }
    }

    private func remove() {
        let removed = style
        onClose()
        withAnimation { engine.deleteStyle(removed) }
        Navigation.shared.showToast("Removed \(removed.displayName)", undo: "Undo") {
            withAnimation { Engine.shared.restoreStyle(removed) }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Typo.label).foregroundColor(Theme.text3).tracking(1)
            content()
        }
    }

    private func row<Control: View>(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.bodyStrong)
                if let detail {
                    Text(detail).font(Typo.small).foregroundColor(Theme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control()
        }
    }

    private var line: some View { Divider().overlay(Color.white.opacity(0.08)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(style.displayName).font(Typo.title).lineLimit(2)
                        Text(style.query).font(Typo.small).foregroundColor(Theme.text2).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .buttonStyle(GhostButtonStyle())
                        .tip("Close")
                }

                section("COMING NEXT") {
                    if coming.isEmpty {
                        Text(upcoming.empty.contains(style.id) ? "Nothing new for this style right now." : "Looking for pictures...")
                            .font(Typo.small).foregroundColor(Theme.text2)
                            .frame(maxWidth: .infinity, minHeight: 60)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(coming) { item in
                                PreviewThumb(
                                    item: item,
                                    onAdd: {
                                        engine.addFromPreview(item, style: style)
                                        Task {
                                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                                            Upcoming.shared.refresh(style.id)
                                        }
                                    },
                                    onRemove: {
                                        engine.settings.hiddenItems.append(item.id)
                                        Upcoming.shared.refresh(style.id)
                                    })
                            }
                        }
                        Text("Click one to see it large. Hover for Add or Not for me.")
                            .font(Typo.small).foregroundColor(Theme.text3)
                    }
                }

                section("HOW IT RUNS") {
                    VStack(alignment: .leading, spacing: 12) {
                        row("How often", engine.keepRate(for: style).map { "You keep \($0.kept) in \($0.total)" }) {
                            ValueStepper(
                                text: "\(weight)",
                                onMinus: { engine.settings.weights[style.id] = max(1, weight - 1) },
                                onPlus: { engine.settings.weights[style.id] = min(5, weight + 1) },
                                minusTip: "Show less often", plusTip: "Show more often")
                        }
                        line
                        row("When") {
                            GlassMenu(selection: scheduleBinding, options: [
                                (value: "", label: "Always"),
                                (value: "day", label: "Daytime"),
                                (value: "night", label: "Night"),
                                (value: "light", label: "In Light mode"),
                                (value: "dark", label: "In Dark mode"),
                            ], width: 150)
                        }
                    }
                    .card(padding: 14)
                }

                section("FILTERS") {
                    VStack(alignment: .leading, spacing: 12) {
                        row("Colour") { ColourPicker(selection: colourBinding) }
                        line
                        row("Fewest saves", "Higher means only popular pictures") {
                            ValueStepper(
                                text: "\(savesBinding.wrappedValue)",
                                onMinus: { savesBinding.wrappedValue -= 10 },
                                onPlus: { savesBinding.wrappedValue += 10 },
                                minusTip: "Allow less popular pictures", plusTip: "Only more popular pictures")
                        }
                        line
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Leave out words").font(Typo.bodyStrong)
                            GlassTextField(placeholder: "For example: people text", text: $excludeText)
                                .frame(maxWidth: .infinity)
                                .onSubmit { commitWords() }
                            Text("Press Return to apply.").font(Typo.small).foregroundColor(Theme.text3)
                        }
                        if !tweak.isEmpty {
                            Button("Clear filters") {
                                excludeText = ""
                                engine.setTweak(style.id) { $0 = StyleTweak() }
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                    }
                    .card(padding: 14)
                }

                section("MANAGE") {
                    FlowLayout(spacing: 8) {
                        Button { engine.togglePin(style) } label: {
                            Label(engine.isPinned(style) ? "Unpin" : "Pin to top",
                                  systemImage: engine.isPinned(style) ? "pin.slash" : "pin")
                        }
                        .buttonStyle(GhostButtonStyle())
                        Button { withAnimation { engine.move(style, by: -1) } } label: { Image(systemName: "arrow.up") }
                            .buttonStyle(GhostButtonStyle()).tip("Move up")
                        Button { withAnimation { engine.move(style, by: 1) } } label: { Image(systemName: "arrow.down") }
                            .buttonStyle(GhostButtonStyle()).tip("Move down")
                        Button { household.shareStyle(engine.allStyles.first { $0.id == style.id } ?? style) } label: {
                            Label("Share", systemImage: "person.2")
                        }
                        .buttonStyle(GhostButtonStyle())
                        .tip("Sends the words and filters to your household, never any pictures")
                        Button { remove() } label: { Label("Remove", systemImage: "trash") }
                            .buttonStyle(GhostButtonStyle())
                            .tip("You can undo straight after")
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 396)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(red: 0.06, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.4), radius: 16, x: -4)
        .onAppear {
            if !loaded { excludeText = tweak.exclude ?? ""; loaded = true }
        }
        .onDisappear { commitWords() }
    }
}

/// A small picture of one of your own wallpapers from this style. Loaded from your Mac, so it is instant.
private struct MiniThumb: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Color.white.opacity(0.06)
            .frame(width: 56, height: 36)
            .overlay {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.black.opacity(0.4), lineWidth: 1.5))
            .task { image = await Thumbnails.load(url, maxPixel: 160) }
    }
}

// MARK: - Large previews (open on top of the main window)

enum Confirm {
    @MainActor
    static func ask(_ title: String, _ detail: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// A small Wallhaven preview. Click it and it grows out of this spot.
struct PreviewThumb: View {
    let item: Wallhaven.Item
    var onAdd: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    @State private var box = FrameBox()
    @State private var hovering = false

    var body: some View {
        Color.clear
            .aspectRatio(16 / 10, contentMode: .fit)
            .liveFrame(box)
            .overlay {
                RemoteImage(item: item, maxPixel: 1000)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.12)))
            .overlay(alignment: .topTrailing) {
                if hovering, onAdd != nil || onRemove != nil {
                    HStack(spacing: -6) {
                        if let onAdd {
                            Button(action: onAdd) {
                                Image(systemName: "plus").foregroundColor(.white)
                            }
                            .buttonStyle(IconButtonStyle())
                            .scaleEffect(0.75)
                            .tip("Add this one to my library", below: true)
                        }
                        if let onRemove {
                            Button(action: onRemove) {
                                Image(systemName: "xmark").foregroundColor(.white)
                            }
                            .buttonStyle(IconButtonStyle())
                            .scaleEffect(0.75)
                            .tip("Not for me. Show another one", below: true)
                        }
                    }
                    .padding(2)
                    .transition(.opacity)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onTapGesture { Navigation.shared.expand(.remote(item), from: box.frame, radius: 12) }
    }
}

/// The large picture. It grows out of the small one inside the window, beside the sidebar,
/// and shrinks back into it when closed. Click outside, press Esc or use the close button.
struct ExpandedLayer: View {
    let expanded: Expanded
    @EnvironmentObject var engine: Engine
    @ObservedObject private var nav = Navigation.shared

    private var ratio: CGFloat {
        switch expanded {
        case .local(let id):
            guard let entry = engine.entries.first(where: { $0.id == id }), entry.height > 0 else { return 16 / 9 }
            return CGFloat(entry.width) / CGFloat(entry.height)
        case .remote(let item):
            let parts = item.resolution.split(separator: "x").compactMap { Double($0) }
            return parts.count == 2 && parts[1] > 0 ? CGFloat(parts[0] / parts[1]) : 16 / 9
        case .generated:
            return 16 / 9      // AI wallpapers are always cropped to 16:9
        }
    }

    private func fit(_ rect: CGRect) -> CGRect {
        var w = rect.width
        var h = w / ratio
        if h > rect.height { h = rect.height; w = h * ratio }
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    var body: some View {
        GeometryReader { geo in
            let space = geo.frame(in: .named(appSpace))
            let available = CGRect(x: 258, y: 44,
                                   width: max(240, geo.size.width - 258 - 24),
                                   height: max(240, geo.size.height - 44 - 28))
            let target = fit(available)
            let origin = nav.expandOrigin?.offsetBy(dx: -space.minX, dy: -space.minY)
                ?? target.insetBy(dx: target.width * 0.25, dy: target.height * 0.25)
            let rect = nav.open ? target : origin

            ZStack {
                Color.black.opacity(nav.open ? 0.55 : 0)
                    .ignoresSafeArea()
                    .onTapGesture { Navigation.shared.collapse() }

                ZStack {
                    switch expanded {
                    case .local(let id): LocalPreviewView(id: id)
                    case .remote(let item): RemotePreviewView(item: item)
                    case .generated(let item): GeneratedPreviewView(item: item)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .clipShape(RoundedRectangle(cornerRadius: nav.open ? 28 : nav.expandRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: nav.open ? 28 : nav.expandRadius, style: .continuous).stroke(Color.white.opacity(0.15)))
                .contentShape(RoundedRectangle(cornerRadius: nav.open ? 28 : nav.expandRadius, style: .continuous))
                .onTapGesture { Navigation.shared.collapse() }
                .shadow(color: .black.opacity(nav.open ? 0.5 : 0), radius: 30, y: 14)
                .position(x: rect.midX, y: rect.midY)

                EscapeToClose()
            }
            .animation(nav.open ? .spring(response: 0.5, dampingFraction: 0.86) : .easeInOut(duration: 0.34), value: nav.open)
        }
    }
}

/// A wallpaper from Wallhaven. The small version shows first, then the full one.
struct RemotePreviewView: View {
    let item: Wallhaven.Item
    @ObservedObject private var nav = Navigation.shared

    var body: some View {
        ZStack {
            Color.black.opacity(0.2)
            RemoteImage(item: item, maxPixel: 3000)
        }
        .clipped()
        .overlay(alignment: .bottomLeading) {
            if nav.controlsVisible {
                HStack(spacing: 8) {
                    Text(item.favorites > 0 ? "\(item.resolution) · \(item.favorites) saves" : item.resolution)
                        .font(Typo.small)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glass(Capsule())
                    SourceChip(origin: Origin.of(item))
                }
                .padding(14)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
    }
}

/// A wallpaper from your library, with the actions.
struct LocalPreviewView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var nav = Navigation.shared
    let id: String
    @State private var image: NSImage?

    private var entry: LibraryEntry? { engine.entries.first { $0.id == id } }

    var body: some View {
        ZStack {
            Color.black.opacity(0.2)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ProgressView()
            }
        }
        .clipped()
        .overlay(alignment: .topLeading) {
            if let entry, nav.controlsVisible, let origin = Origin.of(entry) {
                SourceChip(origin: origin)
                    .padding(14)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .overlay(alignment: .bottom) {
            if let entry, nav.controlsVisible {
                HStack(spacing: 12) {
                    if engine.currentID != entry.id {
                        Button("Set as wallpaper") { engine.setWallpaper(entry) }
                            .buttonStyle(PrimaryButtonStyle())
                            .tip("Use it now")
                    }
                    Button { engine.toggleLike(entry) } label: {
                        Image(systemName: entry.liked == true ? "heart.fill" : "heart")
                            .foregroundColor(entry.liked == true ? .red : .white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("Keep forever")
                    Button { Household.shared.share(entry) } label: {
                        Image(systemName: "person.2").foregroundColor(.white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("Share with your household")
                    Button {
                        if entry.isMine,
                           !Confirm.ask("Delete this photo?", "It is removed from Driftwall's folder. The original stays where it was.", button: "Delete") {
                            return
                        }
                        Navigation.shared.collapse()
                        engine.removeFromLibrary(entry)
                    } label: {
                        Image(systemName: "trash").foregroundColor(.white)
                    }
                    .buttonStyle(IconButtonStyle())
                    .tip("Remove")
                }
                .padding(12)
                .glass(Capsule())
                .padding(18)
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .task {
            guard let entry else { return }
            let url = engine.url(for: entry)
            // The small version is already cached from the tile, so the picture appears at once.
            image = await Thumbnails.load(url, maxPixel: 640)
            if let big = await Thumbnails.load(url, maxPixel: 2800) { image = big }
        }
    }
}

/// An AI wallpaper waiting for review, large, with Keep and Bin.
struct GeneratedPreviewView: View {
    let item: GeneratedItem
    @ObservedObject private var ai = AIStudio.shared
    @ObservedObject private var nav = Navigation.shared
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.2)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ProgressView()
            }
        }
        .clipped()
        .overlay(alignment: .bottom) {
            if nav.controlsVisible {
                HStack(spacing: 12) {
                    Button("Bin") {
                        Navigation.shared.collapse()
                        ai.discard(item)
                    }
                    .buttonStyle(GhostButtonStyle())
                    .tip("Delete it. Driftwall learns to make fewer like it")
                    Button("Keep") {
                        Navigation.shared.collapse()
                        ai.keep(item)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .tip("Add it to your library")
                }
                .padding(12)
                .glass(Capsule())
                .padding(18)
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .task {
            let url = ai.fileURL(item)
            image = await Thumbnails.load(url, maxPixel: 640)
            if let big = await Thumbnails.load(url, maxPixel: 2800) { image = big }
        }
    }
}

/// Esc shrinks the large view back.
struct EscapeToClose: View {
    var body: some View {
        Button("") { Navigation.shared.collapse() }
            .keyboardShortcut(.cancelAction)
            .frame(width: 0, height: 0)
            .opacity(0)
    }
}
