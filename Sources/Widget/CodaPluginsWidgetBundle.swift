import ActivityKit
import SwiftUI
import WidgetKit

private let codaOpenURL = URL(string: "coda://now-playing")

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
                .widgetURL(codaOpenURL)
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
                    if let url = codaOpenURL {
                        Link(destination: url) {
                            Text("打开 Coda")
                                .font(.caption)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "music.note")
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
            } minimal: {
                Image(systemName: "music.note")
            }
            .widgetURL(codaOpenURL)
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
