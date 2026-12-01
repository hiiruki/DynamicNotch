import SwiftUI

struct IslandView: View {
    let model: NotchModel
    let media: MediaController

    var body: some View {
        let expanded = model.mode == .expanded
        content
            .frame(width: model.size.width, height: model.size.height)
            .background(.black)
            .clipShape(NotchShape(topCornerRadius: expanded ? 14 : 4, bottomCornerRadius: expanded ? 24 : 13))
            .shadow(color: .black.opacity(expanded ? 0.4 : 0), radius: 10, y: 4)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: model.mode)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .idle:
            Color.clear
        case .charging:
            compact {
                Image(systemName: "bolt.fill")
            } trailing: {
                Text("\(model.chargePercent ?? 0)").monospacedDigit()
            }
            .foregroundStyle(.green)
        case .music:
            compact {
                Artwork(image: model.track?.artwork, corner: 5) // concentric: 13pt island corner − 8pt inset
            } trailing: {
                AudioBars(meter: media.meter, palette: model.track?.palette ?? [])
            }
            .foregroundStyle(.white)
        case .expanded:
            if let track = model.track {
                Player(track: track, model: model, media: media)
            }
        }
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

/// iPhone-style level bars: five frequency bands of what is actually playing,
/// each bar tinted along a gradient between the album cover's colours.
struct AudioBars: View {
    let meter: AudioMeter
    let palette: [NSColor]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let levels = meter.levels
            HStack(spacing: 1.5) {
                ForEach(0..<AudioMeter.bands, id: \.self) { i in
                    Capsule().fill(color(at: i)).frame(width: 2, height: 3 + 13 * CGFloat(levels[i]))
                }
            }
        }
        .frame(height: 16)
    }

    private func color(at index: Int) -> Color {
        guard let first = palette.first, let last = palette.last else { return .white }
        let fraction = CGFloat(index) / CGFloat(AudioMeter.bands - 1)
        return Color(nsColor: first.blended(withFraction: fraction, of: last) ?? first)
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
                AudioBars(meter: media.meter, palette: track.palette)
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
