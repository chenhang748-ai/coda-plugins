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


def patch_one_tap_repair(root: pathlib.Path) -> None:
    """一键修复（自愈）：运行日志页加醒目按钮，点击执行一串自愈动作并显示结果清单。
    现实边界：App 内改不了代码，代码 bug 需更新版本；能修的是运行时状态——
    音频会话、当前歌曲音源重解析、网络/图片/歌词缓存、皮肤设置异常、临时文件。"""
    # 1) PlayerService: 公开的播放修复入口（重激活音频会话 + 重解析当前歌曲音源接着播）
    svc = root / "Sources/Coda/Core/Player/PlayerService.swift"
    s = svc.read_text(encoding="utf-8")
    anchor = "    func refreshPlaybackPresentation() {"
    method = """    /// 一键修复：重新激活音频会话，并重新解析当前歌曲音源接着当前进度播放。
    /// 返回给用户看的一行结果。
    func oneTapRepairPlayback() -> String {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        guard let track = currentTrack else {
            return "音频会话已重新激活（当前没有正在播放的歌曲）"
        }
        let at = progress
        PlaybackDiagnostics.note("one-tap repair rebuild at=\\(Int(at)) state=\\(engine.state)")
        startPlaying(track, resumeAt: at)
        return "已重新解析「\\(track.name)」音源并接着当前进度播放"
    }

"""
    if "oneTapRepairPlayback" not in s:
        if anchor not in s: raise SystemExit("找不到 refreshPlaybackPresentation 锚点（一键修复）")
        s = s.replace(anchor, method + anchor, 1)
        svc.write_text(s, encoding="utf-8")

    # 2) RunLogView: 顶部一键修复按钮 + 结果清单
    view = root / "Sources/Coda/Features/Pages/RunLogView.swift"
    v = view.read_text(encoding="utf-8")
    if "一键修复" in v:
        print("  一键修复: 已存在，跳过")
        return
    # 状态变量
    old_state = "    @State private var confirmsClear = false"
    new_state = """    @State private var confirmsClear = false
    @State private var repairing = false
    @State private var repairResults: [String] = []"""
    if old_state not in v: raise SystemExit("找不到 RunLogView 状态锚点（一键修复）")
    v = v.replace(old_state, new_state, 1)
    # 顶部 Section（插在第一个 Section 之前）
    old_section = """        Form {
            Group {
                Section {"""
    new_section = """        Form {
            Group {
                Section {
                    Button {
                        Task { await oneTapRepair() }
                    } label: {
                        HStack(spacing: 10) {
                            if repairing {
                                ProgressView()
                            } else {
                                Image(systemName: "wrench.and.screwdriver.fill")
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repairing ? "正在修复…" : "一键修复")
                                    .font(.headline)
                                Text("没声音、卡住、封面歌词不对劲，点这里自愈")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .disabled(repairing)
                    ForEach(repairResults, id: \\.self) { line in
                        Label(line, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout)
                    }
                } footer: {
                    Text("一键修复会：重新激活音频、重新解析当前歌曲音源、清网络/封面/歌词缓存、校验皮肤设置、清临时文件。不会删歌单、账号和下载。它修的是运行时状态；如果是代码本身的 bug，需要等新版本修复。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Section {"""
    if old_section not in v: raise SystemExit("找不到 RunLogView Form 锚点（一键修复）")
    v = v.replace(old_section, new_section, 1)
    # 修复逻辑（追加在 copy() 之前）
    old_copy = "    private func copy() async {"
    repair_func = '''    /// 一键自愈：逐项执行并收集结果清单，全部在本机完成。
    @MainActor
    private func oneTapRepair() async {
        repairing = true
        repairResults = []
        defer { repairing = false }
        var results: [String] = []

        // 1) 播放：音频会话 + 当前歌曲音源重解析（治没声音/进度走无声）
        results.append(PlayerService.shared.oneTapRepairPlayback())

        // 2) 网络缓存（治音源/接口拿到失效响应）
        URLCache.shared.removeAllCachedResponses()
        results.append("网络缓存已清")

        // 3) 封面图片缓存（治封面错乱/不刷新）
        do {
            try await ImageCache.shared.clear()
            results.append("封面缓存已清")
        } catch {
            results.append("封面缓存清理失败：\\(error.localizedDescription)")
        }

        // 4) 歌词缓存（治歌词不对/不滚动）
        let fm = FileManager.default
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let dir = docs.appendingPathComponent("lyrics_cache", isDirectory: true)
            if fm.fileExists(atPath: dir.path) {
                try? fm.removeItem(at: dir)
                results.append("歌词缓存已清")
            } else {
                results.append("歌词缓存无残留")
            }
        }

        // 5) 皮肤设置校验（治皮肤异常/颜色不对）
        let validIDs = Set(CodaSkins.all.map(\\.id))
        let d = UserDefaults.standard
        var skinFixed = false
        for key in ["coda.skin.all"] + SkinSection.allCases.map({ "coda.skin.\\($0.rawValue)" }) {
            if let id = d.string(forKey: key), !validIDs.contains(id) {
                d.removeObject(forKey: key)
                skinFixed = true
            }
        }
        SkinStore.shared.version += 1
        results.append(skinFixed ? "皮肤设置异常已重置" : "皮肤设置正常，已刷新")

        // 6) 临时文件（治临时文件堆积导致的怪问题）
        var removed = 0
        if let items = try? fm.contentsOfDirectory(at: fm.temporaryDirectory,
                                                    includingPropertiesForKeys: nil) {
            for item in items where (try? fm.removeItem(at: item)) != nil {
                removed += 1
            }
        }
        results.append("临时文件已清（\\(removed) 项）")

        repairResults = results
        RunLog.info(.app, "一键修复完成：\\(results.joined(separator: "；"))")
        ToastCenter.shared.show(String(localized: "一键修复完成"))
        await model.reload()
    }

'''
    if old_copy not in v: raise SystemExit("找不到 RunLogView copy 锚点（一键修复）")
    v = v.replace(old_copy, repair_func + old_copy, 1)
    view.write_text(v, encoding="utf-8")
    print("  一键修复已应用")


