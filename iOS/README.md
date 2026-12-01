# Driftwall for iPhone

Your Mac's Driftwall wallpapers, cut to fit an iPhone, with the same wallpaper on both.

- **Pairing:** on the Mac press **Devices, Add iPhone**, then scan the code with the app and press **Allow** on the Mac. The code works once and runs out after five minutes. After that the phone and Mac share a private key, so only that phone can connect.
- **No iCloud:** the phone connects straight to the Mac over Wi-Fi, or directly when it is nearby (no shared network, no shared Apple ID). Everything is encrypted. Nothing is sent over the internet.
- **Fits your phone:** the app tells the Mac its exact screen size, and the Mac cuts each picture to it, around the most eye-catching part.
- **Stored on the phone:** pictures live in the app (not iCloud, not in backups). The number kept is set in Settings (20 to 150).
- Pick a wallpaper on either device and the other follows the next time they meet. Hearts sync too.
- iPhone apps cannot set the wallpaper themselves. Driftwall adds a **Get Driftwall Wallpaper** action to Shortcuts. The app ships a ready-made signed shortcut called "Driftwall" (Get Driftwall Wallpaper, then Set Wallpaper). The app offers to add it and Apple shows its own confirmation. **Set wallpaper** in the app runs it. For automatic changes add an automation in Shortcuts that runs it (Apple does not let an app create one); the app lists the three steps. The shortcut is tied to this build's bundle id and team, so if you change those, export a fresh one from Shortcuts (Share, Options, File) and replace `Driftwall.shortcut`.
- Away from home the phone keeps working from the pictures it already has and catches up when it next reaches the Mac.

## Build and install (free Apple ID)

You need Xcode and your iPhone with a cable.

```
brew install xcodegen
cd ~/Documents/Driftwall/iOS
xcodegen
open DriftwallPhone.xcodeproj
```

In Xcode:

1. Select the **Driftwall** target, then **Signing & Capabilities**. Tick **Automatically manage signing** and choose your **Personal Team** (add your Apple ID in Xcode, Settings, Accounts if it is not there).
2. If Xcode says the bundle identifier is taken, change `app.driftwall.phone` to something of your own, such as `app.driftwall.phone.yourname`.
3. Plug in the iPhone, choose it at the top of the window, and press Run.
4. The first time, on the iPhone: turn on **Settings, Privacy & Security, Developer Mode** (it restarts), then trust your Apple ID in **Settings, General, VPN & Device Management**.

With a free Apple ID the app stops opening after 7 days. Plug the phone in and press Run again to renew it. A paid Apple Developer account removes this limit and allows TestFlight.

The project file is generated, so it is not in git. Run `xcodegen` again after pulling changes.
