# Driftwall for iPhone

Your Mac's Driftwall wallpapers, cut to fit an iPhone, with the same wallpaper on both.

- The Mac does the work: with **Devices, Sync with iPhone** turned on, it saves a phone-shaped copy of each wallpaper (cropped around the most eye-catching part) to `iCloud Drive/Driftwall Sync`, and notes which wallpaper is on screen.
- Pick a wallpaper on the phone and the Mac switches to it within a minute. Change it on the Mac and the phone follows the next time its shortcut runs.
- iPhone apps cannot set the wallpaper themselves. Driftwall adds a **Get Driftwall Wallpaper** action to Shortcuts, and Shortcuts' own **Set Wallpaper** action does the rest. The app has a step-by-step guide (menu, Set up automatic changes).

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
