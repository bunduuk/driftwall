import Foundation

enum Config {
    /// The name the shortcut must have for the app to run it. The ready-made shortcut bundled in the app has this name.
    static let shortcutName = "Driftwall"

    /// The signed shortcut file shipped inside the app (Driftwall.shortcut).
    static var shortcutFile: URL? { Bundle.main.url(forResource: "Driftwall", withExtension: "shortcut") }
}