def patch_phone_login_persistence(root: pathlib.Path) -> None:
    """手机号+验证码登录优先 + 登录持久化/保活续期。

    背景：宿主与主流平台插件（网易云/QQ/酷狗/汽水/咪咕/B站）本就支持
    sendSmsCode/smsLogin，但登录页默认停在扫码、手机号不记忆，用户感知不到；
    登录过期则因为：①凭证只存钥匙串，换证书/换 Apple ID 自签覆盖安装后
    钥匙串访问组变化读不到；②保活续期只跑当前平台、且插件没给下次检查
    时间时循环直接结束；③没有 refreshSession 的平台从不保活，服务端
    滑动过期到点就失效。
    本补丁：短信登录排第一并默认选中、记住手机号预填；凭证双写沙盒备份
    （退出登录同步删）；所有已保存账号都保活——有续期接口的定期续期并
    落盘，没有的定期访问资料接口保活。波点/酷我插件本身没有短信登录
    接口，宿主侧加不了，仍是扫码/网页。"""
    # 1) ScriptPlatform：短信登录优先 + 全平台保活续期
    sp = root / "Sources/Coda/Core/Plugins/ScriptPlatform.swift"
    s = sp.read_text(encoding="utf-8")
    old_methods = """    static func methods(of platform: ScriptPlatform) -> [Method] {
        Method.allCases.filter {
            switch $0 {
            case .qr: return platform.has("auth@1", "createQr")
            case .sms: return platform.has("auth@1", "sendSmsCode") && platform.has("auth@1", "smsLogin")
            case .web: return platform.has("auth@1", "webLogin")
            }
        }
    }"""
    new_methods = """    static func methods(of platform: ScriptPlatform) -> [Method] {
        // 手机号+验证码登录排第一（chenhang748-ai 定制）：不用另一台设备扫码。
        [Method.sms, .qr, .web].filter {
            switch $0 {
            case .qr: return platform.has("auth@1", "createQr")
            case .sms: return platform.has("auth@1", "sendSmsCode") && platform.has("auth@1", "smsLogin")
            case .web: return platform.has("auth@1", "webLogin")
            }
        }
    }"""
    if "[Method.sms, .qr, .web]" not in s:
        if old_methods not in s: raise SystemExit("找不到 ScriptQRLogin.methods 锚点（手机号登录）")
        s = s.replace(old_methods, new_methods, 1)
    old_default = "        method = offered.first ?? .qr"
    new_default = "        method = offered.contains(.sms) ? .sms : (offered.first ?? .qr)"
    if new_default not in s:
        if old_default not in s: raise SystemExit("找不到 ScriptQRLogin 默认登录方式锚点（手机号登录）")
        s = s.replace(old_default, new_default, 1)
    old_maintain = """    func maintainSession(onRenewed: @escaping @MainActor () -> Void) -> Task<Void, Never>? {
        guard has("auth@1", "refreshSession") else { return nil }
        return Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.hasSession, AccountStore.shared.provider == self.provider else { return }
                let result = await self.renewSessionIfNeeded()
                if result.renewed, AccountStore.shared.provider == self.provider { onRenewed() }
                guard let delay = result.nextCheckSeconds, delay > 0 else { return }
                try? await Task.sleep(for: .seconds(min(max(delay, 60), 3600)))
            }
        }
    }"""
    new_maintain = """    func maintainSession(onRenewed: @escaping @MainActor () -> Void) -> Task<Void, Never>? {
        // 没有续期接口的平台也保活：定期访问资料接口，让服务端滑动过期计时重来。
        guard has("auth@1", "refreshSession") || has("auth@1", "getProfile")
                || has("auth@1", "validate") else { return nil }
        return Task { [weak self] in
            while !Task.isCancelled {
                // 所有已保存账号都保活，不只当前平台（chenhang748-ai 定制）。
                guard let self, self.hasSession else { return }
                let result = await self.renewSessionIfNeeded()
                if result.renewed { onRenewed() }
                // 插件没给下次检查时间也别停：默认 6 小时后再查（睡眠上限 1 小时）。
                let delay = result.nextCheckSeconds.flatMap { $0 > 0 ? $0 : nil } ?? 6 * 3600
                try? await Task.sleep(for: .seconds(min(max(delay, 60), 3600)))
            }
        }
    }"""
    if "所有已保存账号都保活" not in s:
        if old_maintain not in s: raise SystemExit("找不到 maintainSession 锚点（登录保活）")
        s = s.replace(old_maintain, new_maintain, 1)
    old_renew = """    private func renewSessionIfNeeded() async -> (renewed: Bool, nextCheckSeconds: Double?) {
        guard hasSession, has("auth@1", "refreshSession") else { return (false, nil) }
        let snapshot = credentials
        guard let value = try? await call("auth@1", "refreshSession", .from(snapshot)) else { return (false, 300) }
        guard credentials == snapshot else { return (false, nil) }
        let nextDelay = value["nextCheckSeconds"]?.double"""
    new_renew = """    private func renewSessionIfNeeded() async -> (renewed: Bool, nextCheckSeconds: Double?) {
        guard hasSession else { return (false, nil) }
        guard has("auth@1", "refreshSession") else {
            // 无续期接口（网易云/汽水/酷狗等）：用现有凭证访问一次资料接口保活。
            if has("auth@1", "getProfile") {
                _ = try? await call("auth@1", "getProfile", .from(credentials))
            } else if has("auth@1", "validate") {
                _ = try? await call("auth@1", "validate", .from(credentials))
            }
            return (false, 6 * 3600)
        }
        let snapshot = credentials
        guard let value = try? await call("auth@1", "refreshSession", .from(snapshot)) else { return (false, 300) }
        guard credentials == snapshot else { return (false, nil) }
        let nextDelay = value["nextCheckSeconds"]?.double ?? 6 * 3600"""
    if "无续期接口（网易云/汽水/酷狗等）" not in s:
        if old_renew not in s: raise SystemExit("找不到 renewSessionIfNeeded 锚点（登录保活）")
        s = s.replace(old_renew, new_renew, 1)
    sp.write_text(s, encoding="utf-8")
    print("  手机号登录优先 + 全平台保活续期已应用")

    # 2) PlatformLoginSession：记住手机号并预填（只记号码，不记验证码）
    ls = root / "Sources/Coda/Features/Shared/PlatformLoginSession.swift"
    t = ls.read_text(encoding="utf-8")
    old_login = """        endAttempt()
        let login = platform.makeQRLogin() ?? PlatformQRLogin()
        attempt = Attempt(provider: provider, platform: platform, login: login)"""
    new_login = """        endAttempt()
        let login = platform.makeQRLogin() ?? PlatformQRLogin()
        if login.phone.isEmpty, let saved = UserDefaults.standard.string(forKey: "coda.login.phone") {
            login.phone = saved
        }
        attempt = Attempt(provider: provider, platform: platform, login: login)"""
    if "coda.login.phone" not in t:
        if old_login not in t: raise SystemExit("找不到 PlatformLoginSession.login 锚点（记住手机号）")
        t = t.replace(old_login, new_login, 1)
        old_send = """        login.phone = phone
        login.codeSent = false"""
        new_send = """        login.phone = phone
        UserDefaults.standard.set(phone, forKey: "coda.login.phone")
        login.codeSent = false"""
        if old_send not in t: raise SystemExit("找不到 sendSmsCode 锚点（记住手机号）")
        t = t.replace(old_send, new_send, 1)
        ls.write_text(t, encoding="utf-8")
    print("  记住手机号预填已应用")

    # 3) ProviderCredentialDefaults：凭证双写沙盒备份（换证书重签不丢登录）
    mp = root / "Sources/Coda/Core/Storage/MusicProvider.swift"
    m = mp.read_text(encoding="utf-8")
    if "CredentialBackup" not in m:
        old_cache = "    private var attemptedReads: Set<String> = []"
        new_cache = """    private var attemptedReads: Set<String> = []
    // 登录凭证双写备份（chenhang748-ai 定制）：钥匙串之外再存一份到 App 沙盒。
    // 换证书/换 Apple ID 自签覆盖安装时钥匙串访问组变化、凭证读不到，
    // 沙盒文件还在，登录就不会丢；退出登录时同步删除。文件带首次解锁后保护。
    private func mirrorURL(forKey key: String) -> URL {
        let name = Data(key.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        return CodaDirectories.applicationSupport("CredentialBackup")
            .appendingPathComponent(name + ".bin")
    }
    private func mirrorWrite(_ data: Data, forKey key: String) -> Bool {
        (try? data.write(to: mirrorURL(forKey: key),
                         options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    private func mirrorRead(forKey key: String) -> Data? {
        try? Data(contentsOf: mirrorURL(forKey: key))
    }
    private func mirrorRemove(forKey key: String) {
        try? FileManager.default.removeItem(at: mirrorURL(forKey: key))
    }"""
        if old_cache not in m: raise SystemExit("找不到 ProviderCredentialDefaults 缓存锚点（凭证备份）")
        m = m.replace(old_cache, new_cache, 1)
        old_read = """        let status = SecItemCopyMatching(q as CFDictionary, &result)
        lastError = status == errSecSuccess ? nil : status
        let data = status == errSecSuccess ? result as? Data : nil"""
        new_read = """        let status = SecItemCopyMatching(q as CFDictionary, &result)
        lastError = status == errSecSuccess ? nil : status
        var data = status == errSecSuccess ? result as? Data : nil
        if data == nil, let mirrored = mirrorRead(forKey: key) {
            // 钥匙串读不到（多半是换证书重签）：用沙盒备份恢复，并回填钥匙串。
            data = mirrored
            lastError = nil
            var add = query
            add[kSecAttrAccount as String] = key
            add[kSecValueData as String] = mirrored
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            _ = SecItemAdd(add as CFDictionary, nil)
        }"""
        if old_read not in m: raise SystemExit("找不到 ProviderCredentialDefaults 读取锚点（凭证备份）")
        m = m.replace(old_read, new_read, 1)
        old_same = """        if attemptedReads.contains(key), cachedCredentials[key] == data {
            lastError = nil
            return true
        }"""
        new_same = """        if attemptedReads.contains(key), cachedCredentials[key] == data {
            _ = mirrorWrite(data, forKey: key)
            lastError = nil
            return true
        }"""
        if old_same not in m: raise SystemExit("找不到 ProviderCredentialDefaults 未变锚点（凭证备份）")
        m = m.replace(old_same, new_same, 1)
        old_write = """        lastError = status == errSecSuccess ? nil : status
        if status == errSecSuccess {
            attemptedReads.insert(key)
            cachedCredentials[key] = data
        }
        return status == errSecSuccess"""
        new_write = """        let mirrored = mirrorWrite(data, forKey: key)
        let saved = status == errSecSuccess || mirrored
        lastError = saved ? nil : status
        if saved {
            attemptedReads.insert(key)
            cachedCredentials[key] = data
        }
        return saved"""
        if old_write not in m: raise SystemExit("找不到 ProviderCredentialDefaults 写入锚点（凭证备份）")
        m = m.replace(old_write, new_write, 1)
        old_remove = """    func removeObject(forKey key: String) {
        credentialLock.lock()
        defer { credentialLock.unlock() }"""
        new_remove = """    func removeObject(forKey key: String) {
        credentialLock.lock()
        defer { credentialLock.unlock() }
        mirrorRemove(forKey: key)"""
        if old_remove not in m: raise SystemExit("找不到 ProviderCredentialDefaults 删除锚点（凭证备份）")
        m = m.replace(old_remove, new_remove, 1)
        mp.write_text(m, encoding="utf-8")
    print("  登录凭证沙盒双写备份已应用")

    # 4) PluginSecrets：插件 secrets 同样双写备份
    ps = root / "Sources/Coda/Core/Plugins/PluginStores.swift"
    p = ps.read_text(encoding="utf-8")
    if "secrets-mirror" not in p:
        old_query = """    private func query(_ slot: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: slot]
    }"""
        new_query = old_query + """

    // secrets 双写备份（chenhang748-ai 定制）：同账号凭证，换证书重签不丢。
    private let mirrorLock = NSLock()
    private var mirrorFile: URL {
        PluginDirectories.data(pluginID).appendingPathComponent("secrets-mirror.json")
    }
    private func mirrorLoad() -> [String: String] {
        mirrorLock.lock()
        defer { mirrorLock.unlock() }
        guard let data = try? Data(contentsOf: mirrorFile),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return dict
    }
    private func mirrorSave(_ dict: [String: String]) {
        mirrorLock.lock()
        defer { mirrorLock.unlock() }
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        try? data.write(to: mirrorFile,
                        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }"""
        if old_query not in p: raise SystemExit("找不到 PluginSecrets.query 锚点（secrets 备份）")
        p = p.replace(old_query, new_query, 1)
        old_get = """        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }"""
        new_get = """        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return mirrorLoad()[slot] }
        guard status == errSecSuccess else { return mirrorLoad()[slot] }
        let value = (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
        if let value {
            var mirror = mirrorLoad()
            if mirror[slot] != value { mirror[slot] = value; mirrorSave(mirror) }
        }
        return value"""
        if old_get not in p: raise SystemExit("找不到 PluginSecrets.get 锚点（secrets 备份）")
        p = p.replace(old_get, new_get, 1)
        old_del = """        guard let value else {
            let status = SecItemDelete(query(slot) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
            return
        }"""
        new_del = """        guard let value else {
            var mirror = mirrorLoad()
            mirror[slot] = nil
            mirrorSave(mirror)
            let status = SecItemDelete(query(slot) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
            return
        }"""
        if old_del not in p: raise SystemExit("找不到 PluginSecrets.set 删除锚点（secrets 备份）")
        p = p.replace(old_del, new_del, 1)
        old_set = """        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }"""
        new_set = """        var mirror = mirrorLoad()
        mirror[slot] = value
        mirrorSave(mirror)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }"""
        if old_set not in p: raise SystemExit("找不到 PluginSecrets.set 写入锚点（secrets 备份）")
        p = p.replace(old_set, new_set, 1)
        old_clear = """    func clear() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }"""
        new_clear = """    func clear() {
        try? FileManager.default.removeItem(at: mirrorFile)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }"""
        if old_clear not in p: raise SystemExit("找不到 PluginSecrets.clear 锚点（secrets 备份）")
        p = p.replace(old_clear, new_clear, 1)
        ps.write_text(p, encoding="utf-8")
    print("  插件 secrets 沙盒双写备份已应用")

    # 5) AccountStore：所有已保存账号都启动保活，续期凭证立刻落盘
    ac = root / "Sources/Coda/Core/Storage/AccountStore.swift"
    a = ac.read_text(encoding="utf-8")
    if "sessionMaintenanceTasks" not in a:
        old_decl = "    private var sessionMaintenance: Task<Void, Never>?"
        new_decl = "    private var sessionMaintenanceTasks: [MusicProvider: Task<Void, Never>] = [:]"
        if old_decl not in a: raise SystemExit("找不到 AccountStore 保活声明锚点（全账号保活）")
        a = a.replace(old_decl, new_decl, 1)
        old_cancel = """        sessionMaintenance?.cancel()
        sessionMaintenance = nil"""
        new_cancel = """        for task in sessionMaintenanceTasks.values { task.cancel() }
        sessionMaintenanceTasks = [:]"""
        if old_cancel not in a: raise SystemExit("找不到 AccountStore 保活取消锚点（全账号保活）")
        a = a.replace(old_cancel, new_cancel, 1)
        old_boot = "        guard hasAuthCookie else { applyProfile(nil, binding: nil); return }"
        new_boot = """        startSessionMaintenance()
        guard hasAuthCookie else { applyProfile(nil, binding: nil); return }"""
        if old_boot not in a: raise SystemExit("找不到 AccountStore.bootstrap 锚点（全账号保活）")
        a = a.replace(old_boot, new_boot, 1)
        old_start = "        sessionMaintenance = platform.maintainSession { try? MusicAccountManager.shared.rememberCurrent() }\n"
        if old_start not in a: raise SystemExit("找不到 AccountStore 保活启动锚点（全账号保活）")
        a = a.replace(old_start, "", 1)
        old_refresh = "    /// Refreshes the base platform and every other enabled one."
        helper = """    /// 登录保活（chenhang748-ai 定制）：所有已保存账号（不只当前平台）都定期
    /// 续期/保活，续期后的新凭证立刻落盘，避免过几天登录过期。
    private func startSessionMaintenance() {
        for task in sessionMaintenanceTasks.values { task.cancel() }
        sessionMaintenanceTasks = [:]
        MusicAccountManager.shared.restoreInactiveSessions()
        var providers: [MusicProvider] = [provider]
        for item in MusicAccountManager.shared.accounts where !providers.contains(item.provider) {
            providers.append(item.provider)
        }
        for value in providers {
            let platform = value.platform
            guard platform.hasSession else { continue }
            sessionMaintenanceTasks[value] = platform.maintainSession {
                if value == AccountStore.shared.provider {
                    try? MusicAccountManager.shared.rememberCurrent()
                } else {
                    MusicAccountManager.shared.syncLiveSession(of: value)
                }
            }
        }
        RunLog.info(.account, "登录保活已启动（\\(sessionMaintenanceTasks.count) 个平台）")
    }

"""
        if old_refresh not in a: raise SystemExit("找不到 AccountStore.refreshLibrary 锚点（全账号保活）")
        a = a.replace(old_refresh, helper + old_refresh, 1)
        ac.write_text(a, encoding="utf-8")
    print("  全账号登录保活已应用")

