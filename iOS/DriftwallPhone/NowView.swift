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
                VStack(spacing: 18) {
                    if let shown = library.shown {
                        WallpaperImage(id: shown.id, maxPixel: 1000)
                            .aspectRatio(screenRatio, contentMode: .fit)
                            .frame(maxHeight: 460)
                            .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 38, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                            .frame(maxWidth: .infinity)

                        Label(caption, systemImage: "circle.fill")
                            .labelStyle(CaptionLabel())

                        VStack(spacing: 14) {
                            TargetPicker()
                            HStack(spacing: 10) {
                                Button {
                                    library.apply(shown)
                                } label: {
                                    Label(library.actionTitle, systemImage: library.target.icon)
                                }
                                .buttonStyle(PrimaryButton())

                                Button {
                                    library.showNext()
                                } label: {
                                    Label("Next", systemImage: "forward.fill")
                                }
                                .buttonStyle(SecondaryButton())
                            }
                        }
                        .card()
                    } else {
                        ContentUnavailableView("No wallpapers yet", systemImage: "photo",
                                               description: Text("Pull down to fetch them from your Mac."))
                            .padding(.top, 60)
                    }

                    SyncLine()

                    if !library.shortcutAdded { ShortcutBox() }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .refreshable { await library.sync() }
            .navigationTitle("Driftwall")
        }
    }
}

/// The caption under the picture: a small orange dot and a line of text.
private struct CaptionLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(Color.driftwall)
            configuration.title.font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Shown until the person says the shortcut is added.
struct ShortcutBox: View {
    @EnvironmentObject private var library: PhoneLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("One last step", systemImage: "wand.and.stars")
                .font(.headline)
                .foregroundStyle(Color.driftwall)
            Text("iPhone only lets Shortcuts change the wallpaper. Add the Driftwall shortcut, then confirm it in the screen Apple shows.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Add the shortcut") { library.installShortcut() }
                    .buttonStyle(PrimaryButton())
                Button("Done") { library.markShortcutAdded(true) }
                    .buttonStyle(SecondaryButton())
            }
        }
        .card()
    }
}
