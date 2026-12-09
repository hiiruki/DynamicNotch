@testable import DynamicNotch
import CoreAudio
import Foundation
import Testing

struct PowerActivityTests {
    private func state(_ onAC: Bool, _ percent: Int) -> PowerMonitor.State { .init(onAC: onAC, percent: percent) }

    @Test func plugAndUnplug() {
        #expect(PowerMonitor.activity(from: state(false, 50), to: state(true, 50)) == .charging(percent: 50, minutesToFull: nil))
        #expect(PowerMonitor.activity(from: state(true, 80), to: state(false, 80)) == .unplugged(percent: 80))
    }

    @Test func chargeEstimateShowsWhenItArrivesSoonAfterPluggingIn() {
        let plugged = PowerMonitor.State(onAC: true, percent: 50)
        let estimated = PowerMonitor.State(onAC: true, percent: 50, minutesToFull: 80)
        #expect(PowerMonitor.activity(from: state(false, 50), to: estimated) == .charging(percent: 50, minutesToFull: 80))
        #expect(PowerMonitor.activity(from: plugged, to: estimated, awaitingEstimate: true) == .charging(percent: 50, minutesToFull: 80))
        // Later estimates, or one arriving long after plugging in, stay quiet.
        #expect(PowerMonitor.activity(from: plugged, to: estimated, awaitingEstimate: false) == nil)
        #expect(PowerMonitor.activity(from: estimated, to: PowerMonitor.State(onAC: true, percent: 51, minutesToFull: 75)) == nil)
    }

    @Test func lowBatteryOnlyWhenCrossingAMarkOnBattery() {
        #expect(PowerMonitor.activity(from: state(false, 21), to: state(false, 20)) == .lowBattery(percent: 20))
        #expect(PowerMonitor.activity(from: state(false, 11), to: state(false, 10)) == .lowBattery(percent: 10))
        #expect(PowerMonitor.activity(from: state(false, 19), to: state(false, 18)) == nil)
        #expect(PowerMonitor.activity(from: state(true, 21), to: state(true, 20)) == nil)
        #expect(PowerMonitor.activity(from: state(false, 9), to: state(false, 12)) == nil)
    }
}

struct HeadphonesBatteryTests {
    private let json = Data("""
        {"SPBluetoothDataType": [{
          "controller_properties": {},
          "device_connected": [
            {"Firman's AirPods Pro": {"device_address": "AA:BB:CC:DD:EE:FF", "device_batteryLevelLeft": "80%",
                                      "device_batteryLevelRight": "65%", "device_batteryLevelCase": "40%"}},
            {"Studio Headphones": {"device_address": "11:22:33:44:55:66", "device_batteryLevelMain": "90%"}}
          ]
        }]}
        """.utf8)

    @Test func lowestEarbudIgnoringTheCase() {
        #expect(HeadphonesMonitor.battery(inSystemProfilerJSON: json, address: "aa-bb-cc-dd-ee-ff") == 65)
    }

    @Test func singleBatteryHeadphones() {
        #expect(HeadphonesMonitor.battery(inSystemProfilerJSON: json, address: "11-22-33-44-55-66") == 90)
    }

    @Test func unknownDeviceOrNoDevicesConnected() {
        #expect(HeadphonesMonitor.battery(inSystemProfilerJSON: json, address: "00-00-00-00-00-00") == nil)
        let none = Data(#"{"SPBluetoothDataType": [{"device_not_connected": []}]}"#.utf8)
        #expect(HeadphonesMonitor.battery(inSystemProfilerJSON: none, address: "aa-bb-cc-dd-ee-ff") == nil)
    }
}

struct AudioOutputTests {
    @Test func symbolsByModelThenConnection() {
        #expect(audioDeviceSymbol(name: "Firman's AirPods Pro") == "airpodspro")
        #expect(audioDeviceSymbol(name: "AirPods Max", transport: kAudioDeviceTransportTypeBluetooth) == "airpodsmax")
        #expect(audioDeviceSymbol(name: "MacBook Pro Speakers", transport: kAudioDeviceTransportTypeBuiltIn) == "laptopcomputer")
        #expect(audioDeviceSymbol(name: "External Headphones", transport: kAudioDeviceTransportTypeBuiltIn) == "headphones")
        #expect(audioDeviceSymbol(name: "Google Nest Mini", transport: kAudioDeviceTransportTypeBluetooth) == "headphones")
        #expect(audioDeviceSymbol(name: "LG UltraFine", transport: kAudioDeviceTransportTypeDisplayPort) == "display")
        #expect(audioDeviceSymbol(name: "Living Room", transport: kAudioDeviceTransportTypeAirPlay) == "airplayaudio")
    }

    @Test func outputBannerGrowsBelowTheNotchOnly() {
        let model = NotchModel()
        model.activity = .charging(percent: 50, minutesToFull: nil)
        let compact = model.size
        model.activity = .outputDevice(name: "MacBook Pro Speakers", symbol: "laptopcomputer")
        #expect(model.size.width == compact.width) // never wider: the menu bar beside the notch stays clear
        #expect(model.size.height == compact.height + 28)
    }
}

struct IntroTests {
    @Test func introStaysUpUntilGetStarted() {
        let model = NotchModel()
        model.intro = "Welcome to Dynamic Notch"
        model.hovering = true
        model.activity = .charging(percent: 50, minutesToFull: nil)
        #expect(model.mode == .intro) // a hover or live activity must not hide the Get Started button
        model.intro = nil
        #expect(model.mode == .activity)
    }
}

struct LockWallpaperTests {
    @Test func secondTrackKeepsTheRealWallpaperAndUnlockPutsItBack() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = LockWallpaper.Files(store: folder.appending(path: "Index.plist"), folder: folder.appending(path: "DynamicNotch"))
        let original = Data("the user's wallpaper".utf8)
        try original.write(to: files.store)