def patch_immersive_stage(root: pathlib.Path) -> None:
    """弥音式横屏沉浸台：双栏黑胶/3D封面墙/双栏封面台/竖屏聚焦，旋转黑胶，逐字歌词复用现有卡拉OK列。"""
    shake = root / "Sources/Coda/Features/Shared/ShakeToRotate.swift"
    patch(shake,
          "    /// Turning the setting off hands orientation back to the system.",
          """    /// 沉浸台进出横屏：复用摇一摇的旋转+钉住机制，不受摇一摇开关影响。
    public func requestStageOrientation(landscape: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone, let scene = activeScene else { return }
        deviceOrientationAtSwitch = UIDevice.current.orientation
        rotate(scene, to: landscape ? .landscape : .portrait)
    }

    /// Turning the setting off hands orientation back to the system.""",
          "沉浸台方向请求")

    view = root / "Sources/Coda/Features/Player/NowPlayingView.swift"
    patch(view,
          '    @State private var loadedArtwork = CachedImageState()',
          '''    @AppStorage("player.immersiveStageMode") private var immersiveStageMode = 1
    @State private var immersiveStageActive = false
    @State private var loadedArtwork = CachedImageState()''',
          "沉浸台状态")
    patch(view,
          "            .frame(width: geo.size.width)",
          """            .frame(width: geo.size.width)
            #if os(iOS)
            .overlay {
                if UIDevice.current.userInterfaceIdiom == .phone {
                    if immersiveStageActive {
                        immersiveStage(size: geo.size)
                    } else {
                        immersiveStageEntry
                    }
                }
            }
            #endif""",
          "沉浸台入口挂载")

    stage = r'''
    #if os(iOS)
    // MARK: - 横屏沉浸台（参考弥音）

    private var immersiveStageEntry: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    immersiveStageActive = true
                    ShakeOrientationController.shared.requestStageOrientation(landscape: true)
                } label: {
                    Label("沉浸台", systemImage: "rectangle.expand.vertical")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(.white.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("进入横屏沉浸台")
            }
            Spacer()
        }
        .padding(.top, 54)
        .padding(.trailing, 16)
    }

    private func immersiveStage(size: CGSize) -> some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 10) {
                immersiveStageModeBar
                Group {
                    switch immersiveStageMode {
                    case 0: immersivePortraitFocus(size: size)
                    case 2: immersiveCoverWall(size: size)
                    case 3: immersiveCoverStage(size: size)
                    default: immersiveVinylStage(size: size)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                immersiveStageTransport
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
        }
    }

    private var immersiveStageModeBar: some View {
        HStack(spacing: 8) {
            ForEach(Array(["竖屏聚焦", "双栏黑胶", "3D封面墙", "双栏封面台"].enumerated()), id: \.offset) { index, title in
                Button(title) { immersiveStageMode = index }
                    .font(.system(size: 13, weight: immersiveStageMode == index ? .bold : .regular))
                    .foregroundStyle(immersiveStageMode == index ? .black : .white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(immersiveStageMode == index ? Color.white : Color.white.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
                    .buttonStyle(.plain)
            }
            Spacer()
            Button {
                immersiveStageActive = false
                ShakeOrientationController.shared.requestStageOrientation(landscape: false)
            } label: {
                Label("退出沉浸台", systemImage: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(.white.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var immersiveStageTransport: some View {
        HStack(spacing: 28) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.name ?? "未在播放")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                Text(player.currentTrack?.artistNames ?? "")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            .frame(maxWidth: 260, alignment: .leading)
            Spacer()
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 22)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("上一首")
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 52)).foregroundStyle(.white)
                    .frame(width: 64, height: 64).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 22)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("下一首")
            Spacer()
            Color.clear.frame(width: 260, height: 1)
        }
    }

    private func immersiveVinylDisc(size: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !player.isPlaying)) { context in
            let angle = player.isPlaying
                ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12) / 12 * 360
                : 0
            ZStack {
                Circle().fill(Color.black)
                ForEach(0..<6, id: \.self) { ring in
                    Circle().stroke(Color.white.opacity(0.07), lineWidth: 1)
                        .padding(CGFloat(ring) * size * 0.055 + size * 0.04)
                }
                if let artworkImage {
                    Image(platformImage: artworkImage).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: size * 0.46, height: size * 0.46).clipShape(Circle())
                } else {
                    Image(systemName: "music.note").font(.system(size: size * 0.16))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Circle().fill(.white.opacity(0.9)).frame(width: size * 0.035, height: size * 0.035)
            }
            .frame(width: size, height: size)
            .rotationEffect(.degrees(angle))
            .shadow(color: .black.opacity(0.6), radius: 30, y: 16)
        }
    }

    private func immersiveVinylStage(size: CGSize) -> some View {
        HStack(spacing: 36) {
            immersiveVinylDisc(size: max(160, min(size.height * 0.58, size.width * 0.36)))
            lyricsPanelContent.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func immersiveCoverStage(size: CGSize) -> some View {
        HStack(spacing: 36) {
            artworkView(size: max(160, min(size.height * 0.58, size.width * 0.36)), cornerRadius: 18)
            lyricsPanelContent.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func immersivePortraitFocus(size: CGSize) -> some View {
        VStack(spacing: 18) {
            immersiveVinylDisc(size: max(150, min(size.height * 0.44, size.width * 0.3)))
            lyricsPanelContent.frame(maxWidth: 640, maxHeight: .infinity)
        }
    }

    private func immersiveCoverWall(size: CGSize) -> some View {
        let tracks = Array(player.activeQueue.prefix(24))
        let columns = [GridItem(.adaptive(minimum: 92, maximum: 120), spacing: 18)]
        return ScrollView {
            if tracks.isEmpty {
                Text("播放队列为空，先播一首歌再来看封面墙")
                    .foregroundStyle(.white.opacity(0.65)).padding(.top, 40)
            } else {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                        Button { player.playTrack(track) } label: {
                            VStack(spacing: 6) {
                                CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(256)) { Color.white.opacity(0.08) }
                                    .aspectRatio(1, contentMode: .fill)
                                    .frame(width: 104, height: 104)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(track.id == player.currentTrack?.id ? Color.white : .clear, lineWidth: 2.5))
                                    .rotation3DEffect(.degrees(-14), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                                    .shadow(color: .black.opacity(0.5), radius: 12, x: 8, y: 8)
                                Text(track.name).font(.system(size: 12)).foregroundStyle(.white)
                                    .lineLimit(1).frame(width: 104)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("播放 \(track.name)")
                    }
                }
                .padding(.vertical, 16)
            }
        }
    }
    #endif

'''
    patch(view,
          "    private func lyricsPanelSelected(singleColumn: Bool) -> Bool {",
          stage + "    private func lyricsPanelSelected(singleColumn: Bool) -> Bool {",
          "沉浸台四种模式")


