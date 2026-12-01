import SwiftUI

struct DevicesPage: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var household = Household.shared
    @ObservedObject private var local = LocalShare.shared
    @State private var displays = Displays.all()

    var body: some View {
        PageScaffold {
            PageHeader(title: "Devices",
                       subtitle: "Each device keeps its own library and settings. Share a wallpaper only when you want to.")

            thisMac
            displaysCard
            PhoneSyncCard()
            nearbyCard
            householdCard
            sharedByYou
            sharedWithYou
            otherDevices
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = Displays.all()
        }
        .onAppear {
            household.scan()
            household.lookForHousehold()
        }
    }

    // MARK: This Mac

    private var thisMac: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "This Mac")
            VStack(alignment: .leading, spacing: 10) {
                GlassTextField(placeholder: "Device name", text: $engine.settings.deviceName)
                Text("Your household sees this name when you share.")
                    .font(Typo.small).foregroundColor(Theme.text2)
            }
            .card()
        }
    }

    private var displaysCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Displays")
            VStack(alignment: .leading, spacing: 14) {
                ForEach(displays) { display in
                    SettingRow(title: display.name, detail: display.size) {
                        Toggle("", isOn: Binding(
                            get: { !engine.settings.disabledDisplays.contains(display.id) },
                            set: { on in
                                if on {
                                    engine.settings.disabledDisplays.removeAll { $0 == display.id }
                                } else if !engine.settings.disabledDisplays.contains(display.id) {
                                    engine.settings.disabledDisplays.append(display.id)
                                }
                            }
                        ))
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                    }
                    Divider().overlay(Color.white.opacity(0.08))
                }
                SettingRow(title: "Different wallpaper on each display",
                           detail: displays.count > 1 ? "Each screen gets its own." : "Needs two or more displays.") {
                    Toggle("", isOn: $engine.settings.independentDisplays)
                        .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                        .disabled(displays.count < 2)
                }
            }
            .card()
        }
    }

    // MARK: Nearby Macs

    private var nearbyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Nearby Macs")
            VStack(alignment: .leading, spacing: 14) {
                SettingRow(title: "Send to Macs on this network",
                           detail: "Pair once, then a wallpaper goes straight to the other Mac. No iCloud, nothing stored in between.") {
                    Toggle("", isOn: Binding(
                        get: { engine.settings.localSharing },
                        set: { on in
                            engine.settings.localSharing = on
                            local.apply()
                        }))
                    .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
                }
                if engine.settings.localSharing {
                    Divider().overlay(Color.white.opacity(0.08))
                    if let code = local.pairingCode {
                        Label("Waiting for the other Mac. Check that it shows \(code).", systemImage: "lock.shield")
                            .font(Typo.bodyStrong)
                            .foregroundColor(Theme.orange)
                    }
                    let others = local.nearby
                    let away = engine.settings.pairedDevices.filter { paired in !others.contains { $0.id == paired.id } }
                    if others.isEmpty && away.isEmpty {
                        Text("No other Mac found yet. Open Driftwall on the other Mac, switch this on there too, and keep both on the same Wi-Fi.")
                            .font(Typo.small).foregroundColor(Theme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(others) { device in
                        HStack(spacing: 12) {
                            Image(systemName: "laptopcomputer").foregroundColor(Theme.text2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name).font(Typo.bodyStrong)
                                Text(local.isPaired(device.id) ? "Paired and nearby" : "Nearby")
                                    .font(Typo.small).foregroundColor(Theme.text2)
                            }
                            Spacer()
                            if local.isPaired(device.id) {
                                Button("Unpair") { local.unpair(device.id) }
                                    .buttonStyle(GhostButtonStyle())
                            } else {
                                Button("Pair") { local.pair(with: device) }
                                    .buttonStyle(PrimaryButtonStyle(compact: true))
                                    .disabled(local.pairingCode != nil)
                            }
                        }
                    }
                    ForEach(away) { device in
                        HStack(spacing: 12) {
                            Image(systemName: "laptopcomputer").foregroundColor(Theme.text3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name).font(Typo.bodyStrong)
                                Text("Paired, not on this network right now").font(Typo.small).foregroundColor(Theme.text2)
                            }
                            Spacer()
                            Button("Unpair") { local.unpair(device.id) }
                                .buttonStyle(GhostButtonStyle())
                        }
                    }
                    Text("The person icon on a wallpaper sends it to paired Macs that are nearby. If none is, it uses your household folder instead. Pairing needs a yes on the other Mac. macOS asks once to allow finding devices on your network.")
                        .font(Typo.small).foregroundColor(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .card()
        }
    }

    // MARK: Household

    private var householdCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Household")
            VStack(alignment: .leading, spacing: 16) {
                if household.isMember { joinedHousehold } else { setupHousehold }
            }
            .card()
        }
    }

    /// Not in a household yet.
    @ViewBuilder
    private var setupHousehold: some View {
        Text("Share wallpapers with the person you live with. Driftwall looks after a shared folder for you, so there is no account and no server.")
            .font(Typo.body).foregroundColor(Theme.text2)
            .fixedSize(horizontal: false, vertical: true)

        if let found = household.found {
            VStack(alignment: .leading, spacing: 10) {
                Label("Found a household in your iCloud Drive", systemImage: "person.2.fill")
                    .font(Typo.bodyStrong)
                Text("Someone invited you. Press Join and Driftwall makes your own space in it.")
                    .font(Typo.small).foregroundColor(Theme.text2)
                Button("Join household") { household.join(found) }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08)))
        } else {
            VStack(alignment: .leading, spacing: 18) {
                stepGroup("Starting one", [
                    ("Start the household", "Press Start a household. Driftwall makes the folder in iCloud Drive."),
                    ("Invite the other person", "Press Invite. Finder opens with the folder selected: right-click it, choose Share, and invite them with permission to make changes."),
                ], start: 1)
                Divider().overlay(Color.white.opacity(0.08))
                stepGroup("Joining one", [
                    ("Accept the invitation", "It arrives in Messages or Mail and adds the folder to their iCloud Drive."),
                    ("Come back here", "A Join household button appears. Press it."),
                ], start: 3)
            }
            .padding(18)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08)))

            HStack(spacing: 10) {
                if household.iCloudAvailable {
                    Button("Start a household") { household.startHousehold() }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Turn on iCloud Drive") { household.openICloudSettings() }
                        .buttonStyle(PrimaryButtonStyle())
                        .tip("Opens iCloud in System Settings. Switch on iCloud Drive, then come back")
                }
                Button("Use another folder...") { household.chooseFolder() }
                    .buttonStyle(GhostButtonStyle())
                    .tip("For a folder outside iCloud Drive, such as Dropbox")
            }
        }

        if !household.iCloudAvailable {
            Label("Households use iCloud Drive, and it is off on this Mac. Turn it on in System Settings (Apple Account, then iCloud, then iCloud Drive), or use another folder you can both open, such as Dropbox.",
                  systemImage: "exclamationmark.circle")
                .font(Typo.small).foregroundColor(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        Label("Not ready? The person icon on any wallpaper still works. It opens AirDrop, Messages and Mail.",
              systemImage: "paperplane")
            .font(Typo.small).foregroundColor(Theme.text2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// How to invite, done in Finder because macOS keeps iCloud folder sharing to itself.
    private var inviteHelp: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Finder is open with your household folder selected", systemImage: "folder.badge.person.crop")
                    .font(Typo.bodyStrong)
                Spacer()
                Button { household.showInviteHelp = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundColor(Theme.text3)
                    .tip("Hide these steps")
            }
            if household.isInICloud {
                stepGroup("Invite from Finder", [
                    ("Right-click the folder", "Right-click \(household.folderURL?.lastPathComponent ?? "Driftwall Household") and choose Share."),
                    ("Choose Collaborate", "Under the people options, set it to Only invited people, with permission Can make changes."),
                    ("Send it", "Pick Messages or Mail and send it to them. They accept it, open Driftwall, and press Join household."),
                ], start: 1)
            } else {
                Text("This folder is not in iCloud Drive. Share it with the app it belongs to (for example Dropbox's Share option), then ask them to choose it with Use another folder in Driftwall.")
                    .font(Typo.small).foregroundColor(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Quicker on the same Wi-Fi: switch on Nearby Macs above and pair instead. No folder needed.")
                .font(Typo.small).foregroundColor(Theme.text3)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08)))
    }

    /// In a household.
    @ViewBuilder
    private var joinedHousehold: some View {
        SettingRow(title: "You are in a household",
                   detail: "Your own space in the shared folder is called \(engine.settings.deviceName).") {
            HStack(spacing: 8) {
                Button("Invite") { household.invite() }
                    .buttonStyle(GhostButtonStyle())
                    .tip("Shows the folder in Finder so you can share it")
                Button("Leave") {
                    if Confirm.ask("Leave the household?",
                                   "Everything you shared is removed from the shared folder. Wallpapers already in anyone's library stay there.",
                                   button: "Leave") {
                        household.leave()
                    }
                }
                .buttonStyle(GhostButtonStyle())
                .tip("Delete your folder and stop sharing")
            }
        }

        FlowLayout(spacing: 8) {
            Label("You", systemImage: "person.fill")
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .glass(Capsule(), tint: Theme.orange.opacity(0.25))
            ForEach(household.members, id: \.self) { name in
                Label(name, systemImage: "person.fill")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glass(Capsule())
            }
        }
        if household.members.isEmpty && !household.showInviteHelp {
            Text("No one else has joined yet. Press Invite to ask them.")
                .font(Typo.small).foregroundColor(Theme.text2)
        }
        if household.isInICloud && !household.iCloudAvailable {
            HStack(spacing: 10) {
                Label("iCloud Drive is off, so sharing has stopped.", systemImage: "exclamationmark.triangle.fill")
                    .font(Typo.small).foregroundColor(Theme.orange)
                Spacer()
                Button("Turn on iCloud Drive") { household.openICloudSettings() }
                    .buttonStyle(GhostButtonStyle())
            }
        }
        if household.showInviteHelp {
            inviteHelp
        }

        Divider().overlay(Color.white.opacity(0.08))
        SettingRow(title: "Notify me when something is shared") {
            Toggle("", isOn: $engine.settings.shareNotifications)
                .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
        }
        SettingRow(title: "Add shared wallpapers automatically", detail: "Wallpapers your household shares go straight into your library.") {
            Toggle("", isOn: $engine.settings.autoAddShared)
                .labelsHidden().toggleStyle(.switch).tint(Theme.orange)
        }
        Text("The folder is only a post box. Once the other person has added a wallpaper to their library, or turned it down, it is removed from the folder, so it does not use iCloud storage. Wallpapers you shared show a small people mark in your library.")
            .font(Typo.small).foregroundColor(Theme.text2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A labelled block of numbered steps.
    private func stepGroup(_ title: String, _ steps: [(String, String)], start: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).font(Typo.label).foregroundColor(Theme.text3).tracking(1)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 14) {
                    Text("\(start + index)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.ink)
                        .frame(width: 24, height: 24)
                        .background(Theme.accent, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(step.0).font(Typo.bodyStrong)
                        Text(step.1).font(Typo.small).foregroundColor(Theme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// What you have put in the shared folder. You can take any of it back out.
    @ViewBuilder
    private var sharedByYou: some View {
        if household.isMember {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Waiting to be collected")
                if let problem = household.uploadProblem {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(problem).font(Typo.bodyStrong)
                            Text(household.uploadHint)
                                .font(Typo.small).foregroundColor(Theme.text2)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.orange)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .card(padding: 14)
                }
                if household.mine.isEmpty {
                    EmptyState(icon: "square.and.arrow.up", title: "Nothing waiting",
                               detail: "Press the person icon on a wallpaper. It waits here until the other person has it, then it leaves the folder by itself.")
                } else {
                    ForEach(household.mine) { item in
                        MyShareRow(item: item)
                    }
                }
            }
        }
    }

    private var sharedWithYou: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Shared with you")
            if household.incoming.isEmpty {
                EmptyState(icon: "tray", title: "Nothing shared yet",
                           detail: "Wallpapers your household shares show up here. You choose what to add.")
            } else {
                ForEach(household.incoming) { item in
                    SharedRow(item: item)
                }
            }
        }
    }

    private var otherDevices: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "iPhone and iPad")
            EmptyState(icon: "iphone", title: "Coming with the iOS app",
                       detail: "Each device will work on its own and share the same way.")
        }
    }
}

