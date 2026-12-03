import SwiftUI

/// One screen, no scrolling: the picture takes the room there is, the controls sit under it.
struct NowView: View {
    @EnvironmentObject private var library: PhoneLibrary

    private var caption: String {
        if let shown = library.shown, shown.id != library.current?.id { return "Next up, not set yet" }
        let who = library.state.currentBy == "phone" ? "this phone" : (library.mac?.name ?? "your Mac")
        return "Chosen on \(who)"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let shown = library.shown {
                    WallpaperImage(id: shown.id, maxPixel: 1000)
                        .aspectRatio(screenRatio, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    HStack(spacing: 8) {
                        Circle().fill(Color.driftwall).frame(width: 6, height: 6)
                        Text(caption).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 8)
                        SyncLine()
                    }
                    .padding(.horizontal, 6)

                    if !library.shortcutAdded { ShortcutBanner() }

                    ControlDock(picture: shown, showNext: true)
                } else {
                    Spacer()
                    ContentUnavailableView("No wallpapers yet", systemImage: "photo",
                                           description: Text("Open Settings and press Sync now."))
                    SyncLine()
                    Spacer()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .navigationTitle("Driftwall")
            .navigationBarTitleDisplayMode(.inline)
        }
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
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Add") { library.installShortcut() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.driftwall)
            Button("Done") { library.markShortcutAdded(true) }
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .card(padding: 12)
    }
}
