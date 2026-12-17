#!/usr/bin/env python3
# v85: 锁屏三行歌词整体上下滑动 + v86 整首歌歌词
import pathlib

p = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = p.read_text(encoding="utf-8")
if "} dynamicIsland: { context in\n            DynamicIsland {" in w:
    w = w.replace("} dynamicIsland: { context in\n            DynamicIsland {", "} dynamicIsland: { context in\n            let showIsland = context.state.showDynamicIsland ?? true\n            return DynamicIsland {")
if "let showIsland = context.state.showDynamicIsland ?? true\n            DynamicIsland {" in w:
    w = w.replace("let showIsland = context.state.showDynamicIsland ?? true\n            DynamicIsland {", "let showIsland = context.state.showDynamicIsland ?? true\n            return DynamicIsland {")
marker = "private struct LockScreenLyricsCard"
idx = w.find(marker)
if idx < 0:
    raise SystemExit("锚点缺失: LockScreenLyricsCard")
w = w[:idx]
card = r'''private struct LockScreenLyricsCard: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    private var texts: [String] { state.lyricTexts ?? [] }
    private var times: [Double] { state.lyricTimes ?? [] }
    private func liveIndex(_ live: Double) -> Int {
        guard !texts.isEmpty else { return 0 }
        var idx = 0
        for (i, t) in times.enumerated() { if t <= live + 0.05 { idx = i } else { break } }
        return max(0, min(idx, texts.count - 1))
    }
    private func progress(_ live: Double, _ cur: Int) -> Double {
        guard cur + 1 < times.count, cur + 1 < texts.count else { return 0 }
        let a = times[cur], b = times[cur + 1]
        guard b > a + 0.05 else { return 0 }
        return max(0, min(1, (live - a) / (b - a)))
    }
    private func column(bright: Bool) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(texts.enumerated()), id: \.offset) { item in
                Text(item.element)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(bright ? Color.primary : Color.primary.opacity(0.32))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity).frame(height: 22)
            }
        }
    }
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ArtworkBox(base64: state.artworkBase64, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(state.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                EqualizerBars(playing: state.isPlaying, phase: state.wavePhase, height: 14, levels: state.waveLevels)
            }
            if texts.isEmpty {
                Text("暂无歌词").font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 78)
            } else {
                TimelineView(.periodic(from: Date(), by: 0.05)) { timeline in
                    let live = state.elapsed + (state.isPlaying ? max(0, timeline.date.timeIntervalSince(state.timestamp)) : 0)
                    let cur = liveIndex(live)
                    let p = progress(live, cur)
                    let offset = 28.0 - (CGFloat(cur) + CGFloat(p)) * 28.0
                    ZStack(alignment: .top) {
                        column(bright: false)
                        column(bright: true).mask(alignment: .top) {
                            Rectangle().frame(height: 22).offset(y: 28)
                        }
                    }
                    .offset(y: offset)
                }
                .frame(height: 78, alignment: .top)
                .clipped()
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

private struct LyricRow: Identifiable {
    let index: Int
    let text: String
    let isCurrent: Bool
    var id: Int { index }
}
'''
p.write_text(w.rstrip() + "\n" + card, encoding="utf-8")

# v86/v88: 只传当前句前后共 5 行，随歌曲滚动
p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")
old = """        let start = active >= 0 ? max(0, active - 1) : 0
        let end = min(entries.count, start + 3)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)"""
new = """        let maxStart = max(0, entries.count - 5)
        let start = active >= 0 ? max(0, min(active - 2, maxStart)) : 0
        let end = min(entries.count, start + 5)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)"""
if old in s:
    s = s.replace(old, new, 1)
elif "let maxStart = max(0, entries.count - 5)" not in s:
    raise SystemExit("锚点缺失: lyric 5-line batch")
p.write_text(s, encoding="utf-8")

# v88: 实时活动刷新降频，避免后台高 CPU 被系统结束
p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")
la = la.replace("withTimeInterval: 0.1", "withTimeInterval: 0.3")
la = la.replace("waveInterval >= 0.1 && (waveMoved || waveInterval >= 0.3)", "waveInterval >= 0.3 && (waveMoved || waveInterval >= 0.75)")
la = la.replace("let minGap: TimeInterval = 0.1", "let minGap: TimeInterval = self.pendingCritical ? 0.2 : 0.4")
p.write_text(la, encoding="utf-8")
print("lyrics v85+v86+v88 patched")
