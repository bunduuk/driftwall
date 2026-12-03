import SwiftUI

/// First run: name the phone and scan the code shown on the Mac.
struct PairView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @State private var name = ""
    @State private var link = ""
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "wind")
                            .font(.largeTitle)
                            .foregroundStyle(Color.driftwall)
                        Text("Your Mac's wallpapers, cut to fit this iPhone and kept on the phone.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Name this phone") {
                    TextField("My iPhone", text: $name)
                }

                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan the code on your Mac", systemImage: "qrcode.viewfinder")
                    }
                    .disabled(library.syncing)
                } footer: {
                    Text("On your Mac, open Driftwall, go to Devices and press Add iPhone.")
                }

                Section("Or paste the link") {
                    TextField("driftwall://pair…", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Connect") { connect(link) }
                        .disabled(link.isEmpty || library.syncing)
                }

                if library.syncing {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Connecting… press Allow on your Mac.")
                        }
                    }
                } else if let message = library.message {
                    Section {
                        Text(message).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Driftwall")
            .onAppear { if name.isEmpty { name = library.phoneName } }
            .fullScreenCover(isPresented: $scanning) {
                NavigationStack {
                    CodeScanner { code in
                        scanning = false
                        connect(code)
                    }
                    .ignoresSafeArea()
                    .navigationTitle("Scan the code")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { scanning = false }
                        }
                    }
                }
            }
        }
    }

    private func connect(_ text: String) {
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        Task { _ = await library.pair(text: code, name: name) }
    }
}
