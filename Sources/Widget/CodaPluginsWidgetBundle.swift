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
                        CircleArtwork(base64: context.state.artworkBase64, size: 48)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    CodaOpenLink(url: codaOpenURL) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.state.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(context.state.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CodaOpenLink(url: codaOpenURL) {
                        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                            .font(.body)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        CodaOpenLink(url: codaOpenURL) {
                            PlaybackProgress(state: context.state)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        TransportControls(state: context.state, spacing: 32, symbolSize: 20)
                    }
                }
            } compactLeading: {
                CircleArtwork(base64: context.state.artworkBase64, size: 20)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
            } minimal: {
                CircleArtwork(base64: context.state.artworkBase64, size: 16)
            }
            .widgetURL(codaOpenURL)
        }
    }
}

/// 灵动岛展开态里的跳转入口：iOS 17 起实时活动里的 Link 才可点，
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

/// 圆形封面：有图就用图，没图退回音符，永远和容器保持同样的上下左边距。
struct CircleArtwork: View {
    let base64: String?
    let size: CGFloat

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
        .clipShape(Circle())
        .contentShape(Circle())
    }
}

/// 进度条：播放中交给系统自己走（不在宿主里每秒 update，省电也不被限流），
/// 暂停时按上次的播放位置画一条静态的。
struct PlaybackProgress: View {
    let state: CodaPluginsActivityAttributesV2.ContentState

    var body: some View {
        if state.duration > 0.5 {
            let start = state.timestamp.addingTimeInterval(-state.elapsed)
            let end = start.addingTimeInterval(state.duration)
            Group {
                if state.isPlaying {
                    ProgressView(timerInterval: start...end, countsDown: false)
                } else {
                    ProgressView(value: min(max(state.elapsed, 0), state.duration),
                                 total: state.duration)
                }
            }
            .progressViewStyle(.linear)
            .tint(.primary)
        }
    }
}

/// 上一首 / 播放暂停 / 下一首。iOS 17 起实时活动里的按钮才能直接调 App Intent。
struct TransportControls: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var spacing: CGFloat = 36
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
                        .font(.system(size: symbolSize + 4, weight: .medium))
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
        VStack(spacing: 12) {
            // 锁屏卡片的 .widgetURL 在真机上没反应，这里把封面、歌名、波形整块包成显式 Link，
            // 点这块区域直接打开 Coda。底部三个切歌按钮在 Link 外面，照旧走 App Intent。
            CodaOpenLink(url: codaOpenURL) {
                HStack(spacing: 12) {
                    CircleArtwork(base64: state.artworkBase64, size: 56)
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
                    Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                        .font(.body)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            CodaOpenLink(url: codaOpenURL) {
                PlaybackProgress(state: state)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            TransportControls(state: state)
        }
        .padding(16)
    }
}
