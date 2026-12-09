<p align="center">
  <img src="docs/logo.png" width="160" alt="Dynamic Notch app icon">
</p>

<h1 align="center">Dynamic Notch</h1>

<p align="center">
  An iPhone-style Dynamic Island for the MacBook notch: live activities for music, battery, AirPods and audio output.
</p>

## Features

### Welcome

After an install, and once after each update, the island opens with a handwritten "hello". **Get Started** returns it to the usual island.

<p align="center"><img src="docs/showcase/intro.gif" width="440" alt="The island opens, writes hello, and closes after Get Started"></p>

### Now Playing

While Spotify or Apple Music plays, the album artwork and sound bars sit either side of the notch, the bars tinted from the album cover like the iPhone. In the open player and on the lock screen the bars follow the actual audio (five frequency bands); beside the notch they bounce on their own, so nothing listens to the audio while you just work. Turn on **Live Sound Bars** in the Media pane to have them follow the audio there too, at some battery cost. In Low Power Mode the bars stand still. When the next song starts, its title and artist show under the notch for a moment (**Song Changes** in the Media pane).

<p align="center"><img src="docs/showcase/now-playing.png" width="560" alt="Now Playing live activity beside the notch"></p>

### Player

Hover over the notch to expand it: artwork, title and artist, a seek bar you can click or drag, previous / play-pause / next, and shuffle and repeat on either side (lit when on). In Music, repeat also cycles to repeating the current song (**1** on the icon); Spotify's AppleScript only has repeat on or off, so there it's on or off. Explicit Spotify tracks show an **E** badge before the artist, like in Spotify. Click the artwork or title to jump to Spotify or Music. Like on the iPhone, screenshots and screen recordings leave the island out while it has nothing to show.

<p align="center"><img src="docs/showcase/player.png" width="560" alt="Expanded player with seek bar and controls"></p>

### Battery

Plugging in shows the charge, and once macOS has an estimate (usually within a minute or two) when it'll be full. Unplugging shows the level, dropping past 20% and 10% on battery shows a red warning, and Low Power Mode turning on or off shows a banner.

| Charging | Low battery |
| :---: | :---: |
| <img src="docs/showcase/charging.png" width="400" alt="Charging live activity"> | <img src="docs/showcase/low-battery.png" width="400" alt="Low battery warning"> |

### AirPods and audio output

When AirPods or other Bluetooth headphones connect, a ring shows their battery. Switching the audio output (AirPods, the Mac speakers, a display, AirPlay) shows which device is playing now, and the sound bars follow it.

Like the iPhone, a dot beside the notch shows while an app uses the camera (green) or the microphone (orange). It can be turned off in the Accessories pane.

| AirPods battery | Output switched |
| :---: | :---: |
| <img src="docs/showcase/airpods.png" width="400" alt="AirPods battery ring"> | <img src="docs/showcase/output.png" width="400" alt="Audio output banner"> |

### Lock Screen

When the Mac is locked, a status line under the clock shows the weather, the battery (a bolt while charging) and the battery of connected Bluetooth headphones. While music is playing, a Liquid Glass player sits above the password field, and its buttons and seek bar work without unlocking. On macOS 14 and 15 the player uses a frosted background instead.

<p align="center"><img src="docs/showcase/lockscreen.png" width="480" alt="Weather, battery and a glass player on the lock screen"></p>

With **Full Album Art** on, a blurred, slightly dimmed copy of the cover becomes the lock screen wallpaper while music plays, and the cover itself sits large above the player, under the system clock, account picture and password field. Your own wallpaper is put back when you unlock. Once the music has been paused for longer than the time picked in the Lock Screen pane (1 minute by default), the player and album art leave the lock screen and your wallpaper is back; they return when it plays again. The lock screen clock's font and weight (New York is the serif) can be picked in the Control Center's Lock Screen pane; it's the same setting as System Settings › Wallpaper › Clock.

<p align="center"><img src="docs/showcase/lockscreen-art.png" width="480" alt="The album cover filling the lock screen above the player"></p>

### Control Center

Dynamic Notch is a regular app: open it from the Dock or Launchpad to turn each feature on or off, pick the lock screen clock font, and choose the Liquid Glass style (Regular, Clear or Frosted) and tint. The window and the lock screen player use the same glass. A menu bar icon can be turned on in General (**Show in Menu Bar**); it's off by default to save battery. **Reset to Defaults…** in General puts every setting, and the clock font, back to how they start out, and **About** shows the version and links. When it starts at login, only the island appears.

<p align="center"><img src="docs/showcase/controlcenter.png" width="560" alt="The Control Center window with the Lock Screen pane open"></p>

### Also

