import SwiftUI
#if canImport(ImagePlayground)
import ImagePlayground
#endif

/// Opens Apple's Image Playground with your words filled in. Apple only allows this through its own window,
/// so it is something you press, not something that can run on its own.
struct AppleCard: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var ai = AIStudio.shared
    @State private var prompt = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Apple Image Playground")
            VStack(alignment: .leading, spacing: 14) {
                SettingRow(title: "Use Apple Image Playground", detail: "Turn on to make pictures with Apple Intelligence.") {
                    Toggle("", isOn: $engine.settings.appleAI)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                if engine.settings.appleAI {
                    #if canImport(ImagePlayground)
                    if #available(macOS 15.2, *) {
                        ApplePlaygroundButton(prompt: $prompt)
                    } else {
                        note("Needs macOS 15.2 or newer.")
                    }
                    #else
                    note("This build of Driftwall was made without Apple's Image Playground.")
                    #endif
                }
                Text("Free, with no key. Apple makes the picture through Apple Intelligence, so it needs a supported Mac, and Apple limits how many you can make. It opens Apple's own window, so it cannot run on a schedule. The picture lands in the review tray below, enlarged to 4K.")
                    .font(Typo.small).foregroundColor(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = ai.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(Typo.small).foregroundColor(Theme.text2)
                }
            }
            .card()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Typo.small).foregroundColor(Theme.text2)
    }
}

#if canImport(ImagePlayground)
@available(macOS 15.2, *)
private struct ApplePlaygroundButton: View {
    @Binding var prompt: String
    @Environment(\.supportsImagePlayground) private var supported
    @State private var showing = false
    @State private var sent = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassTextField(placeholder: "Describe it, for example: soft peach and teal silk folds", text: $prompt)
            if supported {
                Button("Open Image Playground") {
                    sent = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    showing = true
                }
                .buttonStyle(PrimaryButtonStyle())
                .tip("Make a picture with Apple's image maker")
            } else {
                Text("Image Playground is not available here. Switch on Apple Intelligence in System Settings (a supported Mac is needed), then come back.")
                    .font(Typo.small).foregroundColor(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .imagePlaygroundSheet(isPresented: $showing, concept: sent.isEmpty ? "abstract wallpaper" : sent) { url in
            let used = sent
            Task { await AIStudio.shared.addFromApple(file: url, prompt: used) }
        }
    }
}
#endif
