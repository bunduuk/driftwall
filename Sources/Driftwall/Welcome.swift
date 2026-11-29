import SwiftUI

/// Shown once, the first time Driftwall opens. Three short steps.
struct WelcomeView: View {
    @EnvironmentObject var engine: Engine
    @State private var step = 0
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var startedClean = false

    private let intervals = [15, 30, 60, 120, 360, 720, 1440]

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { index in
                            Capsule()
                                .fill(index == step ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.18)))
                                .frame(width: index == step ? 22 : 8, height: 8)
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.8), value: step)
                    Spacer()
                    Button("Skip") { finish() }
                        .buttonStyle(.plain)
                        .font(Typo.small)
                        .foregroundColor(Theme.text2)
                }

                ZStack(alignment: .topLeading) {
                    switch step {
                    case 0: stylesStep
                    case 1: timingStep
                    default: finishStep
                    }
                }
                .id(step)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 22)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)))
                .clipped()

                HStack {
                    if step > 0 {
                        Button("Back") { go(step - 1) }.buttonStyle(GhostButtonStyle())
                    }
                    Spacer()
                    Button(step == 2 ? "Start" : "Next") {
                        if step == 2 { finish() } else { go(step + 1) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(step == 0 && engine.settings.enabledStyles.isEmpty)
                }
                .padding(.top, 12)
            }
            .padding(30)
            .frame(width: 580, height: 560)
            .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
        }
    }

    private func go(_ new: Int) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { step = new }
    }

    private func finish() {
        // Nothing picked means "surprise me": use all the starter styles.
        if engine.settings.enabledStyles.isEmpty { engine.settings.enabledStyles = Style.starters.map { $0.id } }
        withAnimation(.easeInOut(duration: 0.3)) { engine.settings.onboarded = true }
    }

    // MARK: Steps

    private var stylesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Welcome to Driftwall").font(Typo.display).tracking(-0.4)
            Text("Fresh 4K wallpapers, changed for you. Tap the kinds you like. You can change this any time in Styles.")
                .font(Typo.body).foregroundColor(Theme.text2)
            FlowLayout(spacing: 8) {
                ForEach(Style.starters) { style in
                    FilterChip(title: style.displayName, selected: engine.settings.enabledStyles.contains(style.id)) {
                        toggle(style)
                    }
                }
            }
            .padding(.top, 4)
            Text(engine.settings.enabledStyles.isEmpty ? "Pick at least one to continue." : "\(engine.settings.enabledStyles.count) selected")
                .font(Typo.small).foregroundColor(Theme.text3)
        }
        .onAppear {
            // Start with nothing chosen so the choice is really yours.
            if !engine.settings.onboarded && !startedClean {
                startedClean = true
                engine.settings.enabledStyles = []
            }
        }
    }

    private var timingStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("When should it change?").font(Typo.display).tracking(-0.4)
            Text("Pick any mix. You can change these later in Settings.")
                .font(Typo.body).foregroundColor(Theme.text2)
            VStack(spacing: 0) {
                SettingRow(title: "How often") {
                    GlassMenu(selection: $engine.settings.intervalMinutes,
                              options: intervals.map { ($0, "Every " + intervalLabel($0)) }, width: 170)
                }
                .padding(.vertical, 14)
                Divider().overlay(Color.white.opacity(0.08))
                SettingRow(title: "When the charger connects") {
                    Toggle("", isOn: $engine.settings.changeOnPlugIn)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                .padding(.vertical, 14)
                Divider().overlay(Color.white.opacity(0.08))
                SettingRow(title: "When the Mac wakes or unlocks") {
                    Toggle("", isOn: $engine.settings.changeOnWake)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                .padding(.vertical, 14)
            }
            .padding(.horizontal, 18)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.08)))
        }
    }

    private var finishStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Good to know").font(Typo.display).tracking(-0.4)
            VStack(spacing: 0) {
                note("menubar.rectangle", "It lives in the menu bar",
                     "Closing the window keeps it running. Quit is in the menu bar menu.")
                Divider().overlay(Color.white.opacity(0.08))
                note("keyboard", "Shortcuts",
                     "Control, Option, Command and N changes the wallpaper. With L it likes the current one.")
                Divider().overlay(Color.white.opacity(0.08))
                note("heart", "Hearts teach it",
                     "A heart keeps a wallpaper forever and shows Driftwall what you like.")
                Divider().overlay(Color.white.opacity(0.08))
                SettingRow(title: "Open at login",
                           detail: LaunchAtLogin.isAvailable ? nil : "Install the app first with build-app.sh") {
                    Toggle("", isOn: $launchAtLogin)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                        .disabled(!LaunchAtLogin.isAvailable)
                        .onChange(of: launchAtLogin) { on in
                            do { try LaunchAtLogin.set(on) } catch { launchAtLogin = LaunchAtLogin.isEnabled }
                        }
                }
                .padding(.vertical, 14)
            }
            .padding(.horizontal, 18)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.08)))
        }
    }

    private func note(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.07), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.bodyStrong)
                Text(text).font(Typo.small).foregroundColor(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
    }

    private func toggle(_ style: Style) {
        if engine.settings.enabledStyles.contains(style.id) {
            engine.settings.enabledStyles.removeAll { $0 == style.id }
        } else {
            engine.settings.enabledStyles.append(style.id)
        }
    }
}
