# Changelog

## 0.1.5

Driftwall is now **Nivra**, and it comes with an iPhone app.

### New name
- The app, its folder, its settings and this GitHub page are now called Nivra (the old github.com/bunduuk/driftwall address still redirects here)
- **Updating from Driftwall 0.1.4:** download Nivra-0.1.5.zip below and put Nivra.app in Applications. The built-in updater in 0.1.4 cannot install it, because the app's identity changed with the name. Quit Driftwall and delete it once Nivra is open
- The first time Nivra opens it moves your library, settings, API keys and household across from Driftwall, and sets your current wallpaper again from the new folder
- Turn **Open Nivra when I log in** back on in Settings if you use it
- iPhones need pairing again (the pairing keys changed with the name)
- Households shared before the rename keep working

### iPhone
- Devices: press Add iPhone and scan the code with the new Nivra iPhone app. Pairing is checked on the Mac (you press Allow), pictures are cut to that phone's exact screen and sent straight to it, encrypted, over Wi-Fi or when it is nearby, with nothing stored in iCloud or sent over the internet. The Devices page lists connected phones, and you can unpair any of them
- The phone shows your wallpaper full screen, with Phone, Mac or Both and a Set button on top. Tapping a picture in the library puts it on the home screen straight away
- Setting the phone's wallpaper uses a small Shortcuts shortcut called Nivra; Settings shows how to make it in four steps, and how to have it change by itself with an automation
- Faster setting: the shortcut no longer waits to catch up with the Mac when the app starts it, and no longer reads every stored picture just to check they are there

### Mac
- Opening Nivra no longer changes the wallpaper. It remembers the one on screen, and the timer carries on from when it last changed
- Downloaded wallpapers are saved off the main thread, so windows stay smooth while the library fills
- Every change is now built for both Mac and iPhone on GitHub before it is released

## 0.1.4

A big update to Styles, plus optional AI that runs entirely on your Mac.

### Styles
- Each style shows the pictures coming next, not ones you already have. Click a style to open a side panel with a larger preview, how often it runs, its own filters, when it runs, and Pin, Move, Share and Remove
- "How often" can tune itself: styles whose pictures you keep come up more, ones you skip come up less (switch it off in Settings)
- A style that has run out of new pictures is swapped for another before you run short, with Undo. A strip of recent changes lets you undo those too
- Filters for each style: leave out words, pick a colour, set the fewest saves. Each style can also run always, by day, at night, or in Light or Dark mode
- Suggestions now come from the tags and colours of pictures you keep, shown as cards
- Starter packs, and you can pin and reorder styles

### Library and household
- Collections, a colour filter, and an option to change only to wallpapers in one collection
- Share a style with your household (only the words and filters, no pictures), and a switch to add shared wallpapers automatically
- Every wallpaper shows where it came from, with a link to the original page and credit for Unsplash photographers

### AI on your Mac (optional)
- **AI enlarging** (Settings): a one-time download (Fast about 2 MB, Best about 31 MB) that enlarges pictures with AI instead of stretching them, so smaller 1080p photos can be used too. Turn it off or remove it and Driftwall enlarges as before
- **Sharpen after enlarging** (Settings): Off, Light, Medium or Strong, for photos and AI wallpapers that come out soft
- **On this Mac** (Create): make AI wallpapers on your Mac with nothing sent anywhere. A one-time download of about 2.5 GB that is checked when it arrives, picks up where it left off if interrupted, and can be removed. Works best with AI enlarging on

### Other changes
- Match the light (Settings): brighter wallpapers in Light mode or by day, darker ones in Dark mode or at night
- Free AI pictures no longer show the service's logo in the corner
- Faster and lighter: smoother scrolling in a big library, quicker AI enlarging using less memory, and the On this Mac model frees its memory soon after use

## 0.1.3

- Styles page redesigned: a bar showing how your picks are split between styles, filter chips (All, On, Off, Mine) and search, styles you have switched off tucked into a Paused group, and the share each style gets shown on its row
- Styles: when a style has nothing new left, Driftwall swaps it for an idea you are more likely to like, with Undo
- Styles: the add box groups its ideas into Look and Subject
- AI wallpapers: the setup panel is tidier, with a short description and numbered steps that fold away once your key is in
- Swap for another idea now offers Undo. A swapped-out idea is never suggested again, and nothing is swapped when the cause is a network problem
- Removed the "Added from previews" status line and the extra "Open" label

## 0.1.2

- Menu bar panel: now has the same teal and orange glow as the main window, and stays dark and readable when your Mac is in Light mode
- AI wallpapers: the free engine no longer fails with a Core Image error. It retries without film grain, then on the processor, so the picture is not lost
- AI wallpapers: click a picture waiting for review to see it large, with Keep and Bin
- Cloudflare setup: the in-app guide now has exact steps with the real button names, and Get a key opens Workers AI directly

## 0.1.1

- One-click updates: when a newer version is out, press **Install and restart** (Now page or Settings). Driftwall downloads it from GitHub, checks it is the right app and version, replaces itself and reopens
- Checks for updates when it opens, after waking if it has been a while, and about once a day
- Household sharing: no more false "stuck" warnings once a picture has reached iCloud, and each warning now gives advice that matches the real problem
- Household sharing: a wallpaper you already have is not added twice
- Invite goes through Finder, and Driftwall explains how to turn on iCloud Drive when it is off
- Screenshots in the README

## 0.1.0

First public release.

- Menu bar app with a library of 4K wallpapers from Wallhaven, plus optional Pexels, Unsplash and Wikimedia Commons
- Built-in enlarging to 4K for slightly smaller pictures
- Changes on a timer, when the charger connects, and optionally on wake or unlock
- Styles page: add styles from a few words, suggestions ranked by what you like, undo on remove
- Learns from hearts and dislikes
- Menu bar panel with the current wallpaper, quick actions, and drag-and-drop adding (also on the icon itself)
- AI wallpapers: Pollinations, Cloudflare Workers AI, SiliconFlow, fal.ai, OpenAI and Apple Image Playground, with a review tray and a monthly spending limit
- Sharing with paired Macs nearby (with a pairing secret) or through a household folder
- Per-display control, keyboard shortcuts, update check from GitHub
- API keys kept in the Keychain; downloads over HTTPS only with size limits; hardened runtime
