#!/usr/bin/env python3
import pathlib, sys

OLD_SHAPE = """    private var shape: RoundedRectangle {
        // Keep small portrait covers visibly rounded while scaling larger covers.
        let radius = style == .detail
            ? min(18, max(6, size * 18 / 340))
            : max(4, size * 5 / 40)
        return RoundedRectangle(cornerRadius: cornerRadius ?? radius, style: .continuous)
    }"""
NEW_SHAPE = """    private var shape: AnyShape {
        if style == .dock {
            return AnyShape(Circle())
        }
        let radius = min(18, max(6, size * 18 / 340))
        return AnyShape(RoundedRectangle(cornerRadius: cornerRadius ?? radius, style: .continuous))
    }"""
OLD_DOCK_PAD = """            .padding(.horizontal, 16)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""
NEW_DOCK_PAD = """            .padding(.horizontal, 12)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""
OLD_MINI_CLIP = """                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)"""
NEW_MINI_CLIP = """                .clipShape(Circle())
                .mask(Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)"""
OLD_OPEN = """            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .loginSheet(isPresented: $showLogin)"""
NEW_OPEN = """            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .loginSheet(isPresented: $showLogin)
            .onOpenURL { url in
                let scheme = url.scheme?.lowercased() ?? ""
                let host = url.host?.lowercased() ?? ""
                if scheme == "coda-plugins-x" || scheme == "coda-plugins" {
                    if host == "airplay" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                            _ = CodaLiveBridge.presentAirPlay()
                        }
                        return
                    }
                    if host == "like" {
                        _ = CodaLiveBridge.toggleLike()
                        return
                    }
                    if host == "open" || host.isEmpty { return }
                }
            }"""
OLD_MINI_PAD = """        .padding(.horizontal, presentation.isInline ? 8 : 12)
        .padding(.vertical, presentation.isInline ? 3 : 6)"""
NEW_MINI_PAD = """        .padding(.horizontal, presentation.isInline ? 3 : 3.5)
        .padding(.vertical, presentation.isInline ? 3 : 6)"""


def patch(path: pathlib.Path, old: str, new: str, label: str) -> None:
    text = path.read_text()
    if new in text:
        print(f"  {label}: 已存在，跳过")
        return
    if old not in text:
        raise SystemExit(f"{label}: 找不到要替换的代码，先检查 {path}")
    path.write_text(text.replace(old, new, 1))
    print(f"  {label}: 已替换")


def patch_audio_bridge(root: pathlib.Path) -> None:
    spectrum = root / "Sources/Coda/Core/Player/AudioSpectrum.swift"
    service = root / "Sources/Coda/Core/Player/PlayerService.swift"
    app = root / "Sources/iOS&iPadOS/CodaIOSApp.swift"
    text = spectrum.read_text()
    if "public final class AudioSpectrum" not in text:
        text = text.replace("final class AudioSpectrum {", "public final class AudioSpectrum {", 1)
        text = text.replace("    static let shared = AudioSpectrum()", "    public static let shared = AudioSpectrum()", 1)
        text = text.replace("    nonisolated static let bandCount = 4", "    public nonisolated static let bandCount = 4", 1)
        text = text.replace("    nonisolated static let backgroundBandCount = 6", "    public nonisolated static let backgroundBandCount = 6", 1)
        text = text.replace("    var isLive: Bool { store.isLive }", "    public var isLive: Bool { store.isLive }", 1)
        text = text.replace("    func level(at index: Int) -> Float {", "    public func level(at index: Int) -> Float {", 1)
        text = text.replace("    func backgroundLevel(at index: Int) -> Float {", "    public func backgroundLevel(at index: Int) -> Float {", 1)
        text = text.replace("let hopMultiplier = sampleRate > 60_000 ? max(1, Int((sampleRate / 48_000).rounded())) : 1",
                            "let hopMultiplier = max(2, sampleRate > 60_000 ? Int((sampleRate / 48_000).rounded()) : 1)")
        spectrum.write_text(text)
        print("  AudioSpectrum: 已开放读取并降低 FFT 频率")
    service_text = service.read_text()
    old_sync = """        if AudioSpectrum.isSamplingEnabled != visible {
            AudioSpectrum.isSamplingEnabled = visible
        }"""
    new_sync = """        let keepSampling = visible || isPlaying
        if AudioSpectrum.isSamplingEnabled != keepSampling {
            AudioSpectrum.isSamplingEnabled = keepSampling
        }"""
    if new_sync not in service_text:
        if old_sync not in service_text:
            raise SystemExit("AudioSpectrum 后台采样开关结构变了")
        service.write_text(service_text.replace(old_sync, new_sync, 1))
        print("  PlayerService: 播放时后台保持采样")
    app_text = app.read_text()
    if "@objc(CodaSpectrumBridge)" not in app_text:
        app_text += """

@objc(CodaSpectrumBridge)
public final class CodaSpectrumBridge: NSObject {
    @MainActor @objc public static func levels() -> [NSNumber] {
        let spectrum = AudioSpectrum.shared
        guard spectrum.isLive else { return [] }
        var result: [NSNumber] = []
        for index in 0..<AudioSpectrum.bandCount {
            result.append(NSNumber(value: spectrum.level(at: index)))
        }
        result.append(NSNumber(value: spectrum.backgroundLevel(at: AudioSpectrum.backgroundBandCount - 1)))
        return result
    }
}
"""
        app.write_text(app_text)
        print("  CodaIOSApp: 已追加 CodaSpectrumBridge")


