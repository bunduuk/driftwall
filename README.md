# Driftwall

A Mac menu bar app that keeps a fresh library of 4K abstract, geometric and fluid wallpapers, and changes your wallpaper on a timer, when you plug in the charger, or when your Mac wakes.

<p align="center">
  <img src="assets/screenshots/library.png" width="720" alt="The Driftwall library">
</p>
<p align="center">
  <img src="assets/screenshots/styles.png" width="480" alt="Styles page">
  &nbsp;
  <img src="assets/screenshots/menu.png" width="220" alt="Menu bar panel">
</p>

## Install

1. Download the latest `Driftwall-x.y.z.zip` from [Releases](https://github.com/bunduuk/driftwall/releases).
2. Unzip it and drag **Driftwall.app** into **Applications**.
3. Open it. macOS will say it cannot check the app, because Driftwall is not notarised by Apple (that needs a paid developer account). Click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Driftwall. You only do this once.

If macOS still refuses, open Terminal and run:

    xattr -dr com.apple.quarantine /Applications/Driftwall.app

Needs macOS 13 or later. Once installed, Driftwall checks GitHub when it opens (and about once a day) and can update itself in one click from its Settings or the Now page. Turn on **Open Driftwall when I log in** in its Settings.

## What it does

- **Library:** fetches 4K wallpapers from [Wallhaven](https://wallhaven.cc), with optional [Pexels](https://www.pexels.com), [Unsplash](https://unsplash.com) (each needs a free key) and [Wikimedia Commons](https://commons.wikimedia.org). Slightly smaller pictures are enlarged to 4K with macOS's own image tools.
- **Styles:** pick what your wallpapers are about, add your own with a few words, and set how often each appears. Hearts and dislikes teach it what you like.
- **Menu bar panel:** see what's showing, skip, keep, pause, change how often it changes. Drag pictures onto the menu bar icon or the panel to add your own.
- **AI wallpapers (optional):** make wallpapers from your own words or from what you like, with Pollinations (free, low resolution), Cloudflare Workers AI (free daily allowance, your own account), SiliconFlow, fal.ai or OpenAI (your own key), or Apple Image Playground on Macs with Apple Intelligence. New ones wait for you to keep or bin them.
- **Sharing:** send a wallpaper to a paired Mac on the same Wi-Fi, or share through an iCloud or Dropbox folder with your household.
- **Per display:** choose which displays change, and whether each gets its own picture.

## Privacy

- No account, no tracking, no server of our own.
- API keys are stored in the macOS Keychain, never in a file.
- AI engines only receive the text prompt.
- Your library lives in `~/Library/Application Support/Driftwall/`.

## Build it yourself

Needs the Xcode command line tools.

    git clone https://github.com/bunduuk/driftwall.git
    cd driftwall
    ./build-app.sh

This builds Driftwall.app, copies it to Applications and opens it. `./build-app.sh --zip` makes a zip for a release instead.

## Releasing

Push a tag and the workflow in `.github/workflows/release.yml` builds the app and publishes the zip:

    git tag v0.2.0
    git push origin v0.2.0

The app checks this repository's releases for updates (Settings → About and updates). It only tells you and opens the download page; it never installs anything itself.

## Licences and credits

Driftwall's code is MIT licensed, see [LICENSE](LICENSE).

Wallpapers belong to their authors and are never stored in this repository. They are downloaded to your Mac from Wallhaven, Pexels and Unsplash (credit the photographers), and Wikimedia Commons (licences vary, each picture links back to its page).

AI pictures are subject to the terms of the service that made them: [Pollinations](https://pollinations.ai), [Cloudflare](https://www.cloudflare.com/service-specific-terms-application-services/), [SiliconFlow](https://www.siliconflow.com/terms-of-service), [fal.ai](https://fal.ai/terms), [OpenAI](https://openai.com/policies/), Apple. Read them before sharing or publishing what they make.

## iPhone

A first iPhone app is in [`iOS/`](iOS/README.md). It shows your Mac's wallpapers cut to fit the phone and keeps the same wallpaper on both, using Shortcuts to set it (iPhone apps cannot set the wallpaper themselves). Turn on **Devices, Sync with iPhone** on the Mac, then build the app with Xcode as described there.