def patch_login_fallback(root: pathlib.Path) -> None:
    """短信登录被平台风控拦截（如网易云 -462）时自动降级。

    实情：验证码能发、输码登录被 -462 拦，是网易云服务端风控，插件请求
    本身是正常登录接口（web 表单 + pc 设备标识），宿主/插件改请求头也过不去
    ——弥音同样靠官方网页登录避开 -462。宿主能做的是降级体验：
    ①短信被风控拦时，表单上直接出「改用网页登录」大按钮，一键切过去，
    不用用户自己找分段控件；②记住该平台上次能用的登录方式，下次打开
    直接停在网页登录，不再先撞一次风控。用户手动切换方式也会被记住。"""
    # 1) PlatformQRLogin：风控拦截标记
    qr = root / "Sources/Coda/Core/API/Shared/Platform/PlatformQRLogin.swift"
    patch(qr,
          "    @Published var codeSent = false",
          """    @Published var codeSent = false
    /// 短信登录被平台风控拦截（如网易云 -462）：表单据此出降级按钮。
    @Published var smsBlocked = false""",
          "短信风控拦截标记")

    # 2) PlatformLoginSession：识别风控、记住方式、下次默认
    ls = root / "Sources/Coda/Features/Shared/PlatformLoginSession.swift"
    t = ls.read_text(encoding="utf-8")
    if "smsBlocked" not in t:
        old_login = """        if login.phone.isEmpty, let saved = UserDefaults.standard.string(forKey: "coda.login.phone") {
            login.phone = saved
        }"""
        new_login = old_login + """
        // 上次这个平台短信被风控拦过（或用户手动选过别的方式）：直接停在那方式，
        // 不再先撞一次风控（chenhang748-ai 定制）。
        if let saved = UserDefaults.standard.string(forKey: "coda.login.method.\\(provider.rawValue)"),
           let preferred = PlatformQRLogin.Method(rawValue: saved),
           login.methods.contains(preferred) {
            login.method = preferred
        }"""
        if old_login not in t: raise SystemExit("找不到 PlatformLoginSession.login 锚点（登录降级）")
        t = t.replace(old_login, new_login, 1)
        old_select = """        stopRunner()
        login.cancelForm()
        login.message = nil
        login.method = method"""
        new_select = """        stopRunner()
        login.cancelForm()
        login.message = nil
        login.method = method
        if let provider = attempt?.provider {
            UserDefaults.standard.set(method.rawValue, forKey: "coda.login.method.\\(provider.rawValue)")
        }"""
        if old_select not in t: raise SystemExit("找不到 PlatformLoginSession.select 锚点（登录降级）")
        t = t.replace(old_select, new_select, 1)
        old_catch = """                if !Task.isCancelled {
                    RunLog.error(.account, "\\(provider.name) 登录失败（\\(login.method.rawValue)）：\\(RunLog.describe(error))")
                    Self.report(error.localizedDescription, on: login)
                }"""
        new_catch = """                if !Task.isCancelled {
                    RunLog.error(.account, "\\(provider.name) 登录失败（\\(login.method.rawValue)）：\\(RunLog.describe(error))")
                    let text = error.localizedDescription
                    if login.method == .sms,
                       text.contains("风控") || text.contains("-462") || text.contains("-460") {
                        // 短信被平台风控拦截：标记降级，并记住该平台改用网页/扫码，
                        // 下次打开直接停在能用的方式上。
                        login.smsBlocked = true
                        let fallback: PlatformQRLogin.Method = login.methods.contains(.web) ? .web : .qr
                        UserDefaults.standard.set(fallback.rawValue,
                                                  forKey: "coda.login.method.\\(provider.rawValue)")
                    }
                    Self.report(text, on: login)
                }"""
        if old_catch not in t: raise SystemExit("找不到 PlatformLoginSession.launch 锚点（登录降级）")
        t = t.replace(old_catch, new_catch, 1)
        ls.write_text(t, encoding="utf-8")
    print("  短信风控识别 + 记住登录方式已应用")

    # 3) PlatformLoginSheet：短信表单被拦时出一键降级按钮
    sheet = root / "Sources/Coda/Features/Pages/PlatformLoginSheet.swift"
    patch(sheet,
          """            LoginMessage(text: login.message)
            LoginSubmitButton(title: "登录",""",
          """            LoginMessage(text: login.message)
            if login.smsBlocked, login.methods.contains(.web) {
                LoginSubmitButton(title: "短信被风控拦截，改用网页登录", isBusy: false, isEnabled: !isBusy) {
                    session.select(.web, addsAccount: addsAccount)
                }
            } else if login.smsBlocked, login.methods.contains(.qr) {
                LoginSubmitButton(title: "短信被风控拦截，改用扫码登录", isBusy: false, isEnabled: !isBusy) {
                    session.select(.qr, addsAccount: addsAccount)
                }
            }
            LoginSubmitButton(title: "登录",""",
          "短信被拦一键降级按钮")


