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
        let timer = CountdownTimer(duration: 300, endsAt: start.addingTimeInterval(300))
        #expect(timer.remaining(at: start.addingTimeInterval(60)) == 240)
        #expect(timer.remaining(at: start.addingTimeInterval(400)) == 0)
    }

    @Test func labelsRoundDownLikeClock() {
        #expect(CountdownTimer.shortLabel(1500) == "25m")
        #expect(CountdownTimer.shortLabel(299) == "4m")
        #expect(CountdownTimer.shortLabel(44.8) == "44s")
        #expect(CountdownTimer.clockLabel(110.6) == "1:50") // Clock showed 1:50 while paused at this point
        #expect(CountdownTimer.clockLabel(299.9) == "4:59")
        #expect(CountdownTimer.clockLabel(3723.5) == "1:02:03")
    }

    @Test func ticksLandJustAfterEachDisplayedSecondChanges() throws {
        let timer = CountdownTimer(duration: 120, endsAt: Date().addingTimeInterval(45.3))
        let start = timer.tickStart
        #expect(start <= Date())
        // Every tick is a whole number of seconds after `start`, so each sits 50 ms past a second boundary.
        let secondsLeftAtTicks = try #require(timer.endsAt).timeIntervalSince(start)
        #expect(abs((secondsLeftAtTicks + 0.05).rounded() - (secondsLeftAtTicks + 0.05)) < 0.001)
    }
}

/// Records shaped like the ones mobiletimerd wrote while a 2-minute Clock timer was started, paused, resumed, cancelled.
struct ClockTimerTests {
    private let fire = Date(timeIntervalSinceReferenceDate: 1_000)

    private func record(state: Int, duration: Double, fireTime: [String: Any]) -> [String: Any] {
        ["$MTTimer": ["MTTimerState": state, "MTTimerDuration": duration, "MTTimerFireTime": fireTime, "MTTimerID": UUID().uuidString]]
    }

    private func running(_ date: Date) -> [String: Any] { ["$MTTimerDate": ["MTTimerTimeDate": date]] }
    private func paused(_ left: Double) -> [String: Any] { ["$MTTimerTimeInterval": ["MTTimerTimeInterval": left]] }

    /// Read as of a minute before `fire`, so the fixed dates count as upcoming.
    private func activeTimer(_ records: [[String: Any]]) throws -> CountdownTimer? {
        try ClockTimerMonitor.activeTimer(in: preference(records), now: fire.addingTimeInterval(-60))
    }

    /// The `MTTimers` value, round-tripped through a plist so it holds the same Foundation types cfprefsd hands out.
    private func preference(_ records: [[String: Any]]) throws -> Any {
        let data = try PropertyListSerialization.data(fromPropertyList: ["MTTimers": records], format: .binary, options: 0)
        return try PropertyListSerialization.propertyList(from: data, format: nil)
    }

    @Test func stoppedAndRecentTimersAreIgnored() throws {
        #expect(try activeTimer([record(state: 1, duration: 900, fireTime: paused(900))]) == nil)
        #expect(ClockTimerMonitor.activeTimer(in: nil) == nil)
        #expect(ClockTimerMonitor.activeTimer(in: "unexpected") == nil)
    }

    @Test func runningTimerIsMirrored() throws {
        let timer = try activeTimer([record(state: 1, duration: 900, fireTime: paused(900)),
                                     record(state: 3, duration: 120, fireTime: running(fire))])
        #expect(timer == CountdownTimer(duration: 120, endsAt: fire))
    }

    @Test func pausedTimerKeepsItsTimeLeft() throws {
        let timer = try #require(try activeTimer([record(state: 2, duration: 120, fireTime: paused(111.97))]))
        #expect(!timer.isRunning)
        #expect(timer.remaining(at: .distantFuture) == 111.97)
    }

    @Test func theRunningTimerThatRingsFirstWins() throws {
        let timer = try activeTimer([record(state: 2, duration: 600, fireTime: paused(30)),
                                     record(state: 3, duration: 600, fireTime: running(fire.addingTimeInterval(300))),
                                     record(state: 3, duration: 120, fireTime: running(fire))])
        #expect(timer?.endsAt == fire)
    }

    @Test func aRunningTimerWhoseTimeIsUpIsOver() throws {
        // Clock keeps it "running" until the alarm is dismissed and doesn't touch it when it rings.
        let value = try preference([record(state: 3, duration: 60, fireTime: running(fire))])
        #expect(ClockTimerMonitor.activeTimer(in: value, now: fire.addingTimeInterval(-1)) != nil)
        #expect(ClockTimerMonitor.activeTimer(in: value, now: fire) == nil)
    }
}

struct IslandModeTests {
    private func model(playing: Bool, timer: Bool) -> NotchModel {
        let model = NotchModel()
        model.track = Track(app: .spotify, title: "Song", artist: "Artist", duration: 200, position: 0, playing: playing)
        if timer { model.timer = CountdownTimer(duration: 60, endsAt: Date().addingTimeInterval(60)) }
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
