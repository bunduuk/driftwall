import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @State private var heartsOnly = false

    private var shown: [StoredPicture] {
        heartsOnly ? library.pictures.filter(\.liked) : library.pictures
    }

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(library.pictures.count)")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.driftwall)
                        Text("wallpapers on this phone").foregroundStyle(.secondary)
                    }

                    Picker("Show", selection: $heartsOnly) {
                        Text("All").tag(false)
                        Text("Hearts").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if shown.isEmpty {
                        ContentUnavailableView(heartsOnly ? "No hearts yet" : "No wallpapers yet",
                                               systemImage: heartsOnly ? "heart" : "photo")
                            .padding(.top, 40)
                    } else {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(shown) { picture in
                                NavigationLink(value: picture) { Cell(picture: picture) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
            }
            .refreshable { await library.sync() }
            .navigationTitle("Library")
            .navigationDestination(for: StoredPicture.self) { PictureView(picture: $0) }
        }
    }

    private struct Cell: View {
        @EnvironmentObject private var library: PhoneLibrary
        let picture: StoredPicture

        var body: some View {
            let isCurrent = picture.id == library.current?.id
            WallpaperImage(id: picture.id, maxPixel: 300)
                .aspectRatio(screenRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.driftwall, lineWidth: 3)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if picture.liked {
                        Image(systemName: "heart.fill")
                            .font(.caption)
                            .foregroundStyle(Color.driftwall)
                            .padding(6)
                    }
                }
        }
    }
}

/// One wallpaper, full size, with the choice of where to set it.
struct PictureView: View {
    @EnvironmentObject private var library: PhoneLibrary
    let picture: StoredPicture

    private var liked: Bool { library.pictures.first { $0.id == picture.id }?.liked ?? picture.liked }

    var body: some View {
        VStack(spacing: 16) {
            WallpaperImage(id: picture.id, maxPixel: 1400)
                .aspectRatio(screenRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            TargetPicker()

            Button {
                library.apply(picture)
            } label: {
                Label(library.actionTitle, systemImage: library.target.icon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
        .navigationTitle("Wallpaper")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                library.toggleLike(picture)
            } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
            }
        }
    }
}
