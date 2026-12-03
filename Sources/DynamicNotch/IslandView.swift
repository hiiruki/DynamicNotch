import SwiftUI

struct IslandView: View {
    let model: NotchModel
    let media: MediaController

    var body: some View {
        let expanded = [.expanded, .intro].contains(model.mode)
        // Opening springs out with a little overshoot, like the iPhone island; closing settles without bouncing.
        let animation: Animation = model.size.height > model.notchSize.height
            ? .spring(response: 0.42, dampingFraction: 0.74)
            : .spring(response: 0.36, dampingFraction: 0.92)
        content
            .id(model.mode) // a new mode swaps the content through the transition below
            .transition(.island)
            .frame(width: model.size.width, height: model.size.height)
            .background(.black)
            .clipShape(NotchShape(topCornerRadius: expanded ? 14 : 4, bottomCornerRadius: expanded ? 24 : 13))
            .shadow(color: .black.opacity(expanded ? 0.4 : 0), radius: 10, y: 4)
            .animation(animation, value: model.mode)
            .animation(animation, value: model.size) // banners resize within the same mode
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .idle:
            Color.clear
        case .activity:
            if let activity = model.activity { liveActivity(activity) }
        case .music:
            compact {
                Artwork(image: model.track?.thumbnail, corner: 3.5) // ≈22% of the side, like the iPhone island
            } trailing: {
                AudioBars(meter: media.meter, tint: model.track?.tint, playing: model.track?.playing == true)
            }
            .foregroundStyle(.white)
        case .intro:
            if let subtitle = model.intro { IntroView(subtitle: subtitle, model: model) }
        case .expanded:
            if let track = model.track {
                Player(track: track, model: model, media: media)
                    .padding(.horizontal, 30)
                    .padding(.top, model.notchSize.height + 6)
                    .padding(.bottom, 14)
            }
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
            compact { Image(systemName: audioDeviceSymbol(name: name)) } trailing: { BatteryRing(percent: battery) }
            .foregroundStyle(.white)
        case let .outputDevice(name, symbol):
            // Below the notch: the hardware notch hides the middle of the menu bar row.
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(name).lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.top, model.notchSize.height)
        }
    }

    /// Resized to the 16pt slot because battery glyphs are wider than tall.
    private func batteryIcon(_ percent: Int) -> some View {
        Image(systemName: batterySymbol(percent)).resizable().scaledToFit()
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

private struct Blur: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View { content.blur(radius: radius) }
}

private extension AnyTransition {
    static let blur = AnyTransition.modifier(active: Blur(radius: 6), identity: Blur(radius: 0))

    /// Old content fades out first (0.1 s), then the new content blurs and fades in while the island settles,
    /// so the two never show on top of each other.
    static let island = AnyTransition.asymmetric(
        insertion: blur.combined(with: .opacity).combined(with: .scale(scale: 0.94, anchor: .top))
            .animation(.easeOut(duration: 0.28).delay(0.12)),
        removal: blur.combined(with: .opacity).animation(.easeIn(duration: 0.1))
    )
}

/// SF Symbols ship 0/25/50/75/100% battery glyphs.
func batterySymbol(_ percent: Int) -> String {
    "battery.\(min((percent + 12) / 25 * 25, 100))percent"
}

/// Battery level as a ring, like the iPhone's AirPods live activity.
struct BatteryRing: View {
    let percent: Int