        try LockWallpaper.backUp(files)
        try Data("first cover".utf8).write(to: files.store) // what setDesktopImageURL leaves in the store
        try LockWallpaper.backUp(files) // the next track while still locked
        try LockWallpaper.putBack(files)

        #expect(try Data(contentsOf: files.store) == original)
        #expect(!FileManager.default.fileExists(atPath: files.backup.path)) // a later launch mustn't restore it again
    }

    @Test func staleBackupIsDroppedWithoutTouchingTheNewWallpaper() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = LockWallpaper.Files(store: folder.appending(path: "Index.plist"), folder: folder.appending(path: "DynamicNotch"))
        try Data("old wallpaper".utf8).write(to: files.store)
        try LockWallpaper.backUp(files) // the app then died while locked
        let chosenSince = Data("wallpaper picked after the crash".utf8)
        try chosenSince.write(to: files.store)

        LockWallpaper.discardBackup(files)

        #expect(try Data(contentsOf: files.store) == chosenSince)
        #expect(!FileManager.default.fileExists(atPath: files.backup.path))
        #expect(LockWallpaper.isCover(URL(fileURLWithPath: "/x/Lock Screen Cover 1234.png")))
        #expect(!LockWallpaper.isCover(URL(fileURLWithPath: "/System/Library/Desktop Pictures/DefaultDesktop.heic")))
    }
}

struct PauseCountdownTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func pauseBeforeLockingCountsAndLaterPausedRefreshesKeepTheStart() {
        var countdown = PauseCountdown()
        countdown.paused(at: start)
        countdown.paused(at: start + 20) // a refresh, or the unlock/lock after WallpaperAgent restarts
        #expect(!countdown.isOver(limit: 30, at: start + 29))
        #expect(countdown.isOver(limit: 30, at: start + 30))
    }

    @Test func playingRestartsItAndNeverDoesntRunOut() {
        var countdown = PauseCountdown()
        countdown.paused(at: start)
        countdown.played()
        #expect(!countdown.isOver(limit: 30, at: start + 41))
        countdown.paused(at: start + 50)
        #expect(!countdown.isOver(limit: 30, at: start + 79))
        #expect(countdown.isOver(limit: 30, at: start + 80))
        #expect(!countdown.isOver(limit: 0, at: start + 10_000))
    }
}

struct WeatherTests {
    @Test func symbolsByWMOCodeAndDaylight() {
        #expect(WeatherMonitor.symbol(code: 0, isDay: true) == "sun.max")
        #expect(WeatherMonitor.symbol(code: 0, isDay: false) == "moon.stars")
        #expect(WeatherMonitor.symbol(code: 2, isDay: false) == "cloud.moon")
        #expect(WeatherMonitor.symbol(code: 81, isDay: true) == "cloud.rain")
        #expect(WeatherMonitor.symbol(code: 86, isDay: true) == "cloud.snow")
        #expect(WeatherMonitor.symbol(code: 96, isDay: true) == "cloud.bolt.rain")
        #expect(WeatherMonitor.symbol(code: 3, isDay: true) == "cloud")
    }

    @Test func readsOpenMeteoCurrentWeather() throws {
        let json = #"{"current":{"time":"2026-12-03T12:00","interval":900,"temperature_2m":17.4,"weather_code":61,"is_day":0}}"#
        // Decoding throws if any key is misnamed; the temperature text depends on the locale (°C or °F), so it isn't pinned.
        #expect(try WeatherMonitor.current(fromForecast: Data(json.utf8)).symbol == "cloud.rain")
    }
}

struct RepeatModeTests {
    @Test func musicCyclesThroughOneSongSpotifyOnlyOnAndOff() {
        #expect(MediaApp.music.repeatMode(after: .off) == .all)
        #expect(MediaApp.music.repeatMode(after: .all) == .one)
        #expect(MediaApp.music.repeatMode(after: .one) == .off)
        #expect(MediaApp.spotify.repeatMode(after: .off) == .all)
        #expect(MediaApp.spotify.repeatMode(after: .all) == .off)
    }
}

struct AudioTapTests {
    private func action(allowed: Bool, viewers: Int, running: Bool) -> AudioMeter.TapAction {
        AudioMeter.tapAction(allowed: allowed, viewers: viewers, running: running)
    }

    @Test func runsOnlyForAVisibleLiveViewWhileMusicPlays() {
        #expect(action(allowed: true, viewers: 1, running: false) == .start)
        #expect(action(allowed: true, viewers: 2, running: true) == .stay)
        #expect(action(allowed: false, viewers: 1, running: false) == .stay) // paused or display asleep: no tap
        #expect(action(allowed: true, viewers: 0, running: false) == .stay) // compact island only: no tap
    }

    @Test func lingersAfterThePlayerClosesButNotAfterThePause() {
        #expect(action(allowed: true, viewers: 0, running: true) == .stopLater)
        #expect(action(allowed: false, viewers: 1, running: true) == .stopNow)
        #expect(action(allowed: false, viewers: 0, running: true) == .stopNow)
    }
}

struct ProcessLookupTests {
    @Test func findsAProcessByNameAndOnlyThatName() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        defer { sleeper.terminate() }

        #expect(LockWallpaper.pids(named: "sleep").contains(sleeper.processIdentifier))
        #expect(!LockWallpaper.pids(named: "slee").contains(sleeper.processIdentifier))
        #expect(LockWallpaper.pids(named: "NoSuchProcess-\(UUID().uuidString.prefix(6))").isEmpty)
    }
}
