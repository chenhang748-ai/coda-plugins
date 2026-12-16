import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

// 深链用本插件合集专用的 scheme（coda-plugins-x），而不用 coda / coda-plugins。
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
                // 缩小到系统胶囊安全高度内，避免 34pt 圆形封面上下被灵动岛裁掉。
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
            // 锁屏、紧凑态与最小态都直接挂 widgetURL，点击时由系统按 coda-plugins-x://open
            // 交给当前宿主 App；展开态的非按钮区域用 SwiftUI Link（见上方）。
            .widgetURL(codaOpenURL)
        }
    }
}

/// 灵动岛展开态里打开 Coda 的入口。
/// 打开 App 必须走 SwiftUI 的 Link / widgetURL（系统按深链拉起宿主），
/// 不能用 Button(intent:)：LiveActivityIntent 按钮只负责执行动作，openAppWhenRun
/// 在锁屏/灵动岛上不会可靠地把 App 拉到前台，点击会表现为没反应。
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

/// 卡片本地歌词标题：宿主每次下发一小段歌词时间轴，这里按本地时间逐句切换。
struct LyricTitleText: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var font: Font = .headline

    private func displayedTitle(at date: Date) -> String {
        guard let times = state.lyricTimes, let texts = state.lyricTexts,
              !times.isEmpty, times.count == texts.count else { return state.title }
        var elapsed = state.elapsed
        if state.isPlaying {
            elapsed += max(0, date.timeIntervalSince(state.timestamp))
        }
        guard elapsed + 0.15 >= times[0] else { return state.title }
        var index = 0
        for i in 0..<times.count {
            if times[i] <= elapsed + 0.15 { index = i } else { break }
        }
        return texts[index]
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(displayedTitle(at: context.date))
                .font(font)
                .lineLimit(1)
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

/// 右侧声纹柱：用系统时间驱动的 ProgressView 进度换算成正弦柱高，
/// 锁屏/灵动岛由系统持续刷新，不依赖宿主推送，也不会被后台挂起停住；
/// 暂停时显示原版同款的一排小圆点。
struct WaveBarProgressStyle: ProgressViewStyle {
    let barHeight: CGFloat
    let index: Int
    let phase: Int

    func makeBody(configuration: Configuration) -> some View {
        let fraction = max(0, min(1, configuration.fractionCompleted ?? 0))
        let cycles = [2100.0, 2800.0, 2400.0, 3200.0, 2600.0][index % 5]
        let angle = fraction * cycles * 2 * Double.pi
            + Double(phase % 16) * 0.7 + Double(index) * 1.15
        let level = 0.22 + 0.78 * (0.5 + 0.5 * sin(angle))
        return GeometryReader { geo in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Capsule(style: .continuous)
                    .fill(Color.primary)
                    .frame(width: max(2, geo.size.width),
                           height: max(3, barHeight * CGFloat(level)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

struct EqualizerBars: View {
    let playing: Bool
    let phase: Int
    var height: CGFloat = 20

    var body: some View {
        Group {
            if playing {
                let barWidth = max(2, height * 0.16)
                let spacing = max(1.5, barWidth * 0.85)
                let now = Date()
                let window = now...now.addingTimeInterval(28_800)
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(0..<5, id: \.self) { index in
                        ProgressView(timerInterval: window, countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .progressViewStyle(WaveBarProgressStyle(barHeight: height,
                                                                index: index,
                                                                phase: phase))
                        .frame(width: barWidth, height: height)
                    }
                }
            } else {
                // 暂停态参考原版卡片：不显示暂停双竖线，显示一排小圆点。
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

/// 进度行：左边已播放、中间细胶囊进度条、右边负剩余，和原版一样一行排开；
/// 进度条和数字都由扩展本地按时间推算（每秒刷新），不依赖宿主推送，暂停时自然冻结。
struct ProgressRow: View {
    let state: CodaPluginsActivityAttributesV2.ContentState

    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func elapsed(at date: Date) -> Double {
        guard state.duration > 0 else { return 0 }
        var value = state.elapsed
        if state.isPlaying {
            value += max(0, date.timeIntervalSince(state.timestamp))
        }
        return min(max(value, 0), state.duration)
    }

    var body: some View {
        if state.duration > 0.5 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let now = elapsed(at: context.date)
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

/// 收藏 / 上一首 / 播放暂停 / 下一首 / 隔空播放，五个按钮和原版卡片一致。
/// 播放控制走 MediaRemote；收藏调用宿主 AccountStore 写真实曲库；
/// 隔空播放打开宿主并弹出系统播放设备面板。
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
                // 隔空播放要弹系统面板，必须走 Link 深链把宿主 App 拉到前台再弹；
                // 用 Button(intent:) 在扩展进程里执行拿不到前台窗口，点了会没反应。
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
