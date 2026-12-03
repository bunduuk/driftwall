import SwiftUI

struct NowView: View {
    @EnvironmentObject private var library: PhoneLibrary

    private var caption: String {
        if let shown = library.shown, shown.id != library.current?.id { return "Next up, not set yet" }
        let who = library.state.currentBy == "phone" ? "this phone" : (library.mac?.name ?? "your Mac")
        return "Chosen on \(who)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let shown = library.shown {
                        WallpaperImage(id: shown.id, maxPixel: 1000)
                            .aspectRatio(screenRatio, contentMode: .fit)
                            .frame(maxHeight: 440)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .frame(maxWidth: .infinity)

                        Text(caption).font(.subheadline).foregroundStyle(.secondary)

                        TargetPicker()

                        HStack(spacing: 12) {
                            Button {
                                library.apply(shown)
                            } label: {
                                Label(library.actionTitle, systemImage: library.target.icon)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                library.showNext()
                            } label: {
                                Label("Next", systemImage: "forward.fill")
                            }
                            .buttonStyle(.bordered)
                        }
                        .controlSize(.large)
                    } else {
                        ContentUnavailableView("No wallpapers yet", systemImage: "photo",
                                               description: Text("Pull down to fetch them from your Mac."))
                            .padding(.top, 60)
                    }

                    SyncLine().frame(maxWidth: .infinity, alignment: .leading)

                    if !library.shortcutAdded { ShortcutBox() }
                }
                .padding()
            }
            .refreshable { await library.sync() }
            .navigationTitle("Driftwall")
        }
    }
}

/// Shown until the person says the shortcut is added.
struct ShortcutBox: View {
    @EnvironmentObject private var library: PhoneLibrary

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("iPhone only lets Shortcuts change the wallpaper. Add the Driftwall shortcut, then confirm it in the screen Apple shows.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button("Add the shortcut") { library.installShortcut() }
                        .buttonStyle(.borderedProminent)
                    Button("Done") { library.markShortcutAdded(true) }
                        .buttonStyle(.bordered)
                }
            }
        } label: {
            Label("One last step", systemImage: "wand.and.stars")
        }
    }
}
