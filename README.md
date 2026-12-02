<p align="center">
  <img src="docs/logo.png" width="160" alt="Dynamic Notch app icon">
</p>

<h1 align="center">Dynamic Notch</h1>

<p align="center">
  An iPhone-style Dynamic Island for the MacBook notch: live activities for music, battery, AirPods and audio output.
</p>

## Features

### Now Playing

While Spotify or Apple Music plays, the album artwork and live sound bars sit either side of the notch. The bars follow the actual audio (five frequency bands) and take their colour from the album cover, like the iPhone.

<p align="center"><img src="docs/showcase/now-playing.png" width="560" alt="Now Playing live activity beside the notch"></p>

### Player

Hover over the notch to expand it: artwork, title and artist, a seek bar you can click or drag, and previous / play-pause / next. Click the artwork or title to jump to Spotify or Music.

<p align="center"><img src="docs/showcase/player.png" width="560" alt="Expanded player with seek bar and controls"></p>

### Battery

Plugging in shows the charge, unplugging shows the level, and dropping past 20% and 10% on battery shows a red warning.

| Charging | Low battery |
| :---: | :---: |
| <img src="docs/showcase/charging.png" width="400" alt="Charging live activity"> | <img src="docs/showcase/low-battery.png" width="400" alt="Low battery warning"> |

### AirPods and audio output

When AirPods or other Bluetooth headphones connect, a ring shows their battery. Switching the audio output (AirPods, the Mac speakers, a display, AirPlay) shows which device is playing now, and the sound bars follow it.

| AirPods battery | Output switched |
| :---: | :---: |
| <img src="docs/showcase/airpods.png" width="400" alt="AirPods battery ring"> | <img src="docs/showcase/output.png" width="400" alt="Audio output banner"> |

### Also

- Live activities stay as wide as the notch plus a 28 pt wing on each side, so menu bar icons beside the notch stay visible.
- Launch at Login, toggled from the menu bar icon.

## Requirements

- A MacBook with a notch, running macOS 14.2 or later (needed for Core Audio process taps).
- Spotify or Apple Music for Now Playing.
- Swift 5.10 or later. The Command Line Tools are enough; Xcode isn't required.

## Build and run

```sh
./build.sh                    # build, lint (SwiftLint) and package build/DynamicNotch.app
open build/DynamicNotch.app
./test.sh                     # unit tests
```

The first build downloads the SwiftLint plugin. SwiftLint runs on every build in strict mode, so warnings fail the build.

To keep it installed, copy `build/DynamicNotch.app` to `/Applications`, open that copy once, then turn **Launch at Login** off and on from the menu bar icon so the login item points to it.

## Permissions

| Prompt | Why |
| --- | --- |
| Automation (Spotify, Music) | Read the current track; play, pause, skip and seek. |
| System Audio Recording | Live sound bars. Audio is analysed in memory and never recorded. macOS shows its recording indicator while music plays. |
| Bluetooth | AirPods and headphones battery. |

## Limitations

- Now Playing supports Spotify and Apple Music only. Other players (such as browsers) would need macOS's private Now Playing API, which macOS 15.4 and later restrict.
- The sound bars react to everything the Mac plays, not just the music player.
- Builds are ad-hoc signed, so macOS may ask for the permissions again after a rebuild.
- With the lid closed (no notch on screen), a stand-in notch is drawn in the menu bar.