    var body: some View {
        Circle().stroke(.white.opacity(0.25), lineWidth: 2)
            .overlay {
                Circle().trim(from: 0, to: CGFloat(percent) / 100)
                    .stroke(percent <= 20 ? Color.red : Color.green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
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
/// Plain layers on a display link: redrawing them through SwiftUI 30 times a second kept the main thread at ~13% CPU.
struct AudioBars: NSViewRepresentable {
    let meter: AudioMeter
    let tint: NSColor?
    let playing: Bool

    func makeNSView(context: Context) -> AudioBarsView { AudioBarsView(meter: meter) }

    func updateNSView(_ view: AudioBarsView, context: Context) {
        view.tint = tint ?? .white
        view.playing = playing
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AudioBarsView, context: Context) -> CGSize? {
        CGSize(width: CGFloat(AudioMeter.bands) * 3.5 - 1.5, height: 16)
    }
}

final class AudioBarsView: NSView {
    private let meter: AudioMeter
    private let bars = (0..<AudioMeter.bands).map { _ in CALayer() }
    private var link: CADisplayLink?
    var tint = NSColor.white {
        didSet { bars.forEach { $0.backgroundColor = tint.cgColor } }
    }
    /// Paused, the bars lie flat and the display link stops: the meter is off then anyway.
    var playing = false {
        didSet { if playing != oldValue { follow() } }
    }

    init(meter: AudioMeter) {
        self.meter = meter
        super.init(frame: .zero)
        wantsLayer = true
        for bar in bars {
            bar.cornerRadius = 1
            bar.backgroundColor = tint.cgColor
            layer?.addSublayer(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unused") }

    override func viewDidMoveToWindow() { follow() }
    override func layout() { step() }

    /// Runs the display link only while playing and on screen.
    private func follow() {
        link?.invalidate()
        link = nil
        step()
        guard playing, window != nil else { return }
        let link = displayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step() {
        let levels = playing ? meter.levels : [Float](repeating: 0, count: AudioMeter.bands)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, (bar, level)) in zip(bars, levels).enumerated() {
            let height = 3 + 13 * CGFloat(level)
            bar.frame = CGRect(x: CGFloat(i) * 3.5, y: (bounds.height - height) / 2, width: 2, height: height)
        }
        CATransaction.commit()
    }
}

struct Player: View {
    let track: Track
    let model: NotchModel
    let media: MediaController
    /// Off on the lock screen when the album art is already shown large.
    var showsArtwork = true

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                // Like tapping the iPhone island: artwork, title and artist jump to the player app.
                Button { track.app.open() } label: {
                    HStack(spacing: 12) {
                        if showsArtwork { Artwork(image: track.artwork, corner: 10).frame(width: 52, height: 52) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            // Like Spotify, the explicit mark leads the artist line.
                            HStack(spacing: 5) {
                                if track.explicit { ExplicitBadge() }
                                Text(track.artist).font(.system(size: 12)).foregroundStyle(.gray)
                            }
                        }
                        .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(track.app.rawValue)")
                Spacer(minLength: 0)
                AudioBars(meter: media.meter, tint: track.tint, playing: track.playing)
            }
            SeekBar(track: track, model: model, media: media)
            HStack(spacing: 0) {
                mode("shuffle", "Shuffle", isOn: track.shuffling, toggle: media.toggleShuffle)
                Spacer(minLength: 0)
                HStack(spacing: 36) {
                    control("backward.fill", "previous track")
                    control(track.playing ? "pause.fill" : "play.fill", "playpause").font(.system(size: 22))
                    control("forward.fill", "next track")
                }
                Spacer(minLength: 0)
                mode(
                    track.repeatMode == .one ? "repeat.1" : "repeat", "Repeat", isOn: track.repeatMode != .off,
                    value: track.repeatMode == .one ? "One song" : nil, toggle: media.toggleRepeat
                )
            }
            .font(.system(size: 16))
            .foregroundStyle(.white)
        }
    }

    private func control(_ symbol: String, _ command: String) -> some View {
        Button { media.send(command, to: track.app) } label: { Image(systemName: symbol) }
            .buttonStyle(.plain)
    }

    /// Shuffle or repeat; MediaController shows the new state right away, as the players apply it a moment later.
    private func mode(_ symbol: String, _ name: String, isOn: Bool, value: String? = nil, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            // A plain button only takes clicks on the glyph's own pixels, too small a target at this size.
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isOn ? 1 : 0.4)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? (isOn ? "On" : "Off"))
    }
}

/// Spotify's explicit-content mark: a black "E" on a light-grey rounded square.
struct ExplicitBadge: View {
    var body: some View {
        Text("E")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 13, height: 13)
            .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
            .fixedSize()
            .help("Explicit")
            .accessibilityLabel("Explicit")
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
