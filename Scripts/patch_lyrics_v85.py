#!/usr/bin/env python3
# v85: 锁屏歌词整体滚动 + v86/v88 5行 + v89 单行标题/中间行高亮 + v90 防闪
import pathlib

def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)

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
    private var lyricLines: [LockLyricLine] {
        let base = state.lyricBase ?? 0
        return texts.enumerated().map { LockLyricLine(id: base + $0.offset, local: $0.offset, text: $0.element) }
    }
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
    private func column(center: Int) -> some View {
        VStack(spacing: 6) {
            ForEach(lyricLines) { line in
                let active = line.local == center
                Text(line.text)
                    .font(.system(size: 17, weight: active ? .bold : .semibold))
                    .foregroundStyle(active ? Color.primary : Color.primary.opacity(0.32))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity).frame(height: 22)
            }
        }
    }
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ArtworkBox(base64: state.artworkBase64, size: 28)
                HStack(spacing: 4) {
                    Text(state.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text("· " + state.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                .lineLimit(1).minimumScaleFactor(0.75)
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
                    let center = (p >= 0.5 && cur + 1 < texts.count) ? cur + 1 : cur
                    let offset = 28.0 - (CGFloat(cur) + CGFloat(p)) * 28.0
                    column(center: center)
                        .offset(y: offset)
                }
                .frame(height: 78, alignment: .top)
                .clipped()
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

private struct LockLyricLine: Identifiable {
    let id: Int
    let local: Int
    let text: String
}

private struct LyricRow: Identifiable {
    let index: Int
    let text: String
    let isCurrent: Bool
    var id: Int { index }
}
'''
p.write_text(w.rstrip() + "\n" + card, encoding="utf-8")

# v86/v88/v90: 5行窗口 + 稳定窗口 + 防闪
p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")
if "windowStart" not in s:
    s = rep(s, '    private var cachedQuery = ""\n', '    private var cachedQuery = ""\n    private var windowStart = -1\n', "windowStart var")
    s = rep(s, 'func reset() { cachedTrackKey = ""; cachedQuery = ""; cachedPath = nil; cachedEntries = [] }', 'func reset() { cachedTrackKey = ""; cachedQuery = ""; windowStart = -1; cachedPath = nil; cachedEntries = [] }', "window reset")
old = """        let start = active >= 0 ? max(0, active - 1) : 0
        let end = min(entries.count, start + 3)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)"""
new = """        let maxStart = max(0, entries.count - 5)
        if windowStart < 0 || windowStart > maxStart || (active >= 0 && (active < windowStart + 1 || active > windowStart + 4)) {
            windowStart = active >= 0 ? max(0, min(active - 2, maxStart)) : 0
        }
        let start = windowStart
        let end = min(entries.count, start + 5)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)"""
if old in s:
    s = s.replace(old, new, 1)
elif "windowStart" not in s:
    raise SystemExit("锚点缺失: lyric 5-line window")
p.write_text(s, encoding="utf-8")

# v88: 实时活动刷新降频，避免后台高 CPU 被系统结束
p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")
la = la.replace("withTimeInterval: 0.1", "withTimeInterval: 0.3")
la = la.replace("waveInterval >= 0.1 && (waveMoved || waveInterval >= 0.3)", "waveInterval >= 0.3 && (waveMoved || waveInterval >= 0.75)")
la = la.replace("let minGap: TimeInterval = 0.1", "let minGap: TimeInterval = self.pendingCritical ? 0.2 : 0.4")
p.write_text(la, encoding="utf-8")
print("lyrics v85+v86+v88+v89+v90 patched")
