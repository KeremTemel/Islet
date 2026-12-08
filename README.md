# Islet

**English** · [Türkçe](README.tr.md)

<img src="docs/icon.png" width="96" align="right" alt="Islet icon">

Islet turns the MacBook notch into a live "island": now playing, volume and brightness HUD,
battery, calendar, a file tray, AirDrop portal, desktop widgets, wallpapers, a standby clock and a
lot more. It is a native Swift / SwiftUI menu bar app for macOS 15 and later.

It was inspired by notch apps such as Alcove and NotchNook. All code, icons, wallpapers and
artwork here are original; no code, sound, video or branding from another app is used.

> [!NOTE]
> The user interface is currently in **Turkish** only. An English localization is planned.
> Some features use private Apple APIs, and face unlock stores your Mac password in the
> Keychain. Read [Security and privacy](#security-and-privacy) before you turn those on.

## Features

| Area | What it does |
| --- | --- |
| **Notch island** | A black island that sits on the physical notch, expands on hover or click with spring animations; simulated notch on screens without one |
| **Now playing** | Music, Spotify and music in the browser (YouTube Music, YouTube, Apple Music web, SoundCloud, Deezer…), album art, colors from the cover, scrubbing, controls, synced lyrics (LRCLIB), output device picker |
| **Volume & brightness HUD** | Replaces the system HUD in the notch (needs Accessibility) |
| **Battery, calendar, headphones** | Charging and low battery alerts, today's events with a *Join* button for meeting links, AirPods / Bluetooth connect with battery level, natural-language event entry (Turkish) |
| **File tray & AirDrop portal** | Drop files on the notch to park them; files received by AirDrop fly out of an animated portal on the screen edge; drag files to the edge to send them |
| **Wallpapers** | 13 animated and 6 still wallpapers, all drawn in code at your screen's resolution, plus your own images (JPEG, PNG, HEIC, WebP, GIF…) and videos (MP4/MOV) by button or drag and drop |
| **Lock screen** | Big clock and music card on the lock screen, a Face ID–style unlock animation, optional camera-based face unlock |
| **Desktop widgets** | 22 widgets (clocks, music, vinyl, lyrics, weather, daylight, moon, system, network, battery, timers, notes, photos…) on the desktop or in the notch |
| **Standby** | Turns the Mac into a desk or bedside clock: 12 faces and 12 animated backgrounds, night mode, burn-in drift |
| **Tools** | Timer / Pomodoro, quick notes, clipboard history (memory only), keep-awake, keyboard lock for cleaning, app cleaner |
| **Screenshot line** | Recent screenshots and copies hang on a clothesline under the menu bar |
| **Window snapping** | Hold fn and move the pointer: radial menu with halves, quarters and full screen |
| **Menu bar** | Hide menu bar icons behind an arrow |
| **Desktop rug** | A woven rug on the desktop that hides the icons under it |
| **Screen effects** | Snow, rain, leaves, cherry blossoms, confetti, hearts, bubbles, fireflies |
| **AI agents** | Shows Claude Code progress in the notch and lets you approve or deny permission prompts from it |
| **iPhone as a second screen** | Adds a virtual display and streams it to Safari on your iPhone over the local network |
| **Terminal look** | Themes, fonts, cursor and a readable wallpaper background for Terminal.app |
| **URL commands** | `islet://toggle`, `islet://timer?minutes=25`, `islet://effect?kind=snow`… for Shortcuts, Raycast, Alfred |

### Wallpapers

![Still wallpapers](docs/wallpapers-still.png)
![Animated wallpapers](docs/wallpapers-live.png)

## Build and install

Requirements: macOS 15 or later, Xcode 16 or later (Swift 6 toolchain). There are no third-party
dependencies.

```bash
git clone https://github.com/KeremTemel/Islet.git
cd Islet
./scripts/build.sh                  # builds build/Islet.app
./scripts/build.sh --install --run  # installs to /Applications and opens it
```

The script signs with an "Apple Development" certificate from your keychain if there is one, so
privacy permissions survive rebuilds. Otherwise it signs ad hoc. Set `SIGN_IDENTITY` to use another
identity.

## Permissions

Islet asks only when you turn on a feature that needs it. Everything is listed in
Settings › İzinler (Permissions).

| Permission | Used for |
| --- | --- |
| Accessibility | Volume/brightness keys, window snapping, keyboard lock, face unlock typing the password |
| Camera | Face unlock (off by default) |
| Automation | Reading Music, Spotify and browser playback; applying the Terminal profile |
| Calendar | Showing events |
| Bluetooth | Headphone connections |
| Local network | Optional Wi-Fi portal and iPhone screen |
| Screen recording | iPhone screen streaming; matching dynamic wallpapers for the rug |
| Desktop / Downloads folders | Screenshots for the line, noticing AirDrop downloads |

## Security and privacy

- **Face unlock is not Face ID.** It compares your face with a normal camera and has no depth
  sensing. Your Mac password is kept in the Keychain and Islet types it into the lock screen.
  An identical twin, a video or a very similar face might unlock it. It is off by default; use
  Touch ID if security matters. Matching uses Apple's face identity print (the one Photos uses to
  tell people apart), requires several consecutive matching frames and a blink, and never learns
  from unlocks.
