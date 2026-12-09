import AppKit
import SwiftUI

// The Control Center's detail panes; the window and sidebar are in ControlCenter.swift.

/// A switch with a caption under its label.
private struct SettingToggle: View {
    let title: String
    let detail: String
    let isOn: Binding<Bool>

    var body: some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
    }
}

/// A section footer that reads left to right like the rest of the pane.
private struct Footnote: View {
    let text: String

    var body: some View {
        Text(text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GeneralPane: View {
    let context: ControlCenterContext
    @AppStorage(Setting.automaticUpdates) private var automaticUpdates = true
    @AppStorage(Setting.showInMenuBar) private var showInMenuBar = false

    var body: some View {
        let login = context.launchAtLogin
        Form {
            Section("Startup") {
                SettingToggle(
                    title: "Launch at Login", detail: "Start Dynamic Notch when you log in.",
                    isOn: Binding(get: { login.isEnabled }, set: { login.set($0) })
                )
            }
            Section {
                SettingToggle(
                    title: "Show in Menu Bar",
                    detail: "An icon with Open, Check for Updates and Quit. Off saves a little battery; the Dock icon opens the app.",
                    isOn: $showInMenuBar
                )
            }
            Section("Updates") {
                SettingToggle(title: "Check Automatically", detail: "Look for a new version once a day.", isOn: $automaticUpdates)
                    .onChange(of: automaticUpdates) { _, enabled in context.updater.automaticallyChecks = enabled }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                Button("Check for Updates…") { context.updater.checkForUpdates() }
            }
            Section {
                Button("Reset to Defaults…", role: .destructive) { confirmReset() }
            } footer: {
                Footnote(text: "Turns every setting here back to how Dynamic Notch starts out, "
                    + "and the lock screen clock back to macOS's font.")
            }
        }
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "Reset Dynamic Notch to its defaults?"
        alert.informativeText = "All toggles, the Liquid Glass style and the lock screen clock font go back to their defaults."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { context.resetToDefaults() }
    }
}

struct MediaPane: View {
    let media: MediaController
    @AppStorage(Setting.nowPlaying) private var nowPlaying = true
    @AppStorage(Setting.liveSoundBars) private var liveBars = false
    @AppStorage(Setting.songChangeAlerts) private var songChanges = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Now Playing",
                    detail: "Spotify or Music beside the notch, and the player when you hover. Off also stops the sound bars' audio tap.",
                    isOn: $nowPlaying
                )
                .onChange(of: nowPlaying) { media.refreshAll() }
                SettingToggle(
                    title: "Live Sound Bars",
                    detail: "The bars beside the notch follow the music, not just in the open player. "
                        + "Keeps System Audio Recording (and its indicator) on while music plays, which uses more battery.",
                    isOn: $liveBars
                )
                .disabled(!nowPlaying)
                SettingToggle(
                    title: "Song Changes", detail: "When the next song starts, its title and artist show under the notch for a moment.",
                    isOn: $songChanges
                )
                .disabled(!nowPlaying)
            }
        }
    }
}

struct BatteryPane: View {
    @AppStorage(Setting.batteryAlerts) private var batteryAlerts = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Charging and Low Battery",
                    detail: "Show the charge when you plug in or unplug (and when it'll be full, once macOS knows), "
                        + "a warning at 20% and 10%, and Low Power Mode turning on or off.",
                    isOn: $batteryAlerts
                )
            }
        }
    }
}

struct AccessoriesPane: View {
    @AppStorage(Setting.headphonesAlerts) private var headphonesAlerts = true
    @AppStorage(Setting.outputAlerts) private var outputAlerts = true
    @AppStorage(Setting.privacyIndicators) private var privacyIndicators = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Headphones Battery", detail: "Show the battery when AirPods or other Bluetooth headphones connect.",
                    isOn: $headphonesAlerts
                )
                SettingToggle(
                    title: "Audio Output", detail: "Show which device is playing when the output switches.", isOn: $outputAlerts
                )
                SettingToggle(
                    title: "Camera and Microphone",
                    detail: "A green dot beside the notch while an app uses the camera, orange while one uses the microphone.",
                    isOn: $privacyIndicators
                )
            }
        }
    }
}