def patch_v96_app(root: pathlib.Path) -> None:
    """v96: 宿主原生歌词导出 + 后台恢复失败自动重建当前歌曲引擎"""
    svc = root / "Sources/Coda/Core/Player/PlayerService.swift"
    s = svc.read_text(encoding="utf-8")
    old_did = """    @Published private(set) var lyrics: ParsedLyrics? {
        didSet {
            lyricsRevision &+= 1"""
    new_did = """    @Published private(set) var lyrics: ParsedLyrics? {
        didSet {
            #if os(iOS)
            CodaNativeLyricsExport.write(track: currentTrack, lyrics: lyrics)
            #endif
            lyricsRevision &+= 1"""
    if "CodaNativeLyricsExport.write" not in s:
        if old_did not in s: raise SystemExit("找不到 lyrics didSet 锚点")
        s = s.replace(old_did, new_did, 1)
    old_toggle = """        } else {
            engine.play()
            zzTrace("toggle engine.play state=\\(engine.state) t=\\(String(describing: engine.currentPlaybackTime)) progress=\\(progress)")
            isPlaying = engine.state == .playing || engine.state == .loading
            if isPlaying { scrobbleStartIfNeeded() }
        }
        NowPlayingManager.shared.updateElapsed(progress, rate: isPlaying ? 1 : 0)"""
    new_toggle = """        } else {
            engine.play()
            zzTrace("toggle engine.play state=\\(engine.state) t=\\(String(describing: engine.currentPlaybackTime)) progress=\\(progress)")
            isPlaying = engine.state == .playing || engine.state == .loading
            if isPlaying { scrobbleStartIfNeeded() }
            if !isPlaying && engine.state == .paused {
                // v96: 后台/打断回来旧引擎 resume 失败，重建当前歌曲的播放引擎并接着当前进度播，
                // 效果等同用户手动切一下歌，不用重启 App。
                zzTrace("toggle resume failed, rebuild current track at=\\(progress)")
                startPlaying(track, resumeAt: progress)
                return
            }
        }
        NowPlayingManager.shared.updateElapsed(progress, rate: isPlaying ? 1 : 0)"""
    if "toggle resume failed, rebuild current track" not in s:
        if old_toggle not in s: raise SystemExit("找不到 togglePlayPause 锚点")
        s = s.replace(old_toggle, new_toggle, 1)
    if "// v96 CodaNativeLyricsExport" not in s:
        s += """

#if os(iOS)
// v96 CodaNativeLyricsExport
// 把 Coda 当前歌曲原生歌词完整时间轴写到 App 沙盒 Documents/lyrics_cache/coda_native.json。
// CodaLiveActivity.dylib 与 Coda 同进程，可直接读取，不再依赖歌词增强插件的缓存。
enum CodaNativeLyricsExport {
    static func write(track: Track?, lyrics: ParsedLyrics?) {
        guard let track else { return }
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let dir = docs.appendingPathComponent("lyrics_cache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let lines: [[String: Any]] = (lyrics?.synchronizedLines ?? []).compactMap { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, line.time.isFinite else { return nil }
            return ["t": line.time, "x": text]
        }
        let payload: [String: Any] = [
            "title": track.name,
            "artist": track.artistNames,
            "updated": Date().timeIntervalSince1970,
            "lines": lines,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else { return }
        try? data.write(to: dir.appendingPathComponent("coda_native.json"), options: .atomic)
    }
}
#endif
"""
    svc.write_text(s, encoding="utf-8")
    print("  v96: 原生歌词导出 + 恢复播放兜底已应用")


