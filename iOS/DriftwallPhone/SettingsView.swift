import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @State private var name = ""
    @State private var confirmForget = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "This phone")
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Name", text: $name)
                        .padding(12)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .onSubmit { library.rename(name) }
                    let size = Storage.screenSize
                    InfoRow(title: "Screen", value: "\(size.width) × \(size.height)")
                    InfoRow(title: "Stored on phone", value: library.storageText)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Keep on this phone").font(.subheadline).foregroundStyle(.secondary)
                        Chips(options: [20, 40, 80, 150],
                              selection: Binding(get: { library.keepCount }, set: { library.setKeepCount($0) }),
                              title: { "\($0)" })
                    }
                    Text("Wallpapers live in this app, not in iCloud, and are left out of backups.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .card()

                SectionLabel(text: "Your Mac").padding(.top, 14)
                VStack(alignment: .leading, spacing: 14) {
                    InfoRow(title: "Linked to", value: library.mac?.name ?? "—")
                    InfoRow(title: "Last synced",
                            value: library.state.syncedAt?.formatted(.relative(presentation: .named)) ?? "Never")
                    Button {
                        Task { await library.sync() }
                    } label: {
                        HStack(spacing: 8) {
                            if library.syncing { ProgressView() }
                            Text(library.syncing ? "Syncing…" : "Sync now")
                        }
                    }
                    .buttonStyle(SecondaryButton())
                    .disabled(library.syncing)
                    if let message = library.message {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                }
                .card()

                SectionLabel(text: "Wallpaper shortcut").padding(.top, 14)
                VStack(alignment: .leading, spacing: 14) {
                    Text("iPhone only lets Shortcuts change the wallpaper, so Set on phone runs a small shortcut called “Driftwall”.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button("Add the shortcut") { library.installShortcut() }
                            .buttonStyle(PrimaryButton())
                        Button { library.openShortcuts() } label: { Image(systemName: "arrow.up.forward.app") }
                            .buttonStyle(SecondaryButton())
                    }
                    Toggle("I have added the shortcut", isOn: Binding(get: { library.shortcutAdded },
                                                                      set: { library.markShortcutAdded($0) }))
                        .font(.subheadline)
                    Divider().overlay(Color.hairline)
                    Text("Make it quicker").font(.subheadline.weight(.semibold))
                    Text("Open the Driftwall shortcut in Shortcuts, tap the arrow on Set Wallpaper and turn off Show Preview. It then sets the wallpaper without stopping to ask.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Divider().overlay(Color.hairline)
                    Text("Change it by itself").font(.subheadline.weight(.semibold))
                    Toggle("Move to the next wallpaper each time it runs by itself", isOn: $library.rotateOnRun)
                        .font(.subheadline)
                    Text("In Shortcuts tap Automation, then +. Choose a trigger such as Time of Day or Charger. Add Run Shortcut, pick Driftwall, then turn off Ask Before Running. The wallpaper changes in the background without opening Driftwall. Apple does not allow an app to set the automation up for you.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .card()

                Button("Forget this Mac", role: .destructive) { confirmForget = true }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                Text("Removes the wallpapers from this phone. Also press Unpair on the Mac.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .navigationTitle("Settings")
        .onAppear { name = library.phoneName }
        .onDisappear { library.rename(name) }
        .confirmationDialog("Forget this Mac?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget and remove wallpapers", role: .destructive) { library.forgetMac() }
        }
    }
}
