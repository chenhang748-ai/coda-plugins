#!/usr/bin/env python3
# v91: 歌词整列离散快速滑动，避免 TimelineView 抖动和缓慢移动
import pathlib

p = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = p.read_text(encoding="utf-8")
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
        return texts.enumerated().map { LockLyricLine(id: base + $0.offset, text: $0.element) }
    }
    private var localIndex: Int {
        guard !texts.isEmpty else { return 0 }
        if let idx = state.lyricIndex { return max(0, min(idx, texts.count - 1)) }
        var idx = 0
        for (i, t) in times.enumerated() { if t <= state.elapsed + 0.05 { idx = i } else { break } }
        return max(0, min(idx, texts.count - 1))
    }
    private func column(center: Int) -> some View {
        VStack(spacing: 6) {
            ForEach(lyricLines) { line in
                let active = line.id == center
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
                let cur = localIndex
                let centerGlobal = (state.lyricBase ?? 0) + cur
                let offset = 28.0 - CGFloat(cur) * 28.0
                ZStack(alignment: .top) {
                    column(center: centerGlobal)
                        .offset(y: offset)
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .frame(height: 78, alignment: .top)
                .clipped()
                .animation(.easeOut(duration: 0.22), value: centerGlobal)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

private struct LockLyricLine: Identifiable {
    let id: Int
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

p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")
la = la.replace("withTimeInterval: 0.3", "withTimeInterval: 0.2")
la = la.replace("let minGap: TimeInterval = self.pendingCritical ? 0.2 : 0.4", "let minGap: TimeInterval = self.pendingCritical ? 0.15 : 0.35")
la = la.replace("critical: critical)", "critical: critical || lyricLineChanged)")
p.write_text(la, encoding="utf-8")
print("lyrics v91 patched")