def patch_foreground_resume(root: pathlib.Path) -> None:
    """回前台无声兜底：QQ 等音源请求在后台被取消/失效、或引擎回前台停转时，
    重新激活音频会话；1.5 秒后仍没在播或进度冻结，就重新解析音源接着播。"""
    svc = root / "Sources/Coda/Core/Player/PlayerService.swift"
    s = svc.read_text(encoding="utf-8")
    old = """    func refreshPlaybackPresentation() {
        samplePlaybackClock()
        updateLyricsCursor(at: livePlaybackTime)
        lyricsCursor.seekRevision &+= 1
    }"""
    new = """    func refreshPlaybackPresentation() {
        samplePlaybackClock()
        updateLyricsCursor(at: livePlaybackTime)
        lyricsCursor.seekRevision &+= 1
        #if os(iOS)
        guard isPlaying, let track = currentTrack else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        let startProgress = progress
        let generation = resolveGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, self.isPlaying, self.currentTrack?.id == track.id,
                  self.resolveGeneration == generation, self.trackResolution == nil else { return }
            let frozen = abs(self.progress - startProgress) < 0.2
            if self.engine.state != .playing || frozen {
                PlaybackDiagnostics.note("foreground watchdog rebuild state=\\(self.engine.state) frozen=\\(frozen) at=\\(Int(self.progress))")
                try? AVAudioSession.sharedInstance().setActive(true)
                self.startPlaying(track, resumeAt: self.progress)
            }
        }
        #endif
    }"""
    if "foreground watchdog rebuild" not in s:
        if old not in s: raise SystemExit("找不到 refreshPlaybackPresentation 锚点")
        s = s.replace(old, new, 1)
    # 前台等待出声时更快重启（旧逻辑要等 90 秒；后台请求被取消后回前台应尽快重解析音源）
    old_stall = "        guard stall.began.duration(to: now) >= .seconds(90), stall.awake >= .seconds(8) else { return }"
    new_stall = """        #if os(iOS)
        let foreground = UIApplication.shared.applicationState == .active
        #else
        let foreground = true
        #endif
        guard stall.began.duration(to: now) >= (foreground ? .seconds(4) : .seconds(90)),
              stall.awake >= (foreground ? .seconds(3) : .seconds(8)) else { return }"""
    if "foreground ? .seconds(4)" not in s:
        if old_stall not in s: raise SystemExit("找不到 superviseSoundGap 锚点")
        s = s.replace(old_stall, new_stall, 1)
    svc.write_text(s, encoding="utf-8")
    print("  回前台无声兜底已应用")


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_ui.py <Coda 源码根目录>")
    root = pathlib.Path(sys.argv[1])
    components = root / "Sources/Coda/DesignSystem/Components.swift"
    player_bar = root / "Sources/Coda/Features/Player/PlayerBar.swift"
    glass_tab = root / "Sources/Coda/Features/GlassTabBar.swift"
    main_window = root / "Sources/Coda/Features/IOSMainWindow.swift"
    for path in (components, player_bar, glass_tab, main_window):
        if not path.exists():
            raise SystemExit(f"找不到源码文件: {path}")
    patch(components, OLD_SHAPE, NEW_SHAPE, "dock 封面改正圆")
    patch(player_bar, OLD_DOCK_PAD, NEW_DOCK_PAD, "底栏内边距")
    patch(glass_tab, OLD_MINI_CLIP, NEW_MINI_CLIP, "迷你条封面改正圆")
    patch(glass_tab, OLD_MINI_PAD, NEW_MINI_PAD, "迷你条内边距")
    patch(main_window, OLD_OPEN, NEW_OPEN, "深链打开正在播放/隔空播放")
    patch_audio_bridge(root)
    patch_v96_app(root)
    patch_foreground_resume(root)
    # B 版液态玻璃彩布局（chenhang748-ai 定制）
    import importlib.util
    spec = importlib.util.spec_from_file_location(
        "patch_b", pathlib.Path(__file__).with_name("patch_skins.py"))
    mod = importlib.util.module_from_spec(spec)
    import sys as _s; _s.argv = [_s.argv[0], str(root)]
    spec.loader.exec_module(mod)
    print("完成")


if __name__ == "__main__":
    main()
