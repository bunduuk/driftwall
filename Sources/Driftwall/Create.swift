import SwiftUI
import UniformTypeIdentifiers

/// Holds the prompt of the day and how many pictures you have dropped in this session.
@MainActor
final class Studio: ObservableObject {
    static let shared = Studio()

    @Published var idea = PromptIdeas.today()
    @Published var droppedCount = 0
}

// MARK: - Page

struct CreatePage: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var studio = Studio.shared
    @State private var copied: String?
    @State private var newPrompt = ""
    @State private var dropping = false

    var body: some View {
        PageScaffold {
            PageHeader(title: "Create", subtitle: "Make AI wallpapers, use Apple's image maker, or bring in images from other tools.")
            AICard()
            AppleCard()
            promptCard
            dropCard
        }
    }

    // MARK: Prompt of the day

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Prompt of the day")
            VStack(alignment: .leading, spacing: 14) {
                Text(studio.idea)
                    .font(.system(size: 16, weight: .medium))
                    .textSelection(.enabled)
                Text("Copy it into a free tool, save the picture, then drop it in the box below.")
                    .font(Typo.small).foregroundColor(Theme.text2)

                FlowLayout(spacing: 10) {
                    Button(copied == "image" ? "Copied" : "Copy prompt") {
                        copy(PromptIdeas.imagePrompt(studio.idea), key: "image")
                    }
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    .tip("Copy the image prompt")

                    Button("Another idea") { studio.idea = PromptIdeas.another(than: studio.idea, mine: engine.settings.myPrompts) }
                        .buttonStyle(GhostButtonStyle())
                        .tip("Show a different prompt")
                }

                Divider().overlay(Color.white.opacity(0.08))

                Text("Your own prompts")
                    .font(Typo.small).foregroundColor(Theme.text2)
                HStack(spacing: 10) {
                    GlassTextField(placeholder: "Write your own idea", text: $newPrompt)
                    Button("Use") {
                        let text = newPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        studio.idea = text
                        newPrompt = ""
                    }
                    .buttonStyle(GhostButtonStyle())
                    .tip("Show it above so you can copy it")
                    Button("Save") {
                        let text = newPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty, !engine.settings.myPrompts.contains(text) else { return }
                        engine.settings.myPrompts.append(text)
                        studio.idea = text
                        newPrompt = ""
                    }
                    .buttonStyle(GhostButtonStyle())
                    .tip("Keep it. Saved prompts join Another idea and the daily AI wallpapers")
                }
                ForEach(engine.settings.myPrompts, id: \.self) { saved in
                    HStack(spacing: 10) {
                        Button(saved) { studio.idea = saved }
                            .buttonStyle(.plain)
                            .font(Typo.small).foregroundColor(Theme.text)
                            .lineLimit(1)
                            .tip("Show this prompt above")
                        Spacer(minLength: 0)
                        Button {
                            engine.settings.myPrompts.removeAll { $0 == saved }
                        } label: { Image(systemName: "trash").font(.system(size: 12)) }
                            .buttonStyle(.plain).foregroundColor(Theme.text3)
                            .tip("Delete this prompt")
                    }
                }

                HStack(alignment: .center, spacing: 10) {
                    Text("Open").font(Typo.small).foregroundColor(Theme.text2)
                    openButton("Claude", "https://claude.ai/new")
                    openButton("ChatGPT", "https://chatgpt.com")
                    openButton("Firefly", "https://firefly.adobe.com")
                    Spacer(minLength: 0)
                }
            }
            .card()
        }
    }

    private func openButton(_ title: String, _ url: String) -> some View {
        Button(title) {
            if let link = URL(string: url) { NSWorkspace.shared.open(link) }
        }
        .buttonStyle(GhostButtonStyle())
        .tip("Open \(title) in your browser")
    }

    private func copy(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if copied == key { copied = nil } }
    }

    // MARK: Drop zone

    private var dropCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Drop images here")
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text("Drag pictures here from Finder, your browser or any AI tool")
                        .foregroundColor(Theme.text2)
                }
                .frame(maxWidth: .infinity, minHeight: 130)
                .background(dropping ? Theme.orange.opacity(0.12) : Color.white.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(dropping ? Theme.orange : Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                )
                .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
                    ImageDrop.load(providers) { count in
                        studio.droppedCount += count
                        ImageDrop.report(count)
                    }
                    return true
                }

                HStack(spacing: 12) {
                    Button("Choose pictures...") {
                        ImageDrop.choose { count in
                            studio.droppedCount += count
                            ImageDrop.report(count)
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(compact: true))
                    Text(studio.droppedCount == 0 ? "Nothing added yet" : "\(studio.droppedCount) added this session")
                        .font(Typo.small).foregroundColor(Theme.text2)
                }
                Text("You can also drag pictures onto the Driftwall icon in the menu bar, or anywhere in this window.")
                    .font(Typo.small).foregroundColor(Theme.text3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
        }
    }
}
