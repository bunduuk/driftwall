import SwiftUI

@main
struct NivraApp: App {
    @StateObject private var library = PhoneLibrary()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .tint(.nivra)
        }
    }
}

extension Color {
    static let nivra = Color(red: 1.0, green: 0.55, blue: 0.25)
}
