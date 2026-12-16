import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

private let codaOpenURL = URL(string: "coda-plugins-x://open")!
private let codaAirPlayURL = URL(string: "coda-plugins-x://airplay")!

@main
struct CodaPluginsWidgetBundle: WidgetBundle {
    var body: some Widget {
        CodaPluginsLiveActivityWidget()
    }
}

struct CodaPluginsLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self) { context in
            LockScreenCard(state: context.state)
                .widgetURL(codaOpenURL)
                .activityBackgroundTint(Color.white.opacity(0.10))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CodaOpenLink(url: codaOpenURL) {
                        ArtworkBox(base64: context.state.artworkBase64, size: 52)
                    }
                    .padding(.leading, 8)
                    .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    CodaOpenLink(url: codaOpenURL) {
                        VStack(alignment: .leading, spacing: 2) {
                            LyricTitleText(state: context.state,
                                           font: .system(size: 17, weight: .semibold))
                            Text(context.state.subtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CodaOpenLink(url: codaOpenURL) {
                        EqualizerBars(playing: context.state.isPlaying,
                                      phase: context.state.wavePhase,
                                      height: 20)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        CodaOpenLink(url: codaOpenURL) {
                            ProgressRow(state: context.state)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        TransportControls(state: context.state, spacing: 26, symbolSize: 21)
                    }
                    .padding(.bottom, 2)
                }
            } compactLeading: {
                ArtworkBox(base64: context.state.artworkBase64, size: 26, circle: true)
                    .widgetURL(codaOpenURL)
            } compactTrailing: {
                EqualizerBars(playing: context.state.isPlaying,
                              phase: context.state.wavePhase,
                              height: 16)
                    .widgetURL(codaOpenURL)
            } minimal: {
                ArtworkBox(base64: context.state.artworkBase64, size: 22, circle: true)
                    .widgetURL(codaOpenURL)
            }
            .widgetURL(codaOpenURL)
        }
    }
}

struct CodaOpenLink<Content: View>: View {
    let url: URL
    let content: () -> Content

    init(url: URL, @ViewBuilder content: @escaping () -> Content) {
        self.url = url
        self.content = content
    }

    var body: some View {
        Link(destination: url) {
            content()
        }
        .buttonStyle(.plain)
    }
}

struct LyricTitleText: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var font: Font = .headline

    var body: some View {
        Text(state.title)
            .font(font)
            .lineLimit(1)
    }
}

struct ArtworkBox: View {
    let base64: String?
    let size: CGFloat
    var circle: Bool = false

    private var cornerRadius: CGFloat { max(4, size * 0.22) }

    private var shape: AnyShape {
        if circle {
            return AnyShape(Circle())
        }
        return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    var body: some View {
        Group {
            if let base64,
               let data = Data(base64Encoded: base64),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.primary.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .contentShape(shape)
    }
}

struct EqualizerBars: View {
    let playing: Bool
    let phase: Int
    var height: CGFloat = 20

    private static let patterns: [[CGFloat]] = [
        [0.35, 0.90, 0.55, 1.00, 0.45],
        [0.80, 0.45, 0.95, 0.50, 0.70],
        [0.55, 1.00, 0.40, 0.75, 0.60],
        [1.00, 0.60, 0.85, 0.35, 0.90],
        [0.45, 0.70, 1.00, 0.55, 0.40],
        [0.90, 0.40, 0.65, 0.95, 0.50],
        [0.60, 0.85, 0.45, 0.70, 1.00],
        [0.75, 0.50, 1.00, 0.60, 0.35],
    ]

    var body: some View {
        Group {
            if playing {
                let ratios = Self.patterns[abs(phase) % Self.patterns.count]
                let barWidth = max(2, height * 0.16)
                HStack(alignment: .center, spacing: max(1.5, barWidth * 0.85)) {
                    ForEach(0..<ratios.count, id: \.self) { index in
                        Capsule(style: .continuous)
                            .fill(Color.primary)
                            .frame(width: barWidth, height: max(3, height * ratios[index]))
                    }
                }
            } else {
                HStack(spacing: max(2, height * 0.12)) {
                    ForEach(0..<6, id: \.self) { _ in
                        Circle()
                            .fill(Color.primary.opacity(0.38))
                            .frame(width: max(2, height * 0.15), height: max(2, height * 0.15))
                    }
                }
                .frame(height: height)
            }
        }
        .frame(height: height)
    }
}

struct ProgressRow: View {
    let state: CodaPluginsActivityAttributesV2.ContentState

    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var startDate: Date {
        state.timestamp.addingTimeInterval(-max(0, state.elapsed))
    }

    private var endDate: Date {
        startDate.addingTimeInterval(max(0, state.duration))
    }

    var body: some View {
        if state.duration > 0.5 {
            if state.isPlaying, endDate > startDate {
                let interval = startDate...endDate
                HStack(spacing: 10) {
                    Text(timerInterval: interval, pauseTime: nil, countsDown: false, showsHours: false)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(minWidth: 32, alignment: .leading)

                    ProgressView(timerInterval: interval, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.linear)
                    .tint(.primary)
                    .frame(maxWidth: .infinity)

                    HStack(spacing: 0) {
                        Text("-")
                        Text(timerInterval: interval, pauseTime: nil, countsDown: true, showsHours: false)
                    }
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(minWidth: 40, alignment: .trailing)
                }
                .frame(maxWidth: .infinity)
            } else {
                let now = min(max(state.elapsed, 0), state.duration)
                let remaining = max(0, state.duration - now)
                let fraction = state.duration > 0 ? now / state.duration : 0
                HStack(spacing: 10) {
                    Text(Self.format(now))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(minWidth: 32, alignment: .leading)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.28))
                            Capsule(style: .continuous)
                                .fill(Color.primary)
                                .frame(width: max(0, geo.size.width * min(max(fraction, 0), 1)))
                        }
                    }
                    .frame(height: 4)
                    .frame(maxWidth: .infinity)

                    Text("-" + Self.format(remaining))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(minWidth: 40, alignment: .trailing)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct TransportControls: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var spacing: CGFloat = 26
    var symbolSize: CGFloat = 21

    private var loved: Bool { state.isLoved ?? false }

    var body: some View {
        if #available(iOS 17.0, *) {
            HStack(spacing: spacing) {
                Button(intent: CodaLiveFavoriteIntent()) {
                    Image(systemName: loved ? "star.fill" : "star")
                        .font(.system(size: symbolSize - 1, weight: .medium))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                Button(intent: CodaLivePreviousIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: symbolSize, weight: .medium))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                Button(intent: CodaLiveTogglePlayIntent()) {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: symbolSize + 2, weight: .medium))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                Button(intent: CodaLiveNextIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: symbolSize, weight: .medium))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                Link(destination: codaAirPlayURL) {
                    Image(systemName: "airplayaudio")
                        .font(.system(size: symbolSize, weight: .medium))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .tint(.primary)
        }
    }
}

private struct LockScreenCard: View {
    let state: CodaPluginsActivityAttributesV2.ContentState

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ArtworkBox(base64: state.artworkBase64, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    LyricTitleText(state: state, font: .headline)
                    Text(state.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                EqualizerBars(playing: state.isPlaying,
                              phase: state.wavePhase,
                              height: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            ProgressRow(state: state)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            TransportControls(state: state, spacing: 30, symbolSize: 22)
        }
        .padding(16)
    }
}
