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
    @State private var lastCenter: Int = 0
    @State private var slideDirection: Int = 1
    private var currentIndex: Int {
        if let idx = state.lyricIndex { return idx }
        guard let times = state.lyricTimes, !times.isEmpty else { return 0 }
        let live = state.elapsed + (state.isPlaying ? max(0, Date().timeIntervalSince(state.timestamp)) : 0)
        var idx = 0
        for (i, time) in times.enumerated() { if time <= live + 0.05 { idx = i } else { break } }
        return idx
    }
    private var centerIndex: Int {
        guard let texts = state.lyricTexts, !texts.isEmpty else { return 0 }
        return max(0, min(currentIndex, texts.count - 1))
    }
    private var rows: [LyricRow] {
        guard let texts = state.lyricTexts, !texts.isEmpty else { return [] }
        let center = centerIndex
        return (-1...1).compactMap { offset in
            let i = center + offset
            guard texts.indices.contains(i) else { return nil }
            return LyricRow(index: (state.lyricBase ?? 0) + i, text: texts[i], isCurrent: offset == 0)
        }
    }
    private var slideTransition: AnyTransition {
        if slideDirection > 0 {
            return .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity))
        }
        return .asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .move(edge: .bottom).combined(with: .opacity))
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
            if rows.isEmpty {
                Text("暂无歌词").font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 78)
            } else {
                VStack(spacing: 6) {
                    ForEach(rows) { row in
                        Text(row.text)
                            .font(.system(size: 17, weight: row.isCurrent ? .semibold : .regular))
                            .foregroundStyle(row.isCurrent ? Color.primary : Color.primary.opacity(0.4))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(height: 22)
                            .transition(slideTransition)
                    }
                }
                .frame(height: 78, alignment: .center).clipped()
                .animation(state.isPlaying ? .easeInOut(duration: 0.4) : nil, value: centerIndex)
                .onChange(of: centerIndex) { newValue in
                    slideDirection = newValue >= lastCenter ? 1 : -1
                    lastCenter = newValue
                }
                .onAppear { lastCenter = centerIndex }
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

# v86: 传整首歌歌词，不再切片3行
p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")
old = """        let start = active >= 0 ? max(0, active - 1) : 0
        let end = min(entries.count, start + 3)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)"""
new = """        return (entries.map { $0.time }, entries.map { $0.text }, 0)"""
if old in s:
    s = s.replace(old, new, 1)
elif "entries.map { $0.text }, 0" not in s:
    raise SystemExit("锚点缺失: lyric full batch")
p.write_text(s, encoding="utf-8")
print("lyrics v85+v86 patched")
