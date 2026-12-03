import SwiftUI

/// The home screen: the chosen wallpaper fills the whole screen, with the controls on top of it.
/// Library and Settings open from the two round buttons at the top.
struct HomeView: View {
    @EnvironmentObject private var library: PhoneLibrary

    private var caption: String {
        if let shown = library.shown, shown.id != library.current?.id { return "Next up, not set yet" }
        let who = library.state.currentBy == "phone" ? "this phone" : (library.mac?.name ?? "your Mac")
        return "Chosen on \(who)"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if let shown = library.shown {
                    WallpaperImage(id: shown.id, maxPixel: 1600)
                        .id(shown.id)
                        .transition(.opacity)
                        .ignoresSafeArea()

                    // Darker at the top and bottom so the buttons and text stay readable on any picture.
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 150)
                        Spacer()
                        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 300)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                VStack(spacing: 12) {
                    Spacer()
                    if let shown = library.shown {
                        if !library.shortcutAdded { ShortcutBanner() }
                        ControlDock(picture: shown, showNext: true, translucent: true)
                    } else {
                        ContentUnavailableView("No wallpapers yet", systemImage: "photo",
                                               description: Text("Open Settings and press Sync now."))
                        Spacer()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .animation(.easeInOut(duration: 0.35), value: library.shown?.id)
            // The bar stays (transparent) instead of being hidden, so pushing Library or Settings
            // does not make the bar jump in and shift the page.
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { captionPill }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 10) {
                        NavigationLink { LibraryView() } label: { RoundIcon(name: "square.grid.2x2") }
                        NavigationLink { SettingsView() } label: { RoundIcon(name: "gearshape") }
                    }
                }
            }
        }
    }

    @ViewBuilder private var captionPill: some View {
        if library.shown != nil {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Circle().fill(Color.driftwall).frame(width: 6, height: 6)
                    Text(caption).font(.footnote.weight(.medium)).lineLimit(1)
                }
                SyncLine()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

private struct RoundIcon: View {
    let name: String
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 42, height: 42)
            .background(Color.black.opacity(0.5), in: Circle())
    }
}

/// A slim reminder, shown until the person says the shortcut is added.
struct ShortcutBanner: View {
    @EnvironmentObject private var library: PhoneLibrary

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wand.and.stars").foregroundStyle(Color.driftwall)
            Text("Add the shortcut to set wallpapers on this phone")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Add") { library.installShortcut() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.driftwall)
            Button("Done") { library.markShortcutAdded(true) }
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(12)
        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
