import SwiftUI

@main
struct DriftwallApp: App {
    @StateObject private var library = PhoneLibrary()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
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
