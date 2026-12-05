import AppIntents
import UniformTypeIdentifiers

enum WallpaperChoice: String, AppEnum {
    case current
    case next

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Wallpaper"
    static var caseDisplayRepresentations: [WallpaperChoice: DisplayRepresentation] = [
        .current: "the current wallpaper",
        .next: "the next wallpaper",
    ]
}

struct NoWallpaper: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "There are no wallpapers on this phone yet. Open Nivra near your Mac to fetch some." }
}

/// Hands Shortcuts a picture already on the phone, cut to its screen. Shortcuts' own Set Wallpaper action then
/// sets it, because iPhone apps are not allowed to set the wallpaper themselves.
struct GetWallpaperIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Nivra Wallpaper"
    static var description = IntentDescription(
        "Gives a Nivra wallpaper that fits this iPhone. Put Set Wallpaper after it.",
        categoryName: "Wallpaper")
    static var openAppWhenRun = false

    @Parameter(title: "Which", default: .current)
    var choice: WallpaperChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$choice) from Nivra")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        // The app picks a wallpaper and then starts this, so that case must be quick: no catching up, no waiting.
        // Run on its own (an automation), catch up with the Mac at most once an hour, and only briefly.
        let before = Storage.state()
        let fromApp = before.pendingApply != nil
        if !fromApp, Storage.mac != nil, Date().timeIntervalSince(before.syncedAt ?? .distantPast) > 3600 {
            try? await MacLink.sync(overall: 15, findTimeout: 2)
        }
        let state = Storage.state()
        // Only checks the files are there; reading them all would load every picture into memory.
        let list = state.pictures.filter { Storage.exists($0.id) }
        guard !list.isEmpty else { throw NoWallpaper() }
        let target = Storage.target

        var picked = list.first { $0.id == state.currentID } ?? list[0]
        if let wanted = state.pendingApply, let chosen = list.first(where: { $0.id == wanted }) {
            // The app already picked one for this phone, so use it rather than moving on.
            picked = chosen
            Storage.update { $0.pendingApply = nil }
        } else if choice == .next || Storage.rotateOnRun {
            let index = list.firstIndex { $0.id == state.currentID } ?? -1
            picked = list[(index + 1) % list.count]
            Storage.update {
                $0.currentID = picked.id
                $0.currentBy = "phone"
                $0.currentAt = Date()
                if target.pushesToMac { $0.pendingChoice = picked.id }
            }
        }
        // From the app, the Mac has already been told.
        if target.pushesToMac, !fromApp { await MacLink.push() }

        // Mac only: give back the picture the phone already has, so the phone's wallpaper stays as it is.
        var give = picked.id
        if target.setsPhone {
            Storage.update { $0.phoneShownID = picked.id }
        } else if let shown = state.phoneShownID, Storage.exists(shown) {
            give = shown
        }
        guard let data = Storage.data(for: give) else { throw NoWallpaper() }
        return .result(value: IntentFile(data: data, filename: give + ".jpg", type: .jpeg))
    }
}

struct NivraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GetWallpaperIntent(),
                    phrases: ["Get a wallpaper from \(.applicationName)"],
                    shortTitle: "Get Wallpaper",
                    systemImageName: "photo.on.rectangle")
    }
}
