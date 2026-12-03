import SwiftUI

/// Pairing until a Mac is linked, then the three tabs. Standard iOS views only: no custom backgrounds.
struct RootView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @Environment(\.scenePhase) private var phase
    @State private var lastAuto = Date.distantPast

    var body: some View {
        Group {
            if library.isPaired {
                TabView {
                    NowView()
                        .tabItem { Label("Now", systemImage: "photo") }
                    LibraryView()
                        .tabItem { Label("Library", systemImage: "square.grid.2x2") }
                    SettingsView()
                        .tabItem { Label("Settings", systemImage: "gearshape") }
                }
            } else {
                PairView()
            }
        }
        .onAppear { autoSync() }
        .onChange(of: phase) { _, new in if new == .active { autoSync() } }
        .onOpenURL { _ in library.reload() }   // back from the shortcut
    }

    /// Syncs when the app opens, at most once a minute.
    private func autoSync() {
        guard Date().timeIntervalSince(lastAuto) > 60 else { return }
        lastAuto = Date()
        library.reload()
        Task { await library.sync() }
    }
}

/// Width over height of this phone's screen.
var screenRatio: CGFloat {
    let size = Storage.screenSize
    return size.height > 0 ? CGFloat(size.width) / CGFloat(size.height) : 9.0 / 19.5
}

// MARK: - The look
// Flat colours only: pure black behind, dark grey cards, one orange accent. No blur, glow or shadow,
// so iOS draws every screen at once and nothing changes colour while a page loads.

extension Color {
    static let card = Color(white: 0.11)
    static let field = Color(white: 0.17)
    static let hairline = Color.white.opacity(0.08)
}

extension View {
    /// A dark rounded panel.
    func card(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1))
    }
}

/// The main action: a full orange pill.
struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Color.driftwall, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A quieter action: a grey pill.
struct SecondaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 11)
            .padding(.horizontal, 18)
            .background(Color.field, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A row of pills where one is picked. Picking only selects.
struct Chips<T: Hashable>: View {
    let options: [T]
    @Binding var selection: T
    let title: (T) -> String
    var icon: (T) -> String? = { _ in nil }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.self) { option in
                let on = option == selection
                Button {
                    selection = option
                } label: {
                    HStack(spacing: 6) {
                        if let name = icon(option) { Image(systemName: name) }
                        Text(title(option)).lineLimit(1)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(on ? Color.black : Color.white.opacity(0.85))
                    .background(on ? Color.driftwall : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.field, in: Capsule())
    }
}

/// A small heading above a card.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1)
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
    }
}

/// A line with a name on the left and a value on the right.
struct InfoRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

/// Phone, Mac or Both. Only chooses; it never changes a wallpaper by itself.
struct TargetPicker: View {
    @EnvironmentObject private var library: PhoneLibrary

    var body: some View {
        Chips(options: WallpaperTarget.allCases,
              selection: Binding(get: { library.target }, set: { library.setTarget($0) }),
              title: { $0.title },
              icon: { $0.icon })
    }
}

/// One line about the link to the Mac: syncing, an error, or when it last synced.
struct SyncLine: View {
    @EnvironmentObject private var library: PhoneLibrary

    var body: some View {
        Group {
            if library.syncing {
                if let p = library.progress, p.total > 0 {
                    Text("Fetching \(p.done) of \(p.total)…")
                } else {
                    Text("Looking for your Mac…")
                }
            } else if let message = library.message {
                Text(message).foregroundStyle(.red)
            } else if let notice = library.notice {
                Text(notice)
            } else if let synced = library.state.syncedAt {
                Text("Synced \(synced.formatted(.relative(presentation: .named)))")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

/// The controls under a picture: where to set it, then the buttons. Used on Now and on a single picture.
struct ControlDock: View {
    @EnvironmentObject private var library: PhoneLibrary
    let picture: StoredPicture
    var showNext = false

    private var liked: Bool { library.pictures.first { $0.id == picture.id }?.liked ?? picture.liked }

    var body: some View {
        VStack(spacing: 10) {
            TargetPicker()
            HStack(spacing: 8) {
                Button {
                    library.apply(picture)
                } label: {
                    Label(library.actionTitle, systemImage: library.target.icon)
                }
                .buttonStyle(PrimaryButton())

                if showNext {
                    Button { library.showNext() } label: { Image(systemName: "forward.fill") }
                        .buttonStyle(SecondaryButton())
                }
                Button { library.toggleLike(picture) } label: {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? Color.driftwall : .white)
                }
                .buttonStyle(SecondaryButton())
            }
        }
        .card(padding: 12)
    }
}
