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
    var localizedStringResource: LocalizedStringResource { "There are no wallpapers on this phone yet. Open Driftwall near your Mac to fetch some." }
}

/// Hands Shortcuts a picture already on the phone, cut to its screen. Shortcuts' own Set Wallpaper action then
/// sets it, because iPhone apps are not allowed to set the wallpaper themselves.
struct GetWallpaperIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Driftwall Wallpaper"
    static var description = IntentDescription(
        "Gives a Driftwall wallpaper that fits this iPhone. Put Set Wallpaper after it.",
        categoryName: "Wallpaper")
    static var openAppWhenRun = false

    @Parameter(title: "Which", default: .current)
    var choice: WallpaperChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$choice) from Driftwall")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        // If the Mac is close, catch up first. If not, the pictures already here are used.
        let state = Storage.state()
        if Storage.mac != nil, Date().timeIntervalSince(state.syncedAt ?? .distantPast) > 300 {
            try? await MacLink.sync(overall: 20, findTimeout: 3)
        }
        let state2 = Storage.state()
        let list = state2.pictures.filter { Storage.data(for: $0.id) != nil }
        guard !list.isEmpty else { throw NoWallpaper() }

        var picked = list.first { $0.id == state2.currentID } ?? list[0]
        if choice == .next {
            let index = list.firstIndex { $0.id == state2.currentID } ?? -1
            picked = list[(index + 1) % list.count]
            Storage.update { $0.currentID = picked.id; $0.currentBy = "phone"; $0.currentAt = Date(); $0.pendingChoice = picked.id }
            await MacLink.choose(picked.id)
        }
        guard let data = Storage.data(for: picked.id) else { throw NoWallpaper() }
        return .result(value: IntentFile(data: data, filename: picked.id + ".jpg", type: .jpeg))
    }
}

struct DriftwallShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GetWallpaperIntent(),
                    phrases: ["Get a wallpaper from \(.applicationName)"],
                    shortTitle: "Get Wallpaper",
                    systemImageName: "photo.on.rectangle")
    }
}