struct SharedRow: View {
    @ObservedObject private var household = Household.shared
    let item: SharedWallpaper
    @State private var image: NSImage?

    var body: some View {
        HStack(spacing: 14) {
            Color.clear
                .frame(width: 130, height: 81)
                .overlay {
                    if let image {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("From \(item.from)").font(Typo.cardTitle)
                Text("\(item.width) x \(item.height) · \(item.sharedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(Typo.small).foregroundColor(Theme.text2)
            }
            Spacer()
            Button("Not now") { household.dismiss(item) }
                .buttonStyle(GhostButtonStyle())
            Button("Add to my library") { household.accept(item) }
                .buttonStyle(PrimaryButtonStyle(compact: true))
        }
        .card(padding: 12)
        .task {
            if let url = household.imageURL(item) {
                image = await Thumbnails.load(url, maxPixel: 400)
            }
        }
    }
}

/// One of your own shared wallpapers, with a way to take it back.
struct MyShareRow: View {
    @ObservedObject private var household = Household.shared
    let item: SharedWallpaper
    @State private var image: NSImage?

    var body: some View {
        HStack(spacing: 14) {
            Color.clear
                .frame(width: 130, height: 81)
                .overlay {
                    if let image {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("Shared \(item.sharedAt.formatted(date: .abbreviated, time: .shortened))").font(Typo.bodyStrong)
                Text("\(item.width) x \(item.height) · Waiting for the other person").font(Typo.small).foregroundColor(Theme.text2)
            }
            Spacer()
            Button("Stop sharing") { household.stopSharing(item) }
                .buttonStyle(GhostButtonStyle())
                .tip("Remove it from the shared folder")
        }
        .card(padding: 12)
        .task {
            if let url = household.imageURL(item) {
                image = await Thumbnails.load(url, maxPixel: 400)
            }
        }
    }
}
