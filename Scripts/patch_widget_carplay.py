#!/usr/bin/env python3
# v97: CarPlay 实时活动使用 ActivityFamily.small 自定义卡片，显示和锁屏一样的三行歌词/播放信息
import pathlib

wp = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = wp.read_text(encoding="utf-8")

if "CarPlaySmallCard" not in w:
    old_content = """        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self) { context in
            if context.state.showLockScreen ?? true {
                if context.state.showLockLyrics ?? false {
                    LockScreenLyricsCard(state: context.state)
                        .widgetURL(codaOpenURL)
                        .activityBackgroundTint(Color.white.opacity(0.10))
                } else {
                    LockScreenCard(state: context.state)
                        .widgetURL(codaOpenURL)
                        .activityBackgroundTint(Color.white.opacity(0.10))
                }
            } else {
                Color.clear.frame(width: 0, height: 0).activityBackgroundTint(Color.clear)
            }
        } dynamicIsland: { context in"""
    new_content = """        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self) { context in
            if context.state.showLockScreen ?? true {
                AdaptiveLockActivityCard(state: context.state)
                    .widgetURL(codaOpenURL)
                    .activityBackgroundTint(Color.white.opacity(0.10))
            } else {
                Color.clear.frame(width: 0, height: 0).activityBackgroundTint(Color.clear)
            }
        } dynamicIsland: { context in"""
    if old_content not in w:
        raise SystemExit("锚点缺失: ActivityConfiguration 内容")
    w = w.replace(old_content, new_content, 1)

    old_body = "    var body: some WidgetConfiguration {\n        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self)"
    # 注意: 不能写 if #available / else 两分支返回不同 opaque 类型,
    # 旧版 Xcode (Codemagic) 会报 branches have mismatching types。
    # appex 部署目标已在 project.yml 提到 iOS 18, 这里无条件调用。
    new_body = """    var body: some WidgetConfiguration {
        baseActivityConfiguration.supplementalActivityFamilies([.small])
    }

    private var baseActivityConfiguration: some WidgetConfiguration {
        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self)"""
    if old_body not in w:
        raise SystemExit("锚点缺失: Widget body")
    w = w.replace(old_body, new_body, 1)

    marker = "private struct LockScreenCard: View {"
    helpers = r'''private struct AdaptiveLockActivityCard: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var body: some View {
        if #available(iOS 18.0, *) {
            ActivityFamilyAwareCard(state: state)
        } else {
            LockScreenContentCard(state: state)
        }
    }
}

@available(iOS 18.0, *)
private struct ActivityFamilyAwareCard: View {
    @Environment(\.activityFamily) private var activityFamily
    let state: CodaPluginsActivityAttributesV2.ContentState
    var body: some View {
        if activityFamily == .small {
            CarPlaySmallCard(state: state)
        } else {
            LockScreenContentCard(state: state)
        }
    }
}

private struct LockScreenContentCard: View {
    let state: CodaPluginsActivityAttributesV2.ContentState
    var body: some View {
        if state.showLockLyrics ?? false {
            LockScreenLyricsCard(state: state)
        } else {
            LockScreenCard(state: state)
        }
    }
}

/// CarPlay / 小尺寸实时活动（240x100 左右）：沿用锁屏卡片的三行歌词、封面、歌名歌手与声纹
private struct CarPlaySmallCard: View {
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
        VStack(spacing: 2) {
            ForEach(lyricLines) { line in
                let active = line.id == center
                Text(line.text)
                    .font(.system(size: active ? 14 : 13, weight: active ? .bold : .semibold))
                    .foregroundStyle(active ? Color.primary : Color.primary.opacity(0.34))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity).frame(height: 18)
            }
        }
    }
    private var header: some View {
        HStack(spacing: 6) {
            ArtworkBox(base64: state.artworkBase64, size: 22)
            Text(state.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Text("· " + state.subtitle).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 2)
            EqualizerBars(playing: state.isPlaying, phase: state.wavePhase, height: 11, levels: state.waveLevels)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
    var body: some View {
        VStack(spacing: 3) {
            header
            if state.showLockLyrics ?? false {
                if texts.isEmpty {
                    Text("暂无歌词").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let cur = localIndex
                    let centerGlobal = (state.lyricBase ?? 0) + cur
                    let offset = 20.0 - CGFloat(cur) * 20.0
                    ZStack(alignment: .top) {
                        column(center: centerGlobal).offset(y: offset)
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .frame(height: 58, alignment: .top)
                    .clipped()
                    .animation(.easeOut(duration: 0.22), value: centerGlobal)
                }
            } else {
                ProgressRow(state: state).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
    }
}

'''
    if marker not in w:
        raise SystemExit("锚点缺失: LockScreenCard 定义")
    w = w.replace(marker, helpers + marker, 1)
    wp.write_text(w, encoding="utf-8")
    print("v97 widget carplay patched")

la = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
t = la.read_text(encoding="utf-8")
t = t.replace('CodaVer|LiveActivity|1.17', 'CodaVer|LiveActivity|1.18')
la.write_text(t, encoding="utf-8")
