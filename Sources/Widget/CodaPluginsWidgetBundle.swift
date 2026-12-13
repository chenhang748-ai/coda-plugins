import ActivityKit
import SwiftUI
import WidgetKit

// 注意：这里刻意不设置 widgetURL / Link。
// 之前用 coda://now-playing 做深链，系统会按 URL scheme 去 LaunchServices 里找
// 注册了这个 scheme 的应用，机器上存在多个 Coda 副本（不同证书签的）时
// 会随机跳到别的那个。不设 URL 时，WidgetKit 的默认行为是打开
// 「包含这个 widget 扩展的宿主 App」，也就是当前装的这个 Coda，不会跳错。

@main
struct CodaPluginsWidgetBundle: WidgetBundle {
    var body: some Widget {
        CodaPluginsLiveActivityWidget()
    }
}

struct CodaPluginsLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CodaPluginsActivityAttributes.self) { context in
            LockScreenCard(state: context.state)
                .activityBackgroundTint(Color.white.opacity(0.10))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note")
                        .font(.body)
                }
                DynamicIslandExpandedRegion(.center) {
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
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .font(.body)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.caption2)
                        Text("点按打开 Coda")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                }
            } compactLeading: {
                Image(systemName: "music.note")
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
            } minimal: {
                Image(systemName: "music.note")
            }
        }
    }
}

private struct LockScreenCard: View {
    let state: CodaPluginsActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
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
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}
