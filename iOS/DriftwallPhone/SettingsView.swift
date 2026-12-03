import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @State private var name = ""
    @State private var confirmForget = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .onSubmit { library.rename(name) }
                    let size = Storage.screenSize
                    LabeledContent("Screen", value: "\(size.width) × \(size.height)")
                    LabeledContent("Stored on phone", value: library.storageText)
                    Picker("Keep on this phone", selection: Binding(get: { library.keepCount },
                                                                    set: { library.setKeepCount($0) })) {
                        ForEach([20, 40, 80, 150], id: \.self) { Text("\($0)").tag($0) }
                    }
                } header: {
                    Text("This phone")
                } footer: {
                    Text("Wallpapers live in this app, not in iCloud, and are left out of backups.")
                }

                Section("Your Mac") {
                    LabeledContent("Linked to", value: library.mac?.name ?? "—")
                    LabeledContent("Last synced",
                                   value: library.state.syncedAt?.formatted(.relative(presentation: .named)) ?? "Never")
                    Button {
                        Task { await library.sync() }
                    } label: {
                        HStack {
                            Text("Sync now")
                            if library.syncing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(library.syncing)
                    if let message = library.message {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                }

                Section {
                    Button("Add the Driftwall shortcut") { library.installShortcut() }
                    Button("Open Shortcuts") { library.openShortcuts() }
                    Toggle("I have added the shortcut", isOn: Binding(get: { library.shortcutAdded },
                                                                      set: { library.markShortcutAdded($0) }))
                } header: {
                    Text("Wallpaper shortcut")
                } footer: {
                    Text("iPhone only lets Shortcuts change the wallpaper. To change it by itself: in Shortcuts, tap Automation, then +, then Time of Day. Pick a time, add Run Shortcut, choose Driftwall, and turn off Ask Before Running.")
                }

                Section {
                    Button("Forget this Mac", role: .destructive) { confirmForget = true }
                } footer: {
                    Text("Removes the wallpapers from this phone. Also press Unpair on the Mac.")
                }
            }
            .navigationTitle("Settings")
            .onAppear { name = library.phoneName }
            .onDisappear { library.rename(name) }
            .confirmationDialog("Forget this Mac?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget and remove wallpapers", role: .destructive) { library.forgetMac() }
            }
        }
    }
}