def patch_miyin_player(root: pathlib.Path) -> None:
    """弥音风播放页（用户确认效果图后执行）：默认大封面页而非小封面歌词页，
    大封面大圆角居中、封面下两行歌词居中（点开全屏歌词）、歌名歌手左对齐
    +圆形玻璃按钮、细进度条、大播放键、底部四图标、背景海浪随节奏缓动。
    跳转副歌：数据源无副歌时间点，不硬做。沉浸台入口移到左上，
    不再与右上收藏星标重叠。"""
    view = root / "Sources/Coda/Features/Player/NowPlayingView.swift"
    patch(view,
          '    @AppStorage("player.singleColumnLyricsVisible") private var showsSingleColumnLyrics = true',
          '''    @AppStorage("player.singleColumnLyricsVisible") private var showsSingleColumnLyrics = false
    @AppStorage("player.miyinLayoutV1") private var miyinLayoutMigrated = false''',
          "弥音布局默认大封面页")
    patch(view,
          "            .environment(\\.playlistPanelSelected, playlistTrack != nil)",
          """            .environment(\\.playlistPanelSelected, playlistTrack != nil)
            #if os(iOS)
            .onAppear {
                if !miyinLayoutMigrated {
                    showsSingleColumnLyrics = false
                    miyinLayoutMigrated = true
                }
            }
            #endif""",
          "弥音布局一次性迁移")
    patch(view,
          "        var trackHeight: CGFloat { 7 * scale }",
          "        var trackHeight: CGFloat { 4.5 * scale }",
          "弥音细进度条")
    patch(view,
          """        VStack {
            HStack {
                Spacer()
                Button {
                    immersiveStageActive = true""",
          """        VStack {
            HStack {
                Button {
                    immersiveStageActive = true""",
          "沉浸台入口避开收藏")
    patch(view,
          """            }
            Spacer()
        }
        .padding(.top, 54)
        .padding(.trailing, 16)""",
          """                Spacer()
            }
            Spacer()
        }
        .padding(.top, 54)
        .padding(.leading, 16)""",
          "沉浸台入口左上")
    patch(view,
          """            let coverSize = max(0, min(width,
                available.size.height - controlsHeight - iPadMetadataHeight - 32))""",
          """            let coverSize = max(0, min(width,
                available.size.height - controlsHeight - iPadMetadataHeight - 104))""",
          "大封面给两行歌词留位")
    patch(view,
          """                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                NowPlayingTrackInfoRow(""",
          """                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(alignment: .bottom) {
                        MiyinWaveRhythm(playing: player.isPlaying && !reducePlayerMotion)
                            .frame(height: 120)
                            .offset(y: 36)
                    }
                MiyinTwoLineLyrics(cursor: player.lyricsCursor, lyrics: player.lyrics) {
                    showsSingleColumnLyrics = true
                }
                .frame(width: controlsWidth)
                .padding(.top, 6)
                NowPlayingTrackInfoRow(""",
          "封面下两行歌词+海浪律动")
    patch(view,
          """                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(selected ? 0.16 : 0))
                        .padding(3)
                }""",
          """                .background {
                    Circle()
                        .fill(.white.opacity(selected ? 0.22 : 0.10))
                        .padding(2)
                }""",
          "底部圆形玻璃按钮")
    text = view.read_text(encoding="utf-8")
    if "struct MiyinTwoLineLyrics" not in text:
        text += r"""

#if os(iOS)
/// 弥音风：大封面下两行歌词居中，当前行亮白、下一行淡灰；点开全屏歌词。
private struct MiyinTwoLineLyrics: View {
    @ObservedObject var cursor: LyricsCursor
    let lyrics: ParsedLyrics?
    let onTap: () -> Void

    private var lines: [TimedLyricLine] { lyrics?.synchronizedLines ?? [] }
    private var current: String {
        guard let index = cursor.activeIndex, lines.indices.contains(index) else { return "" }
        return lines[index].text
    }
    private var next: String {
        guard let index = cursor.activeIndex, lines.indices.contains(index + 1) else {
            return lines.first?.text ?? ""
        }
        return lines[index + 1].text
    }

    var body: some View {
        VStack(spacing: 5) {
            Text(current.isEmpty ? " " : current)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(next.isEmpty ? " " : next)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .multilineTextAlignment(.center)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityLabel("歌词，点开全屏歌词")
        .animation(.easeInOut(duration: 0.25), value: current)
    }
}

/// 海浪律动：三层正弦波随播放缓动，振幅跟随频谱电平，不抢封面。
private struct MiyinWaveRhythm: View {
    let playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playing)) { context in
            Canvas { canvas, size in
                let time = playing ? context.date.timeIntervalSinceReferenceDate : 0
                let spectrum = AudioSpectrum.shared
                let level = spectrum.isLive ? Double(spectrum.backgroundLevel(at: 2)) : 0
                let accent = SkinStore.shared.skin(.player).accent
                for layer in 0..<3 {
                    let amplitude = (5.0 + level * 16.0) * (1.0 - Double(layer) * 0.25)
                    let baseY = size.height * (0.55 + Double(layer) * 0.16)
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    var x = 0.0
                    while x <= size.width {
                        let phase = x / size.width * .pi * 2.2
                            + time * (0.9 + Double(layer) * 0.35)
                            + Double(layer) * 1.7
                        path.addLine(to: CGPoint(x: x, y: baseY + sin(phase) * amplitude))
                        x += 6
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    canvas.fill(path, with: .color(accent.opacity(0.16 - Double(layer) * 0.045)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
"""
        view.write_text(text, encoding="utf-8")
        print("  弥音两行歌词/海浪视图已追加")

    art = root / "Sources/Coda/Features/Player/NowPlayingPortraitArtwork.swift"
    patch(art,
          "            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))",
          "            .clipShape(RoundedRectangle(cornerRadius: isArtworkPage ? 28 : 12, style: .continuous))",
          "大封面大圆角")

    bar = root / "Sources/Coda/Features/Player/PlayerBar.swift"
    patch(bar,
          """            PlayerPlayPauseButton(isPlaying: player.isPlaying, isLoading: player.showsPlaybackLoading,
                                  size: 40 * glyphScale, width: width / 5, height: height,""",
          """            PlayerPlayPauseButton(isPlaying: player.isPlaying, isLoading: player.showsPlaybackLoading,
                                  size: 54 * glyphScale, width: width / 5, height: height,""",
          "弥音大播放键")

    # 首页紧凑：专属精选大卡缩小（250x334 -> 124x166，一屏看全），预估高度同步
    card = root / "Sources/Coda/Features/Home/FeaturedCard.swift"
    patch(card, "    static let width: CGFloat = 250", "    static let width: CGFloat = 124", "精选卡缩小宽")
    patch(card, "    static let height: CGFloat = 334", "    static let height: CGFloat = 166", "精选卡缩小高")
    home = root / "Sources/Coda/Features/Home/AggregateHomeView.swift"
    patch(home,
          '                            .pageSection(kind: "home-featured", estimatedHeight: 380)',
          '                            .pageSection(kind: "home-featured", estimatedHeight: 212)',
          "精选区预估高度")

    # v7 真机无变化排查：补丁在包内、源码正确，但每版同为 0.1.7 (110)，
    # 覆盖安装无法区分且可能未替换。修法：构建号递增（codemagic.yaml）、
    # 迁移改到 App 启动时执行（不依赖播放页 onAppear）、设置页加可见版本标记。
    app = root / "Sources/iOS&iPadOS/CodaIOSApp.swift"
    patch(app,
          "        RunLog.recordLaunch()",
          """        if !UserDefaults.standard.bool(forKey: "player.miyinLayoutV2") {
            UserDefaults.standard.set(false, forKey: "player.singleColumnLyricsVisible")
            UserDefaults.standard.set(true, forKey: "player.miyinLayoutV2")
        }
        RunLog.recordLaunch()""",
          "弥音布局启动迁移V2")
    settings = root / "Sources/Coda/Features/Pages/SettingsView.swift"
    patch(settings,
          '                SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")',
          '''                SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")
                Text("皮肤版 v15 · 跨平台换源修复")
                    .font(.caption)
                    .foregroundStyle(.secondary)''',
          "皮肤版版本标记")