struct LockScreenPane: View {
    let lockScreen: LockScreen
    @AppStorage(Setting.showOnLockScreen) private var enabled = true
    @AppStorage(Setting.lockScreenWeather) private var weather = true
    @AppStorage(Setting.lockScreenArtwork) private var artwork = true
    @AppStorage(Setting.lockScreenArtworkPaused) private var artworkPaused = 60.0
    @AppStorage(ClockFont.key, store: ClockFont.preferences) private var clockFont = ClockFont.soft
    @AppStorage(ClockFont.weightKey, store: ClockFont.preferences) private var clockWeight = 640.0

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Show on Lock Screen", detail: "Battery under the clock, and the player above the password field.",
                    isOn: $enabled
                )
                SettingToggle(title: "Weather", detail: "Current weather at your location, from Open-Meteo.", isOn: $weather)
                    .disabled(!enabled)
                SettingToggle(
                    title: "Full Album Art",
                    detail: "While music plays, the cover becomes the lock screen wallpaper and sits large above the player. "
                        + "Your wallpaper is back when you unlock.",
                    isOn: $artwork
                )
                .disabled(!enabled)
                Picker("Hide Music After Pausing For", selection: $artworkPaused) {
                    Text("30 Seconds").tag(30.0)
                    Text("1 Minute").tag(60.0)
                    Text("5 Minutes").tag(300.0)
                    Text("15 Minutes").tag(900.0)
                    Text("Never").tag(0.0)
                }
                .disabled(!enabled)
            }
            .onChange(of: enabled) { lockScreen.refreshWeather() }
            .onChange(of: weather) { lockScreen.refreshWeather() }
            Section {
                Picker("Font", selection: $clockFont) {
                    ForEach(ClockFont.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: clockFont) { ClockFont.clearWeight() }
                if let weights = clockFont.weights {
                    LabeledContent("Weight") {
                        Slider(value: $clockWeight, in: weights) {
                            EmptyView()
                        } minimumValueLabel: {
                            Text("Aa").font(.system(size: 11, weight: .light))
                        } maximumValueLabel: {
                            Text("Aa").font(.system(size: 11, weight: .heavy))
                        }
                        .frame(width: 220)
                    }
                }
            } header: {
                Text("Clock")
            } footer: {
                Footnote(text: "The lock screen clock's font, the same setting as System Settings › Wallpaper › Clock. "
                    + "New York is the serif.")
            }
        }
    }
}

struct AppearancePane: View {
    @AppStorage(Setting.glassStyle) private var style = GlassStyle.regular
    @AppStorage(Setting.glassTint) private var tint = 0.1

    var body: some View {
        Form {
            Section {
                Picker("Style", selection: $style) {
                    ForEach(GlassStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Tint") {
                    HStack(spacing: 12) {
                        Slider(value: $tint, in: 0...0.6).frame(width: 180)
                        Text(tint, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                GlassPreview(style: style, tint: tint)
            } header: {
                Text("Liquid Glass")
            } footer: {
                Footnote(text: "Used by this window and the lock screen player. Frosted is the look before macOS 26.")
            }
        }
    }
}

/// The player card's glass over a colourful backdrop, so style and tint changes show without locking the Mac.
private struct GlassPreview: View {
    let style: GlassStyle
    let tint: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            LinearGradient(colors: [.orange, .pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 10) {
                Image(systemName: "music.note").font(.system(size: 20))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Song Title").font(.system(size: 13, weight: .semibold))
                    Text("Artist").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Image(systemName: "pause.fill")
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: 260)
            .liquidGlass(style, tint: tint, in: shape)
        }
        .frame(height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct AboutPane: View {
    private static let site = URL(string: "https://hiiruki.moe")
    private static let source = URL(string: "https://github.com/hiiruki/DynamicNotch")
    private static let sparkle = URL(string: "https://sparkle-project.org")

    var body: some View {
        let info = Bundle.main.infoDictionary ?? [:]
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dynamic Notch").font(.title2.bold())
                        Text("Version \(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))")
                            .foregroundStyle(.secondary)
                        Text(info["NSHumanReadableCopyright"] as? String ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                if let site = Self.site { Link("hiiruki.moe", destination: site) }
                if let source = Self.source { Link("Source on GitHub", destination: source) }
                if let sparkle = Self.sparkle { Link("Updates by Sparkle (MIT license)", destination: sparkle) }
            }
        }
    }
}
