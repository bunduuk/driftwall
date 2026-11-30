# Changelog

## 0.1.4

- Styles: each row now shows the pictures that are coming next, not ones you already have. Press a row for a side panel with the same preview, how often it runs, its own filters, when it runs, and Pin, Move, Share and Remove
- Styles: self-tuning "How often". Styles whose pictures you keep appear more, ones you skip appear less (switch in Settings)
- Styles: a style that has run dry is swapped before it empties your options, with Undo. A strip of recent changes also has Undo
- Styles: per-style filters (leave out words, colour, fewest saves) and a schedule: always, day, night, Light mode or Dark mode
- Styles: suggestions come from the tags and colours of pictures you keep, shown as cards with a look at what they bring
- Styles: starter packs, plus pin and reorder
- Household: share a style (words and filters only, no pictures), and a switch to add shared wallpapers automatically
- Library: collections, a colour filter, and an option to only change to wallpapers in one collection
- Settings: Match the light picks brighter wallpapers in Light mode or by day, darker ones in Dark mode or at night
- Free AI pictures: the logo in the corner is cropped off
- Optional AI enlarging (Settings): download a small Real-ESRGAN model once (2 MB Fast or 31 MB Best) and it enlarges new pictures on your Mac instead of stretching them. 1080p photos are then used too. Off or removed, Driftwall enlarges as before
- Optional "On this Mac" pictures (Create): download SD-Turbo once (about 2.5 GB, checked against fixed checksums, can be resumed and removed) and make AI wallpapers on your Mac with nothing sent anywhere. Works best with AI enlarging on
- Settings: "Sharpen after enlarging" (Off, Light, Medium, Strong) adds crispness to enlarged photos and AI wallpapers
- Faster and lighter: AI enlarging reads the model's answer with a lookup table and no longer copies the 4K result; library thumbnails decode a few at a time, once each, off the main thread; colour and brightness come from one small decode instead of two; learning from likes saves once per change instead of once per word; the On this Mac model stays loaded for 90 seconds between pictures, then frees its memory
- Every wallpaper shows where it came from, with a link to the original page and photographer credit for Unsplash

## 0.1.3

- Styles page redesigned: a bar showing how your picks are split between styles, filter chips (All, On, Off, Mine) and search, styles you have switched off tucked into a Paused group, and the share each style gets shown on its row
- Styles: when a style has nothing new left, Driftwall swaps it for one you are more likely to like, with Undo
- Styles: the add box groups its ideas into Look and Subject
- AI wallpapers: the setup panel is tidier, with a short description and numbered steps that fold away once your key is in
- Removed the "Added from previews" status line and the extra "Open" label

- Styles: when a style has nothing new left, Driftwall replaces it with an idea based on what you like and offers Undo. It never suggests the old idea again, and never swaps when a network problem is the cause
- Swap for another idea now also offers Undo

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
