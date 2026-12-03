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

/// Phone, Mac or Both. Only chooses; it never changes a wallpaper by itself.
struct TargetPicker: View {
    @EnvironmentObject private var library: PhoneLibrary

    var body: some View {
        Picker("Change wallpaper on", selection: Binding(get: { library.target }, set: { library.setTarget($0) })) {
            ForEach(WallpaperTarget.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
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
    }
}
