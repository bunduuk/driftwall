import SwiftUI

/// Keyboard shortcuts that work from any app.
struct ShortcutsGroup: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        SettingsGroup(title: "Shortcuts") {
            SettingRow(title: "Keyboard shortcuts", detail: "Hold Control, Option and Command, then press the letter.") {
                Toggle("", isOn: $engine.settings.shortcutsEnabled)
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
            }
            if engine.settings.shortcutsEnabled {
                Divider().overlay(Color.white.opacity(0.08))
                SettingRow(title: "Next wallpaper") { letterPicker($engine.settings.nextKey) }
                Divider().overlay(Color.white.opacity(0.08))
                SettingRow(title: "Like the current wallpaper") { letterPicker($engine.settings.likeKey) }
            }
        }
    }

    private func letterPicker(_ selection: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text("⌃⌥⌘").foregroundColor(Theme.text2)
            GlassMenu(selection: selection, options: HotKeys.letters.map { ($0, $0) }, width: 58)
        }
    }
}

/// Lets your hearts and dislikes shape what gets downloaded.
struct LearningGroup: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        SettingsGroup(title: "Styles and learning") {
            SettingRow(title: "Self-tune how often", detail: "Styles whose pictures you keep show more, ones you skip show less.") {
                Toggle("", isOn: $engine.settings.autoTune)
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
            }
            Divider().overlay(Color.white.opacity(0.08))
            SettingRow(title: "Swap styles that run dry", detail: "A style with nothing new is swapped for a suggestion. Undo is in Styles.") {
                Toggle("", isOn: $engine.settings.autoSwapDry)
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
            }
            Divider().overlay(Color.white.opacity(0.08))
            SettingRow(title: "Learn from my likes",
                       detail: "Liked styles and colours show up more, disliked ones less. A heart also fetches a few similar ones.") {
                Toggle("", isOn: $engine.settings.learnFromLikes)
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
            }
            if engine.settings.learnFromLikes {
                Divider().overlay(Color.white.opacity(0.08))
                if engine.learnedLikes.isEmpty && engine.learnedFewer.isEmpty && engine.learnedColors.isEmpty {
                    Text("Nothing learned yet. Heart or dislike a few wallpapers.")
                        .font(Typo.small).foregroundColor(Theme.text2)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        if !engine.learnedLikes.isEmpty {
                            Text("More of: " + engine.learnedLikes.joined(separator: ", ")).font(Typo.body)
                        }
                        if !engine.learnedFewer.isEmpty {
                            Text("Less of: " + engine.learnedFewer.joined(separator: ", ")).font(Typo.body)
                        }
                    }
                    if !engine.learnedColors.isEmpty {
                        HStack(spacing: 10) {
                            Text("Colours you like:").font(Typo.body)
                            ForEach(engine.learnedColors, id: \.self) { hex in
                                Circle().fill(WallColors.color(hex)).frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(Color.white.opacity(0.3)))
                                    .help(WallColors.name(hex))
                            }
                        }
                    }
                    Button("Reset what it learned") {
                        engine.settings.styleBias = [:]
                        engine.settings.colorBias = [:]
                    }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        }
    }
}

/// Version and updates from GitHub.
struct UpdatesGroup: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var updater = Updater.shared

    private var detail: String {
        switch updater.state {
        case .idle: return "Version \(updater.currentVersion)"
        case .checking: return "Checking..."
        case .upToDate: return "Version \(updater.currentVersion). You are up to date."
        case .available(let version, _): return "Version \(version) is available. You have \(updater.currentVersion)."
        case .failed(let message): return message
        }
    }

    private var installDetail: String {
        if let progress = updater.progress { return progress }
        if let error = updater.installError { return error }
        return detail
    }

    var body: some View {
        SettingsGroup(title: "About and updates") {
            SettingRow(title: "Driftwall", detail: installDetail) {
                if case .available(_, let url) = updater.state {
                    if updater.canInstallInPlace {
                        Button("Install and restart") { Task { await updater.install() } }
                            .buttonStyle(PrimaryButtonStyle(compact: true))
                            .disabled(updater.progress != nil)
                            .tip("Downloads it, replaces Driftwall and opens it again")
                    } else {
                        Button("Download") { NSWorkspace.shared.open(url) }
                            .buttonStyle(PrimaryButtonStyle(compact: true))
                            .tip("Opens the download from GitHub")
                    }
                } else {
                    Button("Check for updates") { Task { await updater.check(manual: true) } }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(updater.state == .checking)
                }
            }
            Divider().overlay(Color.white.opacity(0.08))
            SettingRow(title: "Check automatically", detail: "When Driftwall opens, then about once a day.") {
                Toggle("", isOn: $engine.settings.autoCheckUpdates)
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
            }
            Divider().overlay(Color.white.opacity(0.08))
            SettingRow(title: "Welcome tour") {
                Button("Show again") { engine.settings.onboarded = false; Navigation.shared.page = .now }
                    .buttonStyle(GhostButtonStyle())
            }
        }
    }
}


/// Where new wallpapers come from.
struct SourcesGroup: View {
    @EnvironmentObject var engine: Engine

    private func binding(_ source: ImageSource) -> Binding<Bool> {
        Binding(
            get: { engine.settings.enabledSources.contains(source.rawValue) },
            set: { on in
                var list = engine.settings.enabledSources
                list.removeAll { $0 == source.rawValue }
                if on { list.append(source.rawValue) }
                engine.settings.enabledSources = list
            }
        )
    }

    var body: some View {
        SettingsGroup(title: "Sources") {
            Text("Wallpapers come from the sources you switch on. All are free.")
                .font(Typo.small).foregroundColor(Theme.text2)
            ForEach(ImageSource.allCases) { source in
                if source != ImageSource.allCases.first { Divider().overlay(Color.white.opacity(0.08)) }
                SettingRow(title: source.title, detail: source.detail) {
                    Toggle("", isOn: binding(source))
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                if source.needsKey && binding(source).wrappedValue {
                    HStack(spacing: 10) {
                        GlassTextField(placeholder: "Paste your free \(source.title) key",
                                       text: source == .pexels ? $engine.settings.pexelsKey : $engine.settings.unsplashKey)
                        Button("Get a key") {
                            if let url = URL(string: source.keyPage) { NSWorkspace.shared.open(url) }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }
            }
        }
        .onDisappear {
            // No key pasted: the switch goes back off when you leave Settings.
            for source in ImageSource.allCases where source.needsKey && engine.key(for: source).isEmpty {
                engine.settings.enabledSources.removeAll { $0 == source.rawValue }
            }
        }
    }
}
