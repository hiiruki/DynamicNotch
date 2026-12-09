# Changelog

## [0.15.1](https://github.com/hiiruki/DynamicNotch/compare/v0.15.0...v0.15.1) (2026-12-09)


### Bug Fixes

* drop the camera/microphone dot and the charge estimate ([63ffccf](https://github.com/hiiruki/DynamicNotch/commit/63ffccf849ac75b7a2163f26b331ba8f70e494e5))

## [0.15.0](https://github.com/hiiruki/DynamicNotch/compare/v0.14.4...v0.15.0) (2026-12-09)


### Features

* camera and microphone dot, song change peek, charge estimate, Low Power Mode banner ([f9e4e9c](https://github.com/hiiruki/DynamicNotch/commit/f9e4e9c90dad1432e3a7d584c2ee4500e4723de0))

## [0.14.4](https://github.com/hiiruki/DynamicNotch/compare/v0.14.3...v0.14.4) (2026-12-07)


### Bug Fixes

* **island:** open the player when the cursor was already resting on the notch ([18dd71d](https://github.com/hiiruki/DynamicNotch/commit/18dd71d61e4a36355f5f884433c1bd5c086da5cf))


### Performance Improvements

* **power:** signal WallpaperAgent directly, keep the audio tap through quick re-hovers ([d4f078e](https://github.com/hiiruki/DynamicNotch/commit/d4f078efbcf89f0e1dc957b8cefec1b57233b5c8))

## [0.14.3](https://github.com/hiiruki/DynamicNotch/compare/v0.14.2...v0.14.3) (2026-12-07)


### Performance Improvements

* **power:** wake only when the cursor reaches the island, and read the player less ([dce9d22](https://github.com/hiiruki/DynamicNotch/commit/dce9d22fd3ddb6229663aab05bee2077e7dc42ec))

## [0.14.2](https://github.com/hiiruki/DynamicNotch/compare/v0.14.1...v0.14.2) (2026-12-06)


### Performance Improvements

* **power:** only tap system audio for visible live bars, hide the menu bar icon by default ([996c643](https://github.com/hiiruki/DynamicNotch/commit/996c64347127c82ed9f775d84f7be54e5d4594cb))

## [0.14.1](https://github.com/hiiruki/DynamicNotch/compare/v0.14.0...v0.14.1) (2026-12-04)


### Bug Fixes

* **lockscreen:** keep a wallpaper picked after a crash, and soften covers off the main thread ([9be7133](https://github.com/hiiruki/DynamicNotch/commit/9be71337388207afd1b98df2f997f747e9f3f8c7))

## [0.14.0](https://github.com/hiiruki/DynamicNotch/compare/v0.13.0...v0.14.0) (2026-12-04)


### Features

* **island:** leave the idle island out of screenshots and recordings ([435478d](https://github.com/hiiruki/DynamicNotch/commit/435478d1a8cc650024cf14ebaf84a752955df80c))

## [0.13.0](https://github.com/hiiruki/DynamicNotch/compare/v0.12.0...v0.13.0) (2026-12-03)


### Features

* **player:** repeat one song in Music, with the repeat.1 icon ([3120300](https://github.com/hiiruki/DynamicNotch/commit/3120300098522b6b27be15b38955fbd04e2966cb))

## [0.12.0](https://github.com/hiiruki/DynamicNotch/compare/v0.11.1...v0.12.0) (2026-12-03)


### Features

* **player:** shuffle and repeat buttons ([8620812](https://github.com/hiiruki/DynamicNotch/commit/8620812198c1ffd9df76ee0963446b035e1a8be4))

## [0.11.1](https://github.com/hiiruki/DynamicNotch/compare/v0.11.0...v0.11.1) (2026-12-03)


### Bug Fixes

* **lockscreen:** stop WallpaperAgent from writing the cover back over your wallpaper ([95e4662](https://github.com/hiiruki/DynamicNotch/commit/95e4662c3280ec9d1e1fdc8b055c17d18c71ae12))

## [0.11.0](https://github.com/hiiruki/DynamicNotch/compare/v0.10.1...v0.11.0) (2026-12-03)


### Features

* **lockscreen:** hide the player too once the music has been paused too long ([dee082d](https://github.com/hiiruki/DynamicNotch/commit/dee082dbb8285ad09a482b5c4447fbd4a3738430))

## [0.10.1](https://github.com/hiiruki/DynamicNotch/compare/v0.10.0...v0.10.1) (2026-12-03)


### Bug Fixes

* **lockscreen:** keep your wallpaper once the music has been paused too long ([631659e](https://github.com/hiiruki/DynamicNotch/commit/631659e6f3869f0f6e6c5e9f5947762422426b78))

## [0.10.0](https://github.com/hiiruki/DynamicNotch/compare/v0.9.4...v0.10.0) (2026-12-03)


### Features

* **lockscreen:** put the wallpaper back when the music stays paused ([c3b3ed8](https://github.com/hiiruki/DynamicNotch/commit/c3b3ed8d51a74ba3c6d848df7a0c5614b4f666b0))

## [0.9.4](https://github.com/hiiruki/DynamicNotch/compare/v0.9.3...v0.9.4) (2026-12-03)


### Performance Improvements

* **player:** fetch a new Spotify track's cover and explicit flag in parallel ([62c2f25](https://github.com/hiiruki/DynamicNotch/commit/62c2f254345a733e75bd885966ce4ad6b0819758))

## [0.9.3](https://github.com/hiiruki/DynamicNotch/compare/v0.9.2...v0.9.3) (2026-12-03)


### Performance Improvements

* **island:** draw the sound bars with Core Animation, not SwiftUI ([8849917](https://github.com/hiiruki/DynamicNotch/commit/88499174ff4e52ecc1e38b1a07978650938c0420))

## [0.9.2](https://github.com/hiiruki/DynamicNotch/compare/v0.9.1...v0.9.2) (2026-12-03)


### Bug Fixes

* **audio:** don't race the meter when the output changes mid-song ([5b6b2fc](https://github.com/hiiruki/DynamicNotch/commit/5b6b2fcca3471e1b3400b1960619553eb1f2b511))


### Performance Improvements

* **player:** smaller covers, idle bars when paused or the display sleeps ([5ec6c55](https://github.com/hiiruki/DynamicNotch/commit/5ec6c5556e630400e9e3c3ca506d241f512f5fb6))

## [0.9.1](https://github.com/hiiruki/DynamicNotch/compare/v0.9.0...v0.9.1) (2026-12-03)


### Bug Fixes

* keep permissions across updates, and harden player, weather and lock screen ([d28430c](https://github.com/hiiruki/DynamicNotch/commit/d28430c7a8134c054c23231f97f2e7cfcc428762))

## [0.9.0](https://github.com/hiiruki/DynamicNotch/compare/v0.8.3...v0.9.0) (2026-12-03)


### Features

* lock screen clock font, Reset to Defaults and an About pane ([b376bd0](https://github.com/hiiruki/DynamicNotch/commit/b376bd003d100f6b2ab93c28f8d20a96464db761))

## [0.8.3](https://github.com/hiiruki/DynamicNotch/compare/v0.8.2...v0.8.3) (2026-12-03)


### Bug Fixes

* **lockscreen:** soften the album art wallpaper ([e911510](https://github.com/hiiruki/DynamicNotch/commit/e9115103f409f4691b72d3bfe701fd441ab3195e))

## [0.8.2](https://github.com/hiiruki/DynamicNotch/compare/v0.8.1...v0.8.2) (2026-12-03)


### Bug Fixes

* **lockscreen:** full album art as the real lock screen wallpaper ([0594283](https://github.com/hiiruki/DynamicNotch/commit/05942835a10a0ffb8d53ab648229f7269dd29643))

## [0.8.1](https://github.com/hiiruki/DynamicNotch/compare/v0.8.0...v0.8.1) (2026-12-03)


### Bug Fixes

* **lockscreen:** show the account picture and password field over full album art ([6a32ce7](https://github.com/hiiruki/DynamicNotch/commit/6a32ce72f61df33c8cefc212ff59a80fd685af00))

## [0.8.0](https://github.com/hiiruki/DynamicNotch/compare/v0.7.1...v0.8.0) (2026-12-03)


### Features

* Control Center window, full album art lock screen and adjustable Liquid Glass ([38c8b58](https://github.com/hiiruki/DynamicNotch/commit/38c8b585f78c2f8ac91ccb8a85734d547f56efc2))

## [0.7.1](https://github.com/hiiruki/DynamicNotch/compare/v0.7.0...v0.7.1) (2026-12-03)


### Bug Fixes

* **island:** smoother open and close animations ([9c67a62](https://github.com/hiiruki/DynamicNotch/commit/9c67a6240e59f2865ee2def9c0b0cb9349acf655))

## [0.7.0](https://github.com/hiiruki/DynamicNotch/compare/v0.6.0...v0.7.0) (2026-12-03)


### Features

* hello intro after an install or update ([5382900](https://github.com/hiiruki/DynamicNotch/commit/5382900a5c94407bb7d80ed28aa7ebcc7dc909a5))

## [0.6.0](https://github.com/hiiruki/DynamicNotch/compare/v0.5.0...v0.6.0) (2026-12-03)


### Features

* weather, battery and a Liquid Glass player on the lock screen ([1de2392](https://github.com/hiiruki/DynamicNotch/commit/1de2392a7873344e8ad32429ffe23bdbc9bd1992))

## [0.5.0](https://github.com/hiiruki/DynamicNotch/compare/v0.4.0...v0.5.0) (2026-12-03)


### Features

* **player:** show Spotify's explicit badge before the artist ([0dfe749](https://github.com/hiiruki/DynamicNotch/commit/0dfe749f0c0c85c873fd8857a0b77b8f19e1d551))

## [0.4.0](https://github.com/hiiruki/DynamicNotch/compare/v0.3.1...v0.4.0) (2026-12-02)


### Features

* cream liquid-glass app icon ([d7802d0](https://github.com/hiiruki/DynamicNotch/commit/d7802d0d89a9eb90a6d7db1904e2fbd2c30493c1))

## [0.3.1](https://github.com/hiiruki/DynamicNotch/compare/v0.3.0...v0.3.1) (2026-12-02)


### Bug Fixes

* **player:** cap and cache Spotify cover downloads ([482ab80](https://github.com/hiiruki/DynamicNotch/commit/482ab80b6c0daae7cccbfbebaf8adddb3b03d5fe))
* **security:** sign with the hardened runtime ([62776c9](https://github.com/hiiruki/DynamicNotch/commit/62776c97603f719d1154a7b7a57cb5457f8074a2))
* **updates:** require a signed feed and verify downloads before unpacking ([3b60bed](https://github.com/hiiruki/DynamicNotch/commit/3b60bedcd0ce521c53b4de9efa208cfc98e11469))

## [0.3.0](https://github.com/hiiruki/DynamicNotch/compare/v0.2.0...v0.3.0) (2026-12-02)


### Features

* notify when an update is ready ([34c9614](https://github.com/hiiruki/DynamicNotch/commit/34c9614b53761c027cfc9ded33158ad33706742d))

## [0.2.0](https://github.com/hiiruki/DynamicNotch/compare/v0.1.0...v0.2.0) (2026-12-02)


### Features

* Sparkle auto-updates, About panel and Hiiruki app metadata ([57165af](https://github.com/hiiruki/DynamicNotch/commit/57165af8a18b3f4b85e7db1a7a51fa222634bff2))

## 0.1.0 (2026-12-02)


### Features

* add Dynamic Island app for the MacBook notch ([cb135fa](https://github.com/hiiruki/DynamicNotch/commit/cb135fa989395cbb605ba114931f7d9100258332))
* AirPods and battery live activities ([61f75a2](https://github.com/hiiruki/DynamicNotch/commit/61f75a2fba5e9c2be2157e2f94bb784d1b754fc5))
* audio output live activity; sound bars follow the new output ([545c4bb](https://github.com/hiiruki/DynamicNotch/commit/545c4bbf6d73b473fed366e5bed7858560a0b76b))
* **audio:** tint sound bars with a gradient from the album cover ([4c7aa5b](https://github.com/hiiruki/DynamicNotch/commit/4c7aa5bca324306f8c9bdeb1f3f47bda963ebb7d))
* gradient app icon and notched-display menu bar glyph ([dbf1854](https://github.com/hiiruki/DynamicNotch/commit/dbf18548bbd644127da509206f14ac8ee32784df))
* launch at login ([cb1864d](https://github.com/hiiruki/DynamicNotch/commit/cb1864d2ba13d6b2510d631c26ca30e63f4fa991))
* **player:** click or drag the progress bar to seek ([608a764](https://github.com/hiiruki/DynamicNotch/commit/608a7645989670f6e805aeb666f661e79200b776))
* **player:** open the source app when the island is clicked ([e7b6732](https://github.com/hiiruki/DynamicNotch/commit/e7b6732773cf6bff445295367826a11fd3ad8349))
* show the app version in the menu bar menu ([8a43eb3](https://github.com/hiiruki/DynamicNotch/commit/8a43eb32d0f1756b7a65895fc077b2ccaba0d64c))
* timer live activity, split island and swipe between activities ([23d3151](https://github.com/hiiruki/DynamicNotch/commit/23d3151d6a05fdcdffa3783ae3acfcf6e6960208))
* **timer:** mirror the Clock app's timer; make the split bubble clickable ([d6802d7](https://github.com/hiiruki/DynamicNotch/commit/d6802d735f121db38ada991655c8cfd538be2047))


### Bug Fixes

* **audio:** match the iPhone island's sound-bar colour ([b6a3a6a](https://github.com/hiiruki/DynamicNotch/commit/b6a3a6aa53ac3694357158f2f8b398bd74065d1d))
* **audio:** tint sound bars with the cover's dominant colour like iPhone ([380ed25](https://github.com/hiiruki/DynamicNotch/commit/380ed259982328c3044368ff6f55ff6cec16a5f7))
* **headphones:** don't announce devices already connected at launch ([ae5bef3](https://github.com/hiiruki/DynamicNotch/commit/ae5bef36c0b2db5d2ceb6df3eb2354dd8e0854d7))
* **island:** sharper album art with a subtler corner ([59b213b](https://github.com/hiiruki/DynamicNotch/commit/59b213b9625696350410c1f8570ad5c21a0204e2))
* **layout:** inset live activities evenly with concentric rounded artwork ([20a75b0](https://github.com/hiiruki/DynamicNotch/commit/20a75b045198e24b64dbe833c6a994c3edcf6a30))
* **layout:** keep live activities from covering menu bar items ([ba055f5](https://github.com/hiiruki/DynamicNotch/commit/ba055f5df855bc4a1db655aaf7597a26eba382ff))
* **layout:** show live activities beside the notch like the iPhone island ([0a6403e](https://github.com/hiiruki/DynamicNotch/commit/0a6403e5f8d033290366772a6fc3b70dca3fdb43))
* **player:** open the source app from the artwork, title and artist only ([13839a0](https://github.com/hiiruki/DynamicNotch/commit/13839a031aa7de3de8345c957ba3c36b3c2c0560))


### Reverts

* remove the timer, split island and swipe ([7da2012](https://github.com/hiiruki/DynamicNotch/commit/7da2012d7cd236a31b0e6e5e26e1115d3f4546c5))
