import SwiftUI

struct IslandView: View {
    let model: NotchModel
    let media: MediaController

    var body: some View {
        let mode = model.mode
        let notch = model.notchSize
        let splitting = mode.detached != nil
        ZStack(alignment: .top) {
            content(mode)
                .frame(width: splitting ? notch.width + NotchModel.splitIslandExtraWidth : model.size.width, height: model.size.height)
                .background(.black)
                .clipShape(NotchShape(topCornerRadius: mode.isExpanded ? 14 : 4, bottomCornerRadius: mode.isExpanded ? 24 : 13))
                .overlay(alignment: .bottom) { pageDots(mode) }
                .shadow(color: .black.opacity(mode.isExpanded ? 0.4 : 0), radius: 10, y: 4)
                .offset(x: splitting ? NotchModel.splitIslandShift : 0)
            bubble(mode)
                .offset(x: model.bubbleCenterX, y: (notch.height - NotchModel.bubbleDiameter) / 2)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: mode)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func content(_ mode: NotchModel.Mode) -> some View {
        switch mode {
        case .idle:
            Color.clear
        case .activity:
            if let activity = model.activity { liveActivity(activity) }
        case .compact(let ongoing):
            compactView(ongoing)
        case .split(let attached, _):
            compact { minimal(attached, detached: false) } trailing: { EmptyView() }
        case .expanded(.music):
            if let track = model.track { Player(track: track, model: model, media: media) }
        case .expanded(.timer):
            if let timer = model.timer { TimerPanel(timer: timer, topInset: model.notchSize.height) }
        }
    }

    @ViewBuilder private func compactView(_ ongoing: Ongoing) -> some View {
        switch ongoing {
        case .music:
            compact {
                Artwork(image: model.track?.thumbnail, corner: 3.5) // ≈22% of the side, like the iPhone island
            } trailing: {
                AudioBars(meter: media.meter, tint: model.track?.tint)
            }
            .foregroundStyle(.white)
        case .timer:
            if let timer = model.timer {
                compact { Image(systemName: "timer") } trailing: { TimerLabel(timer: timer) }
                    .foregroundStyle(.orange)
            }
        }
    }

    /// The detached circle a second ongoing activity gets, like the iPhone's split island.
    /// Clicking it opens that activity's app, separately from the island.
    private func bubble(_ mode: NotchModel.Mode) -> some View {
        Circle().fill(.black)
            .frame(width: NotchModel.bubbleDiameter, height: NotchModel.bubbleDiameter)
            .overlay { if let detached = mode.detached { minimal(detached, detached: true) } }
            .contentShape(Circle())
            .onTapGesture { if let detached = mode.detached { open(detached) } }
            .scaleEffect(mode.detached == nil ? 0.3 : 1)
            .opacity(mode.detached == nil ? 0 : 1)
    }

    private func open(_ ongoing: Ongoing) {
        switch ongoing {
        case .music: model.track?.app.open()
        case .timer: ClockTimerMonitor.openClock()
        }
    }

    /// An ongoing activity's small form when sharing the island: artwork (or bars in the bubble), or a countdown ring.
    @ViewBuilder private func minimal(_ ongoing: Ongoing, detached: Bool) -> some View {
        switch ongoing {
        case .music:
            if detached {
                AudioBars(meter: media.meter, tint: model.track?.tint).scaleEffect(0.7)
            } else {
                Artwork(image: model.track?.thumbnail, corner: 3.5)
            }
        case .timer:
            if let timer = model.timer { TimerRing(timer: timer, size: detached ? 12 : 14) }
        }
    }

    @ViewBuilder private func pageDots(_ mode: NotchModel.Mode) -> some View {
        if case .expanded(let current) = mode, model.available.count > 1 {
            PageDots(pages: Ongoing.allCases.filter(model.available.contains), current: current)
                .padding(.bottom, 5)
        }
    }

    @ViewBuilder private func liveActivity(_ activity: LiveActivity) -> some View {
        switch activity {
        case .charging(let percent):
            compact { Image(systemName: "bolt.fill") } trailing: { Text("\(percent)").monospacedDigit() }
                .foregroundStyle(.green)
        case .unplugged(let percent):
            compact { batteryIcon(percent) } trailing: { Text("\(percent)").monospacedDigit() }
                .foregroundStyle(.white)
        case .lowBattery(let percent):
            compact { batteryIcon(percent) } trailing: { Text("\(percent)").monospacedDigit() }
                .foregroundStyle(.red)
        case let .headphones(name, battery):
            compact { Image(systemName: headphonesSymbol(name)) } trailing: {
                if let battery { ProgressRing(fraction: Double(battery) / 100, color: battery <= 20 ? .red : .green) }
            }
            .foregroundStyle(.white)
        case .timerDone:
            compact { Image(systemName: "bell.fill").symbolEffect(.pulse) } trailing: { Image(systemName: "checkmark") }
                .foregroundStyle(.orange)
        }
    }

    /// SF Symbols ship 0/25/50/75/100% battery glyphs; resized to the 16pt slot because they're wider than tall.
    private func batteryIcon(_ percent: Int) -> some View {
        Image(systemName: "battery.\(min((percent + 12) / 25 * 25, 100))percent").resizable().scaledToFit()
    }

    private func headphonesSymbol(_ name: String) -> String {
        if name.localizedCaseInsensitiveContains("AirPods Max") { return "airpodsmax" }
        if name.localizedCaseInsensitiveContains("AirPods Pro") { return "airpodspro" }
        if name.localizedCaseInsensitiveContains("AirPods") { return "airpods" }
        return "headphones"
    }

    /// Live-activity layout: one 16pt item each side of the hardware notch, like the iPhone,
    /// inset 8pt from the island edge on every side. Wings stay 28pt because macOS packs status items close to the notch.
    private func compact<L: View, T: View>(@ViewBuilder leading: () -> L, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 0) {
            leading().frame(width: 16, height: 16)
            Spacer(minLength: 0)
            trailing().frame(height: 16)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 12) // 4pt ear + 8pt inset
    }
}

