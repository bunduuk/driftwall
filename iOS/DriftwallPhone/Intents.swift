import AppIntents
import UniformTypeIdentifiers

enum WallpaperChoice: String, AppEnum {
    case sameAsMac
    case next

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Wallpaper"
    static var caseDisplayRepresentations: [WallpaperChoice: DisplayRepresentation] = [
        .sameAsMac: "the same wallpaper as the Mac",
        .next: "the next wallpaper",
    ]
}

/// Hands Shortcuts a picture cut to fit the iPhone. Shortcuts' own Set Wallpaper action then sets it,
/// because iPhone apps are not allowed to set the wallpaper themselves.
struct GetWallpaperIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Driftwall Wallpaper"
    static var description = IntentDescription(
        "Gives a Driftwall wallpaper cut to fit iPhone. Put Set Wallpaper after it.",
        categoryName: "Wallpaper")
    static var openAppWhenRun = false

    @Parameter(title: "Which", default: .sameAsMac)
    var choice: WallpaperChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$choice) from Driftwall")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let (picture, data) = try SyncFolder.pick(next: choice == .next)
        UserDefaults.standard.set(picture.id, forKey: "lastSetID")
        return .result(value: IntentFile(data: data, filename: picture.file, type: .jpeg))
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