def patch_home_compact(root: pathlib.Path) -> None:
    """首页紧凑化（用户反馈：不要太拥挤，现在要往下拉很多、左右拉很多）。
    一屏看全主要内容：分区间距收紧、精选卡限量、听歌模式 4 行改 2 行小卡、
    歌单/专辑货架 2 行大卡改 1 行小卡、歌曲/歌手横滑行限量，
    更多内容点分区标题进二级页。问候一行化与直达 4x2 小格在 SkinTheme.swift。"""
    home_layout = root / "Sources/Coda/Features/Home/HomeView.swift"
    patch(home_layout,
          "    static let sectionSpacing = Theme.Spacing.discoverySection",
          "    static let sectionSpacing: CGFloat = 18",
          "首页分区间距收紧")
    patch(home_layout,
          "    static let headerSpacing = Theme.Spacing.component",
          "    static let headerSpacing = Theme.Spacing.small",
          "首页标题间距收紧")
    patch(home_layout,
          "    static let coverSize: CGFloat = Theme.Layout.cardSize",
          "    static let coverSize: CGFloat = 112",
          "首页封面卡小而整齐")

    agg = root / "Sources/Coda/Features/Home/AggregateHomeView.swift"
    patch(agg,
          "                                .pageSection(kind: section.kind, estimatedHeight: 260)",
          "                                .pageSection(kind: section.kind, estimatedHeight: 200)",
          "首页分区预估高度")
    patch(agg,
          "                    ForEach(slots.prefix(visibleCount)) { slot in",
          "                    ForEach(slots.prefix(min(visibleCount, 6))) { slot in",
          "精选卡限量少横滑")
    patch(agg,
          "            HomeCoverShelf(items: playlists, cardWidth: HomeLayout.coverSize) { playlist in",
          "            HomeCoverShelf(items: Array(playlists.prefix(9)), cardWidth: HomeLayout.coverSize, rows: 1) { playlist in",
          "歌单货架一行小卡限量")
    patch(agg,
          "            HomeCoverShelf(items: albums, cardWidth: HomeLayout.coverSize) { album in",
          "            HomeCoverShelf(items: Array(albums.prefix(9)), cardWidth: HomeLayout.coverSize, rows: 1) { album in",
          "专辑货架一行小卡限量")
    patch(agg,
          "                ForEach(artists.prefix(visibleCount)) { artist in",
          "                ForEach(artists.prefix(min(visibleCount, 9))) { artist in",
          "歌手行限量少横滑")
    patch(agg,
          "            MusicTrackPanel(tracks: tracks, scrollsHorizontally: true,",
          "            MusicTrackPanel(tracks: Array(tracks.prefix(9)), scrollsHorizontally: true,",
          "歌曲行限量少横滑")

    scenes = root / "Sources/Coda/Features/Home/QishuiScenesModule.swift"
    patch(scenes,
          "    private static let rows = 4",
          "    private static let rows = 2",
          "听歌模式两行")
    mode_card = root / "Sources/Coda/Features/Home/ListeningModeCard.swift"
    patch(mode_card,
          "    static let side: CGFloat = 104",
          "    static let side: CGFloat = 88",
          "听歌模式卡缩小")


def patch_home_simple(root: pathlib.Path) -> None:
    """简洁版首页（用户确认效果图后彻底改）：只留问候+搜索、4 白卡、
    一行精选、一行歌曲。听歌模式大网格/歌单/专辑/歌手分区从首页移除
    （探索页与二级页仍可达），一屏看全、少下拉少横滑。"""
    agg = root / "Sources/Coda/Features/Home/AggregateHomeView.swift"
    patch(agg,
          """        let sections = homes.flatMap { modules(of: $0, featured: featured) }
        return (0...4).flatMap { group in sections.filter { $0.group == group } }""",
          """        let sections = homes.flatMap { modules(of: $0, featured: featured) }
        let ordered = (0...4).flatMap { group in sections.filter { $0.group == group } }
        // 简洁版：首页只留第一行歌曲（及失败提示），其余分区收进探索/二级页。
        var kept: [AggregateSection] = []
        var keptSongs = false
        for section in ordered {
            switch section.content {
            case .failure:
                kept.append(section)
            case .songs, .loading:
                if !keptSongs { kept.append(section); keptSongs = true }
            case .scenes, .playlists, .albums, .artists:
                break
            }
        }
        return kept""",
          "简洁首页只留一行歌曲")
    patch(agg,
          '            Text("专属精选推荐")',
          '            Text("为你精选")',
          "精选标题简洁化")
    patch(agg,
          "                    ForEach(slots.prefix(min(visibleCount, 6))) { slot in",
          "                    ForEach(slots.prefix(min(visibleCount, 3))) { slot in",
          "精选一行三张")
    home_layout = root / "Sources/Coda/Features/Home/HomeView.swift"
    patch(home_layout,
          "    static let sectionSpacing: CGFloat = 18",
          "    static let sectionSpacing: CGFloat = 24",
          "简洁首页分区留白")


