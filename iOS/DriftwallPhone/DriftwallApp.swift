import SwiftUI

@main
struct DriftwallApp: App {
    @StateObject private var library = PhoneLibrary()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .tint(.driftwall)
        }
    }
}

extension Color {
    static let driftwall = Color(red: 1.0, green: 0.55, blue: 0.25)
}
