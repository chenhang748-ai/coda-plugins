import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

// 深链用本插件合集专用的 scheme（coda-plugins-x），而不用 coda / coda-plugins。
// 机器上同时装着别的 Coda 副本（v1.5、beta 版、签名改过 Bundle ID 的包、之前的 v4）
// 时，它们也注册了 coda 或 coda-plugins，点实时活动会被 LaunchServices 判给其中某一个，
// 结果就跳到别的 App。coda-plugins-x 只有这一版包装了，解析必然是这里。
private let codaOpenURL = URL(string: "coda-plugins-x://open")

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
                    // 展开态里 .widgetURL 不一定被系统采用（点空白只收起），
                    // 所以封面和歌曲信息各包一层显式 Link，点它们直接回 Coda。
                    CodaOpenLink(url: codaOpenURL) {
                        ArtworkBox(base64: context.state.artworkBase64, size: 56)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    CodaOpenLink(url: codaOpenURL) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.state.title)
                                .font(.system(size: 17, weight: .semibold))
                                .lineLimit(1)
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
                    VStack(spacing: 10) {
                        CodaOpenLink(url: codaOpenURL) {
                            ProgressRow(state: context.state)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        TransportControls(state: context.state, spacing: 40, symbolSize: 22)
                    }
                }
            } compactLeading: {
                ArtworkBox(base64: context.state.artworkBase64, size: 24, circle: true)
            } compactTrailing: {
                EqualizerBars(playing: context.state.isPlaying,
                              phase: context.state.wavePhase,
                              height: 16)
            } minimal: {
                ArtworkBox(base64: context.state.artworkBase64, size: 20, circle: true)
            }
            .widgetURL(codaOpenURL)
        }
    }
}

/// 灵动岛展开态 / 锁屏卡片里的跳转入口：iOS 17 起实时活动里的 Link 才可点，
/// 旧系统直接渲染原内容（点击走系统默认行为）。没给 URL 时也只渲染原内容。
struct CodaOpenLink<Content: View>: View {
    let url: URL?
    let content: () -> Content

    init(url: URL?, @ViewBuilder content: @escaping () -> Content) {
        self.url = url
        self.content = content
    }

    var body: some View {
        if #available(iOS 17.0, *), let url {
            Link(destination: url, label: content)
                .buttonStyle(.plain)
        } else {
            content()
        }
    }
}

/// 封面：展开态 / 锁屏是圆角方形（原版样式），灵动岛紧凑态和最小态裁成正圆。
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

/// 右侧声纹柱：播放时按宿主推送的 phase 每秒换一组柱高，看起来跟着音乐跳；
/// 暂停时显示暂停图标（和原版卡片一致）。
struct EqualizerBars: View {
    let playing: Bool
    let phase: Int
    var height: CGFloat = 20

    // 8 组高低错落的柱高，随宿主每秒推送的相位轮换，看起来像随音乐节奏起伏。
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
                .animation(.easeInOut(duration: 0.35), value: phase)
            } else {
                Image(systemName: "pause.fill")
                    .font(.system(size: height * 0.62, weight: .semibold))
            }
        }
        .frame(height: height)
    }
}

/// 进度行：左边已播放、中间进度条、右边剩余，和原版卡片一致；
/// 播放中用 Text(timerInterval:) + ProgressView(timerInterval:) 交给系统自己走，不振手。
struct ProgressRow: View {
    let state: CodaPluginsActivityAttributesV2.ContentState

    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var body: some View {
        if state.duration > 0.5 {
            let start = state.timestamp.addingTimeInterval(-state.elapsed)
            let end = start.addingTimeInterval(state.duration)
            let remaining = max(0, state.duration - state.elapsed)
            HStack(spacing: 8) {
                Group {
                    if state.isPlaying {
                        Text(timerInterval: start...end, countsDown: false)
                    } else {
                        Text(Self.format(state.elapsed))
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(minWidth: 30, alignment: .leading)

                Group {
                    if state.isPlaying {
                        // 必须给空 label，否则系统会在进度条下面再画一遍时间（和左边重复）。
                        ProgressView(timerInterval: start...end, countsDown: false) {
                            EmptyView()
                        }
                    } else {
                        ProgressView(value: min(max(state.elapsed, 0), state.duration),
                                     total: state.duration)
                            .labelsHidden()
                    }
                }
                .progressViewStyle(.linear)
                .tint(.primary)

                Group {
                    if state.isPlaying {
                        HStack(spacing: 0) {
                            Text("-")
                            Text(timerInterval: start...end, countsDown: true)
                        }
                    } else {
                        Text("-" + Self.format(remaining))
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(minWidth: 34, alignment: .trailing)
            }
        }
    }
}

/// 上一首 / 播放暂停 / 下一首。iOS 17 起实时活动里的按钮才能直接调 App Intent。
struct TransportControls: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var spacing: CGFloat = 40
    var symbolSize: CGFloat = 22

    var body: some View {
        if #available(iOS 17.0, *) {
            HStack(spacing: spacing) {
                Button(intent: CodaLivePreviousIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: symbolSize, weight: .medium))
                        .frame(width: 44, height: 40)
                        .contentShape(Rectangle())
                }
                Button(intent: CodaLiveTogglePlayIntent()) {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: symbolSize + 2, weight: .medium))
                        .frame(width: 44, height: 40)
                        .contentShape(Rectangle())
                }
                Button(intent: CodaLiveNextIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: symbolSize, weight: .medium))
                        .frame(width: 44, height: 40)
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
            // 锁屏卡片的 .widgetURL 在真机上没反应，这里把封面、歌名、波形整块包成显式 Link，
            // 点这块区域直接打开 Coda。底部三个切歌按钮在 Link 外面，照旧走 App Intent。
            CodaOpenLink(url: codaOpenURL) {
                HStack(spacing: 12) {
                    ArtworkBox(base64: state.artworkBase64, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.title)
                            .font(.headline)
                            .lineLimit(1)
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
            }
            CodaOpenLink(url: codaOpenURL) {
                ProgressRow(state: state)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            TransportControls(state: state, spacing: 40, symbolSize: 22)
        }
        .padding(16)
    }
}
