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
            SettingsNote(text: "Wallpapers come from the sources you switch on. All are free.")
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

/// The optional AI enlarger: one download, switched on or off, removable.
struct EnlargerGroup: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var models = EnlargerModels.shared

    private var choice: EnlargeModel { EnlargeModel(rawValue: engine.settings.enlargeModel) ?? .fast }

    private var status: String {
        switch models.state(for: choice) {
        case .missing: return "Off. Pictures are enlarged the usual way."
        case .downloading: return "Downloading, \(choice.sizeText)..."
        case .preparing: return "Getting it ready for this Mac..."
        case .installed:
            return engine.settings.aiEnlarge
                ? "On. New pictures are enlarged by AI, and 1080p pictures are used too."
                : "Off. Pictures are enlarged the usual way."
        case .failed(let message): return message
        }
    }

    @ViewBuilder private var control: some View {
        switch models.state(for: choice) {
        case .missing, .failed:
            Button("Download") { models.install(choice) }
                .buttonStyle(PrimaryButtonStyle(compact: true))
        case .downloading(let fraction):
            HStack(spacing: 10) {
                ProgressView(value: fraction).frame(width: 90)
                Text("\(Int(fraction * 100))%").font(Typo.small).foregroundColor(Theme.text2)
                Button("Cancel") { models.cancel(choice) }.buttonStyle(GhostButtonStyle())
            }
        case .preparing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Preparing").font(Typo.small).foregroundColor(Theme.text2)
            }
        case .installed:
            HStack(spacing: 10) {
                Toggle("", isOn: $engine.settings.aiEnlarge)
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                Button("Remove") { models.remove(choice) }
                    .buttonStyle(GhostButtonStyle())
                    .tip("Deletes the download. Driftwall goes back to the usual enlarging")
            }
        }
    }

    var body: some View {
        SettingsGroup(title: "AI enlarging") {
            SettingsNote(text: "Optional. Downloads a small model once. It runs on this Mac and your pictures never leave it.",
                         icon: "sparkles")
            SettingRow(title: "Model", detail: choice.detail) {
                GlassMenu(selection: $engine.settings.enlargeModel,
                          options: EnlargeModel.allCases.map { ($0.rawValue, "\($0.title) · \($0.sizeText)") },
                          width: 210)
            }
            Divider().overlay(Color.white.opacity(0.08))
            SettingRow(title: "Enlarge with AI", detail: status) { control }
            Divider().overlay(Color.white.opacity(0.08))
            SettingRow(title: "Sharpen after enlarging", detail: "Adds crispness to pictures that come out soft. Applies to enlarged photos and AI wallpapers.") {
                GlassMenu(selection: $engine.settings.enlargeSharpen,
                          options: Enlarger.sharpenLevels.map { ($0.id, $0.title) },
                          width: 120)
            }
        }
    }
}
