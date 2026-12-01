import Foundation

enum Config {
    /// The shared link to the ready-made Driftwall shortcut (Shortcuts, Share, Copy iCloud Link).
    /// When this is filled in, the app can add the shortcut with one tap. Until then it shows the manual steps.
    static let shortcutInstallURL = ""

    /// The name the shortcut must have for the app to run it.
    static let shortcutName = "Driftwall"
}
