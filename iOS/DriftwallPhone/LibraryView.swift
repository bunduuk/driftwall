import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var heartsOnly = false

    private var shown: [StoredPicture] {
        heartsOnly ? library.pictures.filter(\.liked) : library.pictures
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(heartsOnly ? shown.count : library.pictures.count)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(heartsOnly ? "hearted" : "wallpapers on this phone")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !heartsOnly {
                        let hearted = library.pictures.filter(\.liked).count
                        if hearted > 0 {
                            Label("\(hearted)", systemImage: "heart.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.driftwall)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Color.card, in: Capsule())
                        }
                    }
                }
                .padding(.leading, 4)
                .padding(.top, 4)

                if shown.isEmpty {
                    ContentUnavailableView(heartsOnly ? "No hearts yet" : "No wallpapers yet",
                                           systemImage: heartsOnly ? "heart" : "photo")
                        .padding(.top, 40)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(shown) { picture in
                            Button {
                                library.previewID = picture.id
                                dismiss()
                            } label: { Cell(picture: picture) }
                            .contextMenu {
                                Button(picture.liked ? "Remove heart" : "Heart",
                                       systemImage: picture.liked ? "heart.slash" : "heart") {
                                    library.toggleLike(picture)
                                }
                            }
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
