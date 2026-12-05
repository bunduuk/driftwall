import Foundation

enum Config {
    /// The name the shortcut must have for the app to run it. The ready-made shortcut bundled in the app has this name.
    static let shortcutName = "Nivra"

    /// A signed shortcut file shipped inside the app (Nivra.shortcut), if one was added to the project.
    /// Without it the app explains how to make the shortcut in a few taps.
    static var shortcutFile: URL? { Bundle.main.url(forResource: "Nivra", withExtension: "shortcut") }
}