def patch_simple_all(root: pathlib.Path) -> None:
    """整体简洁（用户补充：每个板块都简洁）：全局小卡三列、分区标题变小、
    探索货架一行小卡限量、排行榜预览 5 行、音乐库头缩小、歌单页大封面缩小、
    设置白卡行。功能不删，更多内容点分区标题进二级页。"""
    theme = root / "Sources/Coda/DesignSystem/Theme.swift"
    patch(theme, "        static let cardSize: CGFloat = 178",
          "        static let cardSize: CGFloat = 112", "全局封面卡小而整齐")
    patch(theme, "        static let discoverySection: CGFloat = 32",
          "        static let discoverySection: CGFloat = 24", "探索分区间距收紧")
    patch(theme, "        static let sectionTitle: Font = .title2.weight(.semibold)",
          "        static let sectionTitle: Font = .title3.weight(.semibold)", "分区标题简洁化")
    patch(theme, "        static let detailTitle: Font = .title2.bold()",
          "        static let detailTitle: Font = .title3.bold()", "详情标题简洁化")
    patch(theme, "        static let trackRowHeight: CGFloat = 64",
          "        static let trackRowHeight: CGFloat = 56", "歌曲行简洁化")
    patch(theme, "        static let trackArtworkSize: CGFloat = 48",
          "        static let trackArtworkSize: CGFloat = 44", "歌曲行封面简洁化")

    cards = root / "Sources/Coda/DesignSystem/Cards.swift"
    patch(cards,
          """            ? [GridItem(.flexible(), spacing: Theme.Spacing.component, alignment: .top),
               GridItem(.flexible(), spacing: Theme.Spacing.component, alignment: .top)]""",
          """            ? [GridItem(.flexible(), spacing: Theme.Spacing.control, alignment: .top),
               GridItem(.flexible(), spacing: Theme.Spacing.control, alignment: .top),
               GridItem(.flexible(), spacing: Theme.Spacing.control, alignment: .top)]""",
          "卡片网格三列小卡")
    patch(cards,
          "        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.group) {",
          "        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.component) {",
          "卡片网格行距收紧")

    # 探索：货架一行小卡限量、排行榜预览 5 行、热搜词限量
    shelves = root / "Sources/Coda/Features/Explore/ExploreShelves.swift"
    patch(shelves, '.pageSection(kind: "explore-toplists", estimatedHeight: 620)',
          '.pageSection(kind: "explore-toplists", estimatedHeight: 360)', "探索排行榜区高度")
    patch(shelves, '.pageSection(kind: "explore-category", estimatedHeight: 480)',
          '.pageSection(kind: "explore-category", estimatedHeight: 240)', "探索分类区高度")
    patch(shelves,
          "                HomeCoverShelf(items: model.items, loading: pageLoading, cardWidth: cardWidth) { item in",
          "                HomeCoverShelf(items: Array(model.items.prefix(9)), loading: HorizontalPageLoading(isLoading: model.isLoading), cardWidth: cardWidth, rows: 1) { item in",
          "探索分类一行小卡限量")
    explore = root / "Sources/Coda/Features/Explore/ExploreView.swift"
    patch(explore,
          "            HomeCoverShelf(items: charts, cardWidth: HomeLayout.coverSize) { toplist in",
          "            HomeCoverShelf(items: Array(charts.prefix(9)), cardWidth: HomeLayout.coverSize, rows: 1) { toplist in",
          "排行榜页一行小卡限量")
    home_view = root / "Sources/Coda/Features/Home/HomeView.swift"
    patch(home_view,
          "        chartRowHeight + HomeToplistPreview.headerGap + chartRowHeight * 10 + 9",
          "        chartRowHeight + HomeToplistPreview.headerGap + chartRowHeight * 5 + 4",
          "排行榜预览五行高度")
    patch(home_view,
          "                MusicLibraryLoadingView(rowsPerColumn: 10, scrollsHorizontally: true,",
          "                MusicLibraryLoadingView(rowsPerColumn: 5, scrollsHorizontally: true,",
          "排行榜预览加载五行")
    patch(home_view,
          "                    ForEach(Array(tracks.prefix(10).enumerated()), id: \\.element.id) { index, track in",
          "                    ForEach(Array(tracks.prefix(5).enumerated()), id: \\.element.id) { index, track in",
          "排行榜预览五行")
    search = root / "Sources/Coda/Features/Pages/SearchView.swift"
    patch(search,
          "                searchKeywords = Array(items.filter { $0 != keyword }.prefix(8))",
          "                searchKeywords = Array(items.filter { $0 != keyword }.prefix(5))",
          "热搜词限量")

    # 音乐库：账号头缩小、收藏专辑货架限量
    header = root / "Sources/Coda/Features/Pages/LibraryAccountHeader.swift"
    patch(header, "    static var height: CGFloat { 100 }",
          "    static var height: CGFloat { 72 }", "音乐库账号头简洁化")
    library_sections = root / "Sources/Coda/Features/Shared/AggregateLibrarySections.swift"
    patch(library_sections,
          "            HomeCoverShelf(items: Array(collections.albums.prefix(24)), cardWidth: Theme.Layout.cardSize, rows: 1) { album in",
          "            HomeCoverShelf(items: Array(collections.albums.prefix(9)), cardWidth: Theme.Layout.cardSize, rows: 1) { album in",
          "收藏专辑货架限量")

    # 歌单页：大封面缩小，一屏多看几首歌
    hero = root / "Sources/Coda/Features/Detail/PlaylistDetailHero.swift"
    patch(hero, "        let size = min(availableWidth * 0.68, 300)",
          "        let size = min(availableWidth * 0.52, 220)", "歌单页封面简洁化")
    patch(hero,
          """        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.section)
        .padding(.bottom, bottomPadding)""",
          """        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.component)
        .padding(.bottom, bottomPadding)""",
          "歌单页头部留白收紧")


def patch_distinct_simple(root: pathlib.Path) -> None:
    """各板块特点 distinct 但简洁（用户确认效果图）：首页问候搜索4白卡（已有），
    探索=搜索+热词+排行榜只留2个分类，音乐库=个人收藏每平台限6，
    播放页=沉浸大封面（已有）。一屏主要内容，少下拉少横滑。"""
    shelves = root / "Sources/Coda/Features/Explore/ExploreShelves.swift"
    patch(shelves, "ForEach(catalog.categories) { category in",
          "ForEach(Array(catalog.categories.prefix(2))) { category in",
          "探索只留两个分类少下拉")
    patch(shelves,
          "HomeCoverShelf(items: Array(model.items.prefix(9)), loading: HorizontalPageLoading(isLoading: model.isLoading), cardWidth: cardWidth, rows: 1) { item in",
          "HomeCoverShelf(items: Array(model.items.prefix(6)), loading: HorizontalPageLoading(isLoading: model.isLoading), cardWidth: cardWidth, rows: 1) { item in",
          "探索分类六张少横滑")
    library = root / "Sources/Coda/Features/Shared/AggregateLibrarySections.swift"
    patch(library,
          "HomeCoverShelf(items: entries, cardWidth: Theme.Layout.cardSize, rows: 1) { entry in",
          "HomeCoverShelf(items: Array(entries.prefix(6)), cardWidth: Theme.Layout.cardSize, rows: 1) { entry in",
          "音乐库每平台六张少横滑")
    patch(library,
          "HomeCoverShelf(items: Array(collections.albums.prefix(9)), cardWidth: Theme.Layout.cardSize, rows: 1) { album in",
          "HomeCoverShelf(items: Array(collections.albums.prefix(6)), cardWidth: Theme.Layout.cardSize, rows: 1) { album in",
          "收藏专辑六张少横滑")
    agg = root / "Sources/Coda/Features/Home/AggregateHomeView.swift"
    patch(agg,
          "MusicTrackPanel(tracks: Array(tracks.prefix(9)), scrollsHorizontally: true,",
          "MusicTrackPanel(tracks: Array(tracks.prefix(5)), scrollsHorizontally: true,",
          "首页歌曲五行一屏看全")


