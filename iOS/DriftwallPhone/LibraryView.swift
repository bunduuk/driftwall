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
                hero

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

    /// A bold banner with the count, a few thumbnails and the hearted total. Flat gradient only.
    private var hero: some View {
        let hearted = library.pictures.filter(\.liked).count
        let count = heartsOnly ? shown.count : library.pictures.count
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count)")
                    .font(.system(size: 72, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(heartsOnly ? "HEARTED WALLPAPERS" : "WALLPAPERS ON THIS PHONE")
                    .font(.caption.weight(.heavy))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.85))
                if !heartsOnly && hearted > 0 {
                    Label("\(hearted) hearted", systemImage: "heart.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color(red: 0.55, green: 0.1, blue: 0.2))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white, in: Capsule())
                        .padding(.top, 8)
                }
            }
            Spacer(minLength: 0)
            // A small fan of the first few pictures.
            ZStack {
                ForEach(Array(shown.prefix(3).enumerated()), id: \.element.id) { index, picture in
                    WallpaperImage(id: picture.id, maxPixel: 200)
                        .frame(width: 62, height: 62 / screenRatio)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white, lineWidth: 2))
                        .rotationEffect(.degrees(Double(index - 1) * 9))
                        .offset(x: CGFloat(index - 1) * 16)
                }
            }
            .frame(width: 96, height: 100)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(
            LinearGradient(colors: [Color(red: 1.0, green: 0.45, blue: 0.2), Color(red: 0.95, green: 0.2, blue: 0.5)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous))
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
