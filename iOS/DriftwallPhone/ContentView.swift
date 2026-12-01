import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var library: PhoneLibrary

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.background.ignoresSafeArea()
                if library.isSetUp {
                    LibraryGrid()
                } else {
                    SetupView()
                }
            }
        }
    }
}

// MARK: - First run

struct SetupView: View {
    @EnvironmentObject var library: PhoneLibrary
    @State private var picking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Driftwall").font(.largeTitle.bold())
                Text("Your Mac's wallpapers, cut to fit your iPhone, and the same wallpaper on both.")
                    .font(.title3).foregroundStyle(.secondary)

                Step(number: 1, text: "On your Mac, open Driftwall, go to Devices and turn on Sync with iPhone. Give it a few minutes to prepare the pictures.")
                Step(number: 2, text: "Make sure this iPhone uses iCloud Drive with the same Apple ID as the Mac.")
                Step(number: 3, text: "Press the button below, go to iCloud Drive, select the Driftwall Sync folder and press Open.")

                Button {
                    picking = true
                } label: {
                    Label("Choose the Driftwall Sync folder", systemImage: "folder")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)

                if let message = library.message {
                    Text(message).font(.footnote).foregroundStyle(Palette.orange)
                }
            }
            .padding(24)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): library.setFolder(url)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
    }
}

struct Step: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline).frame(width: 28, height: 28)
                .background(Palette.orange.opacity(0.2), in: Circle())
                .foregroundStyle(Palette.orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - The wallpapers

struct LibraryGrid: View {
    @EnvironmentObject var library: PhoneLibrary
    @Environment(\.scenePhase) private var phase
    @State private var selected: PhonePicture?
    @State private var showGuide = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        ScrollView {
            if let message = library.message {
                Text(message)
                    .font(.footnote).foregroundStyle(Palette.orange)
                    .padding(.horizontal).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let current = library.current, let picture = library.pictures.first(where: { $0.id == current.id }) {
                NowCard(picture: picture, by: current.by) { selected = picture }
                    .padding(.horizontal)
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(library.pictures) { picture in
                    Button { selected = picture } label: {
                        Thumb(picture: picture)
                            .overlay(alignment: .topTrailing) {
                                if picture.liked {
                                    Image(systemName: "heart.fill").font(.caption)
                                        .foregroundStyle(Palette.orange).padding(6)
                                }
                            }
                            .overlay {
                                if picture.id == library.current?.id {
                                    RoundedRectangle(cornerRadius: 12).stroke(Palette.orange, lineWidth: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .refreshable { await library.reload() }
        .overlay {
            if library.loading && library.pictures.isEmpty { ProgressView() }
        }
        .navigationTitle("Driftwall")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showGuide = true } label: { Label("Set up automatic changes", systemImage: "clock.arrow.circlepath") }
                    Button { library.runShortcut() } label: { Label("Set the wallpaper now", systemImage: "photo.on.rectangle") }
                    Divider()
                    Button(role: .destructive) { library.forgetFolder() } label: { Label("Choose another folder", systemImage: "folder") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $selected) { picture in
            PictureView(picture: picture)
        }
        .sheet(isPresented: $showGuide) { AutomationGuide() }
        .task { await library.reload() }
        .onChange(of: phase) { _, now in
            if now == .active { Task { await library.reload() } }
        }
    }
}

struct NowCard: View {
    let picture: PhonePicture
    let by: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Thumb(picture: picture).frame(width: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Showing now").font(.headline)
                    Text(by == "phone" ? "Chosen on this iPhone" : "Chosen on your Mac")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

struct Thumb: View {
    let picture: PhonePicture
    var maxPixel = 400
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.06))
            .aspectRatio(CGFloat(SyncFormat.phoneWidth) / CGFloat(SyncFormat.phoneHeight), contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .task(id: picture.id) {
                let loaded = await Thumbnails.shared.image(for: picture, maxPixel: maxPixel)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

// MARK: - One picture

struct PictureView: View {
    @EnvironmentObject var library: PhoneLibrary
    @Environment(\.dismiss) private var dismiss
    let picture: PhonePicture

    var body: some View {
        VStack(spacing: 18) {
            Thumb(picture: picture, maxPixel: 1400)
                .padding(.horizontal, 40)
            Text("This becomes the wallpaper on your iPhone and your Mac. The Mac changes within a minute.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            Button {
                library.use(picture)
                dismiss()
            } label: {
                Label("Use this wallpaper", systemImage: "checkmark")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 30)
        }
        .padding(.vertical, 24)
        .presentationDetents([.large])
        .presentationBackground(.ultraThinMaterial)
    }
}

// MARK: - Shortcuts guide

struct AutomationGuide: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Apple only lets the Shortcuts app change the wallpaper, so Driftwall works through a shortcut. You set it up once.")
                        .foregroundStyle(.secondary)

                    Text("Make the shortcut").font(.headline)
                    Step(number: 1, text: "Open Shortcuts and press + to make a new shortcut. Name it exactly Driftwall.")
                    Step(number: 2, text: "Add the action Get Driftwall Wallpaper. Leave it on \"the same wallpaper as the Mac\", or pick \"the next wallpaper\" to let the phone choose.")
                    Step(number: 3, text: "Add the action Set Wallpaper. Choose the wallpaper to change, then open its options and turn off Show Preview.")

                    Text("Make it run by itself").font(.headline)
                    Step(number: 4, text: "In Shortcuts, go to Automation and press +. Choose Time of Day (add one for each time you want), or Charger to change when you plug in.")
                    Step(number: 5, text: "Choose Run Immediately, then pick the Driftwall shortcut.")

                    Text("If it ever stops with an error, run it again: Apple's Set Wallpaper action sometimes fails on the first try.")
                        .font(.footnote).foregroundStyle(.secondary)

                    Button {
                        if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
            }
            .navigationTitle("Automatic changes")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
