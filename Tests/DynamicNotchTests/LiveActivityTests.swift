@testable import DynamicNotch
import Foundation
import Testing

struct PowerActivityTests {
    private func state(_ onAC: Bool, _ percent: Int) -> PowerMonitor.State { .init(onAC: onAC, percent: percent) }

    @Test func plugAndUnplug() {
        #expect(PowerMonitor.activity(from: state(false, 50), to: state(true, 50)) == .charging(percent: 50))
        #expect(PowerMonitor.activity(from: state(true, 80), to: state(false, 80)) == .unplugged(percent: 80))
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

struct CountdownTimerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func countsDownAndStopsAtZero() {
        let timer = CountdownTimer(duration: 300, startingAt: start)
        #expect(timer.remaining(at: start.addingTimeInterval(60)) == 240)
        #expect(timer.remaining(at: start.addingTimeInterval(400)) == 0)
    }

    @Test func pauseFreezesAndResumeContinues() {
        var timer = CountdownTimer(duration: 300, startingAt: start)
        timer.pause(at: start.addingTimeInterval(60))
        #expect(!timer.isRunning)
        #expect(timer.remaining(at: start.addingTimeInterval(120)) == 240)
        timer.resume(at: start.addingTimeInterval(120))
        #expect(timer.remaining(at: start.addingTimeInterval(180)) == 180)
    }

    @Test func labelsFitTheirSlots() {
        #expect(CountdownTimer.shortLabel(1500) == "25m")
        #expect(CountdownTimer.shortLabel(241) == "5m")
        #expect(CountdownTimer.shortLabel(44.2) == "45s")
        #expect(CountdownTimer.clockLabel(299) == "4:59")
        #expect(CountdownTimer.clockLabel(3723) == "1:02:03")
    }
}

struct IslandModeTests {
    private func model(playing: Bool, timer: Bool) -> NotchModel {
        let model = NotchModel()
        model.track = Track(app: .spotify, title: "Song", artist: "Artist", duration: 200, position: 0, playing: playing)
        if timer { model.timer = CountdownTimer(duration: 60, startingAt: Date()) }
        return model
    }

    @Test func musicAndTimerSplitAndSwipeSwapsThem() {
        let model = model(playing: true, timer: true)
        model.preferred = .timer
        #expect(model.mode == .split(.timer, .music))
        model.showNext()
        #expect(model.mode == .split(.music, .timer))
        model.hovering = true
        #expect(model.mode == .expanded(.music))
        model.showNext()
        #expect(model.mode == .expanded(.timer))
    }

    @Test func pausedMusicLeavesTheTimerAloneUntilHovered() {
        let model = model(playing: false, timer: true)
        #expect(model.mode == .compact(.timer))
        model.hovering = true
        #expect(model.mode == .expanded(.music)) // preferred defaults to music; a paused track still expands
    }

    @Test func alertsCoverOngoingActivitiesAndSwipeNeedsTwo() {
        let model = model(playing: true, timer: false)
        model.activity = .charging(percent: 80)
        #expect(model.mode == .activity)
        model.activity = nil
        model.showNext()
        #expect(model.mode == .compact(.music))
    }
}