struct Artwork: View {
    let image: NSImage?
    let corner: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        shape.fill(.white.opacity(0.15))
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note").foregroundStyle(.white.opacity(0.6))
                }
            }
            .clipShape(shape)
    }
}

/// iPhone-style level bars: five frequency bands of what is actually playing, tinted from the album cover.
struct AudioBars: View {
    let meter: AudioMeter
    let tint: NSColor?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let levels = meter.levels
            HStack(spacing: 1.5) {
                ForEach(0..<AudioMeter.bands, id: \.self) { i in
                    Capsule().frame(width: 2, height: 3 + 13 * CGFloat(levels[i]))
                }
            }
            .foregroundStyle(Color(nsColor: tint ?? .white))
        }
        .frame(height: 16)
    }
}

struct Player: View {
    let track: Track
    let model: NotchModel
    let media: MediaController

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                // Like tapping the iPhone island: artwork, title and artist jump to the player app.
                Button { track.app.open() } label: {
                    HStack(spacing: 12) {
                        Artwork(image: track.artwork, corner: 10).frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            Text(track.artist).font(.system(size: 12)).foregroundStyle(.gray)
                        }
                        .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(track.app.rawValue)")
                Spacer(minLength: 0)
                AudioBars(meter: media.meter, tint: track.tint)
            }
            SeekBar(track: track, model: model, media: media)
            HStack(spacing: 36) {
                control("backward.fill", "previous track")
                control(track.playing ? "pause.fill" : "play.fill", "playpause").font(.system(size: 22))
                control("forward.fill", "next track")
            }
            .font(.system(size: 16))
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 30)
        .padding(.top, model.notchSize.height + 6)
        .padding(.bottom, 14)
    }

    private func control(_ symbol: String, _ command: String) -> some View {
        Button { media.send(command, to: track.app) } label: { Image(systemName: symbol) }
            .buttonStyle(.plain)
    }
}

/// Progress bar you can click or drag to seek, like the iPhone player.
struct SeekBar: View {
    let track: Track
    let model: NotchModel
    let media: MediaController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = model.scrubbing ?? track.elapsed(at: context.date)
            HStack(spacing: 8) {
                Text(time(elapsed))
                GeometryReader { geometry in
                    let width = max(geometry.size.width, 1)
                    Capsule().fill(.white.opacity(0.2))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: width * elapsed / max(track.duration, 1))
                        }
                        .frame(height: model.scrubbing == nil ? 4 : 6)
                        .frame(maxHeight: .infinity) // full-height hit area around the thin bar
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { model.scrubbing = position(at: $0.location.x, width: width) }
                                .onEnded {
                                    media.seek(to: position(at: $0.location.x, width: width), in: track.app)
                                    model.scrubbing = nil
                                }
                        )
                }
                .frame(height: 14)
                Text(time(track.duration))
            }
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(.gray)
        }
    }

    private func position(at x: CGFloat, width: CGFloat) -> Double {
        track.duration * Double(min(max(x / width, 0), 1))
    }

    private func time(_ seconds: Double) -> String {
        Duration.seconds(Int(seconds)).formatted(.time(pattern: .minuteSecond))
    }
}