- **Private APIs.** The lock screen layer (SkyLight), now playing (MediaRemote), the iPhone screen
  (CGVirtualDisplay), brightness (DisplayServices) and face identity (Vision's unpublished
  `VNCreateFaceprintRequest`) use undocumented Apple interfaces. A macOS update can break them.
  For the same reason the app is not sandboxed and is not suitable for the Mac App Store.
- **Network.** Islet only goes online for features you use: weather (Open-Meteo) and lyrics
  (LRCLIB, sending only title, artist, album and duration). The Wi-Fi portal and iPhone screen
  work only on the local network with a secret key and are off by default. There is no analytics
  or tracking.
- **Clipboard history** stays in memory; items that password managers mark as concealed are skipped.
- **Wallpapers.** You can add any image you like, but images found on the web are often
  copyrighted. This repository only contains original wallpapers drawn in code.

If you find a security problem, please open an issue but leave out exploit details until it is fixed.

## Known limitations

- Since macOS 15.4, Apple restricts MediaRemote "now playing" data for third-party apps. Music,
  Spotify and browsers are supported; other players appear only if macOS allows it.
- The Wi-Fi portal and iPhone screen need both devices on the same Wi-Fi network.
- The iPhone screen sends JPEG frames: fine for documents, chat and music, not for video or games.
- Focus mode detection and a real audio waveform are not implemented; the waveform is animated.

## Project layout

```
Sources/Islet/
  App/          entry point, AppDelegate, menu bar, URL commands
  Notch/        panel window, shape, geometry, state, mouse tracking
  Views/        compact views, HUD, notifications, expanded tabs
  Services/     media, volume, brightness, key capture, battery, calendar, Bluetooth
  Portal/       AirDrop watcher, edge portal effects, shelf, optional Wi-Fi server
  Line/         screenshot clothesline
  Snap/         fn window snapping
  Tools/        keep-awake, keyboard lock, app cleaner
  Standby/      standby clock faces and backgrounds
  LockScreen/   lock screen layer, music card, Face ID-style animation
  FaceUnlock/   camera face unlock: enrolment, matching, blink detection
  MenuBar/      menu bar icon hiding
  Rug/          desktop rug
  Terminal/     Terminal.app profile
  Widgets/      desktop and notch widgets
  PhoneDisplay/ iPhone second screen
  Wallpaper/    animated scenes, still wallpapers, user library
  Effects/      screen effects
  Settings/     settings model and window
Sources/IsletPrivate/  Objective-C headers for CGVirtualDisplay
scripts/        build.sh, make-icon.swift
Resources/      Info.plist, entitlements
```

## Contributing

Issues and pull requests are welcome. Translations are especially welcome, since the UI is Turkish
for now.

## License

[MIT](LICENSE). Apple, Mac, MacBook, Face ID and Touch ID are trademarks of Apple Inc. Islet is not
affiliated with Apple.