def patch_crash_audit(root: pathlib.Path) -> None:
    """全面闪退审计（用户：不止探索一处，交付前检查清楚）。
    同类风险全查：截断货架+分页哨兵、空页/同游标无限拉页、显示截断但
    itemCount 未截断致哨兵常驻、重复 ID、rows=0 除零、空歌曲负高度。"""
    # 1) 通用哨兵防护：同一 count+revision 只拉一次；连续两次拉页无增长
    #    （空页/全重复/显示被截断）就停，直到数据真增长或换货架。
    paging = root / "Sources/Coda/Features/Shared/HorizontalPagingScrollView.swift"
    patch(paging,
          """    @State private var nearEnd = false
    @State private var coordinateSpace = UUID()""",
          """    @State private var nearEnd = false
    @State private var coordinateSpace = UUID()
    // 闪退审计：哨兵常驻视口时（截断货架/空页）禁止无限 loadMore。
    @State private var lastRemoteAttempt: String?
    @State private var attemptsWithoutGrowth = 0
    @State private var countAtLastAttempt = -1""",
          "分页哨兵防死循环状态")
    patch(paging,
          """            nearEnd = false
        }""",
          """            nearEnd = false
            lastRemoteAttempt = nil
            attemptsWithoutGrowth = 0
            countAtLastAttempt = -1
        }""",
          "分页哨兵换货架重置")
    patch(paging,
          """            if paginatesLocally, window.visibleCount(total: itemCount) < itemCount {
                window.advance(total: itemCount)
            } else if loading.hasMore, !loading.isLoading, loading.error == nil {
                await loading.loadMore?()
            }""",
          """            if paginatesLocally, window.visibleCount(total: itemCount) < itemCount {
                window.advance(total: itemCount)
            } else if loading.hasMore, !loading.isLoading, loading.error == nil {
                let attempt = "\\(itemCount)|\\(loading.revision)"
                guard attempt != lastRemoteAttempt else { return }
                if itemCount == countAtLastAttempt {
                    attemptsWithoutGrowth += 1
                    guard attemptsWithoutGrowth <= 2 else { return }
                } else {
                    attemptsWithoutGrowth = 0
                }
                lastRemoteAttempt = attempt
                countAtLastAttempt = itemCount
                await loading.loadMore?()
            }""",
          "分页哨兵无增长熔断")

    # 2) 探索分类模型：空页或游标没前进就终止该平台，防二级页 onAppear 死循环。
    explore_model = root / "Sources/Coda/Features/Explore/AggregateExplore.swift"
    patch(explore_model,
          "            await withTaskGroup(of: (Key, Result<ExplorePage, Error>).self) { group in",
          "            await withTaskGroup(of: (Key, ExploreCursor, Result<ExplorePage, Error>).self) { group in",
          "探索分页带回游标")
    patch(explore_model,
          """                        do { return (key, .success(try await fetch(key.source, cursor))) }
                        catch { return (key, .failure(error)) }""",
          """                        do { return (key, cursor, .success(try await fetch(key.source, cursor))) }
                        catch { return (key, cursor, .failure(error)) }""",
          "探索分页结果带游标")
    patch(explore_model,
          "                for await (key, result) in group {",
          "                for await (key, cursor, result) in group {",
          "探索分页解包游标")
    patch(explore_model,
          """                        rounds[round][key] = page.playlists
                        states[key]?.next = page.next""",
          """                        rounds[round][key] = page.playlists
                        // 空页/游标原地不动 = 没有下一页，防无限拉页闪退。
                        states[key]?.next = (page.playlists.isEmpty || page.next == cursor) ? nil : page.next""",
          "探索空页终止分页")
    # rounds 越界防护：refresh 并发重置后旧 run 的 round 可能不存在。
    patch(explore_model,
          "                        rounds[round][key] = page.playlists",
          "                        if rounds.indices.contains(round) { rounds[round][key] = page.playlists }",
          "探索 rounds 越界防护")

    # 3) 显示截断但 itemCount 未截断：哨兵常驻、本地窗口空转。itemCount 同步截断。
    agg = root / "Sources/Coda/Features/Home/AggregateHomeView.swift"
    patch(agg,
          "            HorizontalPagingScrollView(itemCount: slots.count, resetKey: resetKey,",
          "            HorizontalPagingScrollView(itemCount: min(slots.count, 3), resetKey: resetKey,",
          "精选货架计数同步截断")
    patch(agg,
          "            ProfileDetailCoverShelf(itemCount: artists.count, resetKey: artists.first?.id,",
          "            ProfileDetailCoverShelf(itemCount: min(artists.count, 9), resetKey: artists.first?.id,",
          "歌手货架计数同步截断")

    # 4) HomeCoverShelf rows 防除零/负数。
    shelf = root / "Sources/Coda/Features/Home/HomeCoverShelf.swift"
    patch(shelf,
          "                ForEach(0..<((visibleCount + rows - 1) / rows), id: \\.self) { column in",
          "                ForEach(0..<((visibleCount + max(1, rows) - 1) / max(1, rows)), id: \\.self) { column in",
          "货架 rows 防除零")
    patch(shelf,
          "                        ForEach(column * rows..<min(column * rows + rows, visibleCount), id: \\.self) { card(items[$0]) }",
          "                        ForEach(column * max(1, rows)..<min(column * max(1, rows) + max(1, rows), visibleCount), id: \\.self) { card(items[$0]) }",
          "货架 rows 越界防护")

    # 5) 排行榜预览重复歌曲 ID：ForEach 改偏移 ID，防 SwiftUI 重复 ID 崩溃。
    home_view = root / "Sources/Coda/Features/Home/HomeView.swift"
    patch(home_view,
          "                    ForEach(Array(tracks.prefix(5).enumerated()), id: \\.element.id) { index, track in",
          "                    ForEach(Array(tracks.prefix(5).enumerated()), id: \\.offset) { index, track in",
          "排行榜重复 ID 防护")

    # 6) 音乐库歌单去重：同平台重复歌单致 CardGrid/货架重复 ID。
    library = root / "Sources/Coda/Features/Shared/AggregateLibrarySections.swift"
    patch(library,
          """        let rest = all.filter { !isLiked($0) }
        return all.filter(isLiked) + rest.filter { isCreated($0, on: provider) } + rest.filter { !isCreated($0, on: provider) }""",
          """        let rest = all.filter { !isLiked($0) }
        let ordered = all.filter(isLiked) + rest.filter { isCreated($0, on: provider) } + rest.filter { !isCreated($0, on: provider) }
        var seen = Set<Int>()
        return ordered.filter { seen.insert($0.id).inserted }""",
          "音乐库歌单去重防重复 ID")

    # 7) 空歌曲横滑面板负高度防护。
    panel = root / "Sources/Coda/Features/Shared/TrackListScrollView.swift"
    patch(panel,
          "        let totalHeight = CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) + 2 * panelInset",
          "        let totalHeight = max(0, CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) + 2 * panelInset)",
          "歌曲面板负高度防护")


def patch_cross_source_playback(root: pathlib.Path) -> None:
    """v15 跨平台换源修复（周杰伦《搁浅》波点仅试听、网易云/汽水找不到）。

    根因：①换源只问已登录/游客开启的平台，QQ 未登录就从不被问，
    而周杰伦原版恰在 QQ；②每平台只搜前 10 条，翻唱/Live 排前面时
    原版被截断；③时长差卡 5 秒且无时长直接拒，平台元数据差异误杀；
    ④找不到的结论缓存 10 分钟，登录/更新后仍报旧结果。
    修法：所有未禁用平台都参与换源（搜索无需账号，游客流能播就播，
    不能播把原因报出来）；候选扩到 30 条；时长容差 8 秒，无时长但
    歌名精确+专辑一致时放行（主唱与版本标签门槛不变，防翻唱/Live）；
    无匹配缓存缩到 2 分钟。版权独占且各账号都无权限的歌仍播不了，
    这是平台权限不是匹配问题，提示里会逐平台说明。"""
    resolver = root / "Sources/Coda/Core/Player/AudioSources/AudioSourceResolver.swift"
    patch(resolver,
          "        await MainActor.run { Set(AggregateMode.shared.browsingProviders) }",
          "        await MainActor.run { Set(AggregateMode.shared.order.filter { AggregateMode.shared.isEnabled($0) }) }",
          "换源问全部未禁用平台（含未登录QQ）")
    patch(resolver,
          "            if await source.isAvailable() { usable.append(source) }",
          """            // 平台插件未登录时 getAvailability 可能报未配置，但搜索与
            // 游客播放常可用；已启用的平台一律试，失败原因会报出来。
            let available = await source.isAvailable()
            if source.id.platform != nil || available { usable.append(source) }""",
          "未登录平台不被可用性门槛挡住")
    patch(resolver,
          "        case .noMatch: return 10 * 60",
          "        case .noMatch: return 2 * 60",
          "无匹配缓存缩到2分钟")
    matcher = root / "Sources/Coda/Core/Player/AudioSources/AudioSourceTrackMatcher.swift"
    patch(matcher,
          "    static let candidateLimit = 10",
          "    static let candidateLimit = 30",
          "换源候选扩到30条")
    script = root / "Sources/Coda/Core/Plugins/ScriptAudioSource.swift"
    patch(script,
          '[.string(query.keyword), 10, 0])',
          '[.string(query.keyword), 30, 0])',
          "换源搜索每平台取30条")
    recording = root / "Sources/Coda/Core/Models/RecordingMatcher.swift"
    patch(recording,
          "        static let playback = Policy(durationCap: 5, requiresDuration: true, allowsUncreditedInstrumental: false)",
          "        static let playback = Policy(durationCap: 8, requiresDuration: true, allowsUncreditedInstrumental: false)",
          "换源时长容差放宽到8秒")
    patch(recording,
          """        if policy.requiresDuration, delta == nil { return nil }""",
          """        // 无时长元数据时，歌名精确且专辑一致也可认定同一录音；
        // 主唱与版本标签的门槛在下面照常把关。
        if policy.requiresDuration, delta == nil {
            let albumKey = album.map { RecordingTitle($0).base } ?? ""
            guard match.exact, !albumKey.isEmpty, albumKey == target.album else { return nil }
        }""",
          "无时长但歌名专辑精确时放行")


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
    patch_one_tap_repair(root)
    patch_phone_login_persistence(root)
    patch_login_fallback(root)
    patch_immersive_stage(root)
    patch_miyin_player(root)
    patch_home_compact(root)
    patch_home_simple(root)
    patch_simple_all(root)
    patch_distinct_simple(root)
    patch_crash_audit(root)
    patch_cross_source_playback(root)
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
