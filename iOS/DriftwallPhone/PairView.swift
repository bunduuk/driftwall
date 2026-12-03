import SwiftUI

/// First run: name the phone and scan the code shown on the Mac.
struct PairView: View {
    @EnvironmentObject private var library: PhoneLibrary
    @State private var name = ""
    @State private var link = ""
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "wind")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(Color.driftwall)
                        Text("Your Mac's wallpapers, cut to fit this iPhone and kept on the phone.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Name this phone")
                        TextField("My iPhone", text: $name)
                            .padding(14)
                            .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            scanning = true
                        } label: {
                            Label("Scan the code on your Mac", systemImage: "qrcode.viewfinder")
                        }
                        .buttonStyle(PrimaryButton())
                        .disabled(library.syncing)
                        Text("On your Mac, open Driftwall, go to Devices and press Add iPhone.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(.leading, 6)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Or paste the link")
                        TextField("driftwall://pair…", text: $link)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(14)
                            .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Button("Connect") { connect(link) }
                            .buttonStyle(SecondaryButton())
                            .disabled(link.isEmpty || library.syncing)
                    }

                    if library.syncing {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Connecting… press Allow on your Mac.")
                        }
                        .card()
                    } else if let message = library.message {
                        Text(message).foregroundStyle(.red).card()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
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
