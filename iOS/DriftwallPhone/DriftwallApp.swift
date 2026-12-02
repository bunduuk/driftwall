import SwiftUI

@main
struct DriftwallApp: App {
    @StateObject private var library = PhoneLibrary()

    init() {
        // Anything the pages do not cover shows this dark colour, not hard black.
        UIWindow.appearance().backgroundColor = UIColor(red: 0.07, green: 0.05, blue: 0.05, alpha: 1)

        // The system tab bar: frosted glass over the glow, the same whether or not a page is scrolled.
        let bar = UITabBarAppearance()
        bar.configureWithDefaultBackground()
        bar.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        bar.backgroundColor = .clear
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.background.ignoresSafeArea())
                .preferredColorScheme(.dark)
                .tint(Palette.orange)
        }
    }
}

enum Palette {
    static let orange = Color(red: 1.0, green: 0.55, blue: 0.25)
    static let teal = Color(red: 0.10, green: 0.42, blue: 0.45)
    static let background = LinearGradient(
        colors: [Color(red: 0.03, green: 0.10, blue: 0.12), Color(red: 0.08, green: 0.06, blue: 0.05)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}
