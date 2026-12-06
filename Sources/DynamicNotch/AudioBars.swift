import AppKit
import SwiftUI

/// iPhone-style level bars: five frequency bands of what is actually playing, tinted from the album cover.
/// Plain layers on a display link: redrawing them through SwiftUI 30 times a second kept the main thread at ~13% CPU.
struct AudioBars: NSViewRepresentable {
    let meter: AudioMeter
    let tint: NSColor?
    let playing: Bool
    /// Real levels from the audio tap; otherwise the bars bounce on their own.
    let live: Bool

    func makeNSView(context: Context) -> AudioBarsView { AudioBarsView(meter: meter) }

    func updateNSView(_ view: AudioBarsView, context: Context) {
        view.tint = tint ?? .white
        view.live = live
        view.playing = playing
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AudioBarsView, context: Context) -> CGSize? {
        CGSize(width: CGFloat(AudioMeter.bands) * 3.5 - 1.5, height: 16)
    }
}

final class AudioBarsView: NSView {
    /// Heights of the bars when they don't follow the audio: the top of the bounce, and Low Power Mode's still bars.
    private static let resting: [Float] = [0.5, 0.85, 0.6, 1, 0.45]
    /// Seconds per bounce, different per bar so they don't move in step.
    private static let paces: [CFTimeInterval] = [0.43, 0.31, 0.37, 0.27, 0.47]

    private let meter: AudioMeter
    private let bars = (0..<AudioMeter.bands).map { _ in CALayer() }
    private var link: CADisplayLink?
    /// Whether this view keeps the audio tap running.
    private var isViewer = false
    var tint = NSColor.white {
        didSet { bars.forEach { $0.backgroundColor = tint.cgColor } }
    }
    /// Paused, the bars lie flat and nothing runs.
    var playing = false {
        didSet { if playing != oldValue { follow() } }
    }
    var live = false {
        didSet { if live != oldValue { follow() } }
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
        NotificationCenter.default.addObserver(
            self, selector: #selector(powerStateChanged), name: .NSProcessInfoPowerStateDidChange, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unused") }

    override func viewDidMoveToWindow() { follow() }
    override func layout() { step() }

    @objc private func powerStateChanged() {
        DispatchQueue.main.async { [weak self] in self?.follow() } // posted on any thread
    }

    /// Live bars run a display link on the tap's levels; the others a Core Animation loop that costs the app nothing
    /// per frame. Low Power Mode keeps them still. Nothing runs while paused or off screen.
    private func follow() {
        link?.invalidate()
        link = nil
        bars.forEach { $0.removeAllAnimations() }
        let shown = playing && window != nil, lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let wantsMeter = shown && live && !lowPower
        if wantsMeter != isViewer {
            isViewer = wantsMeter
            if wantsMeter { meter.addViewer() } else { meter.removeViewer() }
        }
        step()
        guard shown, !lowPower else { return }
        if live {
            let link = displayLink(target: self, selector: #selector(step))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            bounce()
        }
    }

    private func bounce() {
        for (i, bar) in bars.enumerated() {
            let animation = CABasicAnimation(keyPath: "bounds.size.height")
            animation.fromValue = height(0.15)
            animation.toValue = height(Self.resting[i])
            animation.duration = Self.paces[i]
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            bar.add(animation, forKey: "bounce")
        }
    }

    @objc private func step() {
        let levels = isViewer ? meter.levels : playing ? Self.resting : [Float](repeating: 0, count: AudioMeter.bands)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, (bar, level)) in zip(bars, levels).enumerated() {
            let height = height(level)
            bar.frame = CGRect(x: CGFloat(i) * 3.5, y: (bounds.height - height) / 2, width: 2, height: height)
        }
        CATransaction.commit()
    }

    private func height(_ level: Float) -> CGFloat { 3 + 13 * CGFloat(level) }
}