- Live activities stay as wide as the notch plus a 28 pt wing on each side, so menu bar icons beside the notch stay visible.
- Launch at Login, in the Control Center's General pane.
- Updates itself with [Sparkle](https://sparkle-project.org): it checks once a day (toggle **Check Automatically** in General) and posts a notification when a new version is ready, or choose **Check for Updates…**.

## Requirements

- A MacBook with a notch, running macOS 14.2 or later (needed for Core Audio process taps).
- Spotify or Apple Music for Now Playing.
- Swift 5.10 or later. The Command Line Tools are enough; Xcode isn't required.

## Install

Download `DynamicNotch-<version>.dmg` from [Releases](https://github.com/hiiruki/DynamicNotch/releases) and drag the app to Applications.

Release builds are signed with a self-signed certificate, not notarized, so macOS blocks the first launch. Open it anyway from **System Settings › Privacy & Security › Open Anyway**, or run:

```sh
xattr -dr com.apple.quarantine /Applications/DynamicNotch.app
```

After that, new versions install themselves through Sparkle and keep the permissions you've already given.

## Build and run

```sh
./build.sh                    # build, lint (SwiftLint) and package build/DynamicNotch.app
open build/DynamicNotch.app
./test.sh                     # unit tests
```

The first build downloads the SwiftLint plugin. SwiftLint runs on every build in strict mode, so warnings fail the build.

To keep it installed, copy `build/DynamicNotch.app` to `/Applications`, open that copy once, then turn **Launch at Login** off and on in the Control Center so the login item points to it.

## Releases

Versions follow [Semantic Versioning](https://semver.org) and are derived from [Conventional Commits](https://www.conventionalcommits.org) by [release-please](https://github.com/googleapis/release-please):

| Commit | Bump |
| --- | --- |
| `fix: …` | patch (0.1.0 → 0.1.1) |
| `feat: …` | minor (0.1.0 → 0.2.0) |
| `feat!: …` or a `BREAKING CHANGE:` footer | major (0.1.0 → 1.0.0) |

CI tests and builds every push. Every push to `main` also updates a release pull request with the next version and `CHANGELOG.md`. Merging the release PR tags `vX.Y.Z` and publishes the GitHub release. A macOS runner then tests, builds and attaches the DMG and `appcast.xml`, the Sparkle feed the app checks at `releases/latest/download/appcast.xml`. To pick a version yourself, add a `Release-As: 1.0.0` footer to a commit. `./package.sh` and `./appcast.sh` build the same DMG and feed locally.

Updates are signed with an EdDSA key. The public half is `SUPublicEDKey` in `Info.plist`. The private half is the `SPARKLE_PRIVATE_KEY` secret of the `release` environment, which only `main` can use. It's also kept in the maintainer's login Keychain (account `dynamicnotch`) and password manager. Without the private key, installed copies can no longer be updated. The app accepts only a signed feed (`SURequireSignedFeed`) and checks the download's signature before unpacking it (`SUVerifyUpdateBeforeExtraction`).

The app is signed with the hardened runtime, so other programs can't inject code into it to borrow its permissions.

## Permissions

| Prompt | Why |
| --- | --- |
| Automation (Spotify, Music) | Read the current track; play, pause, skip, seek, shuffle and repeat. |
| System Audio Recording | Live sound bars. Audio is analysed in memory and never recorded. It only runs while music plays and the player is open, the lock screen shows, or Live Sound Bars is on; macOS shows its recording indicator meanwhile. |
| Bluetooth | AirPods and headphones battery. |
| Location | Weather on the lock screen, from [Open-Meteo](https://open-meteo.com). Only the coordinates are sent. |

## Limitations

- Now Playing supports Spotify and Apple Music only. Other players (such as browsers) would need macOS's private Now Playing API, which macOS 15.4 and later restrict.
- macOS has no public API for drawing on the lock screen. The lock screen uses private SkyLight calls, as boring.notch does, so a macOS update could stop it from showing.
- Nothing can be drawn between the lock screen's wallpaper and its clock or login controls, so Full Album Art swaps the desktop picture while the Mac is locked. Because macOS has no API to read back its wallpaper choice, the wallpaper settings file (`~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`) is backed up and restored as-is on unlock; if the app quits or crashes while locked, it's restored at the next launch.
- The sound bars react to everything the Mac plays, not just the music player.
- Builds are signed with a self-signed certificate ("Dynamic Notch Self-Signed"), so permissions carry over between updates. Updating from 0.9.0 or earlier (ad-hoc signed) asks for them once more. `build.sh` falls back to ad-hoc signing on Macs without that certificate, where every rebuild asks again.
- With the lid closed (no notch on screen), a stand-in notch is drawn in the menu bar.

## Credits

Made by [Hiiruki](https://hiiruki.moe). Updates by [Sparkle](https://sparkle-project.org) (MIT license, shipped in the app bundle).
