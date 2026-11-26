import SwiftUI
import AppKit

/// Audio bars. Real spectrum when the tap delivers sound; otherwise (no permission yet) a calm animation,
/// paused when the media is paused. Bars are tinted with the artwork's average color.
struct Visualizer: View {
    @ObservedObject var spectrum = AudioSpectrum.shared
    let count: Int
    let playing: Bool
    var tint: Color = .white
    var spacing: CGFloat = 2

    var body: some View {
        if spectrum.live || !playing {
            bars(levels(from: spectrum.bands))
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: Motion.reduced)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                bars((0..<count).map { i in Float(0.35 + 0.3 * sin(t * (3.1 + Double(i) * 0.9) + Double(i) * 1.7)) })
            }
        }
    }

    /// Resamples the 24 bands to `count` bars (average of each group), dropping the very top end.
    private func levels(from bands: [Float]) -> [Float] {
        guard playing else { return [Float](repeating: 0, count: count) }
        let usable = Array(bands.prefix(Int(Double(bands.count) * 0.85)))
        return (0..<count).map { i in
            let a = i * usable.count / count, b = max(a + 1, (i + 1) * usable.count / count)
            return usable[a..<b].reduce(0, +) / Float(b - a)
        }
    }

    private func bars(_ values: [Float]) -> some View {
        GeometryReader { geo in
            let width = max(1.5, (geo.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(tint)
                        .frame(width: width, height: max(width, geo.size.height * CGFloat(i < values.count ? values[i] : 0)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Artwork, or the player's app icon when the source gives no artwork (often the case for browsers).
struct Artwork: View {
    let info: NowPlayingInfo
    let size: CGFloat
    var body: some View {
        Group {
            if let art = info.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else if let icon = AppIcons.icon(info.app) {
                Image(nsImage: icon).resizable().padding(size * 0.12)
                    .background(.white.opacity(0.08))
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.45)).foregroundStyle(.white.opacity(0.7))
                    .frame(width: size, height: size).background(.white.opacity(0.1))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

/// Folded island while media plays: artwork on the left of the notch, audio bars on the right.
struct MediaWings: View {
    let info: NowPlayingInfo
    let height: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            Artwork(info: info, size: 20).frame(width: IslandModel.wing)
            Spacer(minLength: 0)
            Visualizer(count: 4, playing: info.playing, tint: MediaTint.color(for: info), spacing: 2)
                .frame(width: 16, height: 13)
                .frame(width: IslandModel.wing)
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(info.title), \(info.artist)")
    }
}

/// Now playing card in the open island: artwork, title, artist, progress, controls and spectrum.
struct NowPlayingCard: View {
    let info: NowPlayingInfo
    let service: NowPlayingService

    var body: some View {
        HStack(spacing: 12) {
            Button { service.openPlayer() } label: {
                Artwork(info: info, size: 56)
                    .overlay(alignment: .bottomTrailing) {
                        if info.artwork != nil, let icon = AppIcons.icon(info.app) {
                            Image(nsImage: icon).resizable().frame(width: 18, height: 18).offset(x: 5, y: 5)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(L("Open the player"))
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(info.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text([info.artist, info.album].filter { !$0.isEmpty }.joined(separator: " — "))
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Visualizer(count: 12, playing: info.playing, tint: MediaTint.color(for: info), spacing: 2)
                        .frame(width: 54, height: 22)
                }
                ProgressLine(info: info)
                HStack(spacing: 22) {
                    control("backward.fill", L("Previous")) { service.send(.previous) }
                    control(info.playing ? "pause.fill" : "play.fill", info.playing ? L("Pause") : L("Play"), big: true) { service.send(.toggle) }
                    control("forward.fill", L("Next")) { service.send(.next) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
    }

    private func control(_ symbol: String, _ help: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: big ? 17 : 13, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 20)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Progress bar with elapsed and remaining time, redrawn once per second only while playing.
struct ProgressLine: View {
    let info: NowPlayingInfo
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = info.elapsed(at: info.playing ? context.date : info.receivedAt)
            HStack(spacing: 6) {
                Text(Self.clock(elapsed)).frame(width: 34, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white.opacity(0.85))
                            .frame(width: info.duration > 0 ? geo.size.width * CGFloat(elapsed / info.duration) : 0)
                    }
                }
                .frame(height: 4)
                Text(info.duration > 0 ? "-" + Self.clock(info.duration - elapsed) : "").frame(width: 38, alignment: .leading)
            }
            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    static func clock(_ s: Double) -> String {
        let t = Int(max(s, 0).rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Average color of the artwork (or of the app icon), brightened so the bars stay visible on black.
@MainActor enum MediaTint {
    private static var cache: [String: Color] = [:]

    static func color(for info: NowPlayingInfo) -> Color {
        let key = info.artwork != nil ? "art:" + info.title : "app:" + info.app
        if let c = cache[key] { return c }
        guard let image = info.artwork ?? AppIcons.icon(info.app),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
            .getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let color = Color(nsColor: NSColor(hue: h, saturation: min(s * 1.2, 0.85), brightness: max(b, 0.85), alpha: 1))
        cache[key] = color
        return color
    }
}
