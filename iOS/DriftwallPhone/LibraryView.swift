import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @State private var heartsOnly = false

    private var shown: [StoredPicture] {
        heartsOnly ? library.pictures.filter(\.liked) : library.pictures
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(library.pictures.count) on this phone" + (heartsOnly ? " · \(shown.count) hearted" : ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)

                    if shown.isEmpty {
                        ContentUnavailableView(heartsOnly ? "No hearts yet" : "No wallpapers yet",
                                               systemImage: heartsOnly ? "heart" : "photo")
                            .padding(.top, 40)
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(shown) { picture in
                                NavigationLink(value: picture) { Cell(picture: picture) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .refreshable { await library.sync() }
            .navigationTitle("Library")
            .toolbar {
                Button {
                    heartsOnly.toggle()
                } label: {
                    Image(systemName: heartsOnly ? "heart.fill" : "heart")
                        .foregroundStyle(Color.driftwall)
                }
            }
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
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isCurrent ? Color.driftwall : Color.hairline, lineWidth: isCurrent ? 3 : 1)
                }
                .overlay(alignment: .topTrailing) {
                    if picture.liked {
                        Image(systemName: "heart.fill")
                            .font(.caption)
                            .foregroundStyle(Color.driftwall)
                            .padding(7)
                    }
                }
        }
    }
}

/// One wallpaper, full size, with the choice of where to set it.
struct PictureView: View {
    let picture: StoredPicture

    var body: some View {
        VStack(spacing: 12) {
            WallpaperImage(id: picture.id, maxPixel: 1400)
                .aspectRatio(screenRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            ControlDock(picture: picture)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .navigationTitle("Wallpaper")
        .navigationBarTitleDisplayMode(.inline)
    }
}
