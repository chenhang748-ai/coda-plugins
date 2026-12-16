import ActivityKit
import Foundation
import MediaPlayer
import UIKit

// 插件自己的版本标识，收纳页按 "CodaVer|LiveActivity|" 前缀从这里读，改了功能才动它。
let codaLiveVersionMark = "CodaVer|LiveActivity|1.11"

// CodaArtworkCapture.m 里提供的两个函数：直接问 Coda 建好的 MPMediaItemArtwork 要原图。
@_silgen_name("CodaArtworkCapturedImage")
private func codaArtworkCapturedImage(_ side: Double) -> UnsafeMutableRawPointer?

@_silgen_name("CodaArtworkCaptureGeneration")
private func codaArtworkCaptureGeneration() -> Int

/// 宿主进程里的实时活动控制器。
///
/// 不 hook Coda 的 Swift 内部（PlayerService 是纯 Swift 类，没有 ObjC 可见性），
/// 而是每 0.25 秒读一次 MPNowPlayingInfoCenter —— Coda 在播放/暂停/切歌时都会更新它。
/// 封面除了读 nowPlayingInfo，还会用 CodaArtworkCapture 捕到的原图兜底：
/// 歌词插件每次换句都会重写 nowPlayingInfo，回读里不一定还有能用的封面对象。
@available(iOS 16.2, *)
@MainActor
final class CodaLiveActivityController {
    static let shared = CodaLiveActivityController()

    private var activity: Activity<CodaPluginsActivityAttributesV2>?
    private var timer: Timer?
    private var lastTitle = ""
    private var lastSubtitle = ""
    private var lastPlaying = false
    private var lastArtworkBase64: String?
    private var pushedArtworkBase64: String?
    private var pushedDuration: Double = -1
    private var pushedElapsed: Double = 0
    private var pushedTimestamp = Date()
    private var artworkTick = 0
    private var emptyTicks = 0
    private var started = false
    private var wavePhase = 0
    private var tickCount = 0
    private var loved = false
    private var lastPushedLoved: Bool?
    private var pendingState: CodaPluginsActivityAttributesV2.ContentState?
    private var pendingCritical = false
    private var isUpdating = false
    private var lastUpdateStart = Date.distantPast
    private let lyricLoader = CodaLyricBatchLoader()
    private var currentLyricTimes: [Double]?
    private var currentLyricTexts: [String]?
    private var currentLyricKey = ""
    private var queuedLyricKey = ""

    // 封面跟踪：
    // - 歌曲身份用「专辑 + 时长」判断（歌词插件会不停改 title / artist，不能用它们）；
    // - 换歌后必须等 Coda 建出新的 MPMediaItemArtwork（或 nowPlayingInfo 里已经有封面）才认封面，
    //   避免新歌还没加载完时把上一首的封面顶上去；
    // - 歌词每换一行 title 都会变，但封面不动，不能跟着清空。
    private var lastTrackKey = ""
    private var acceptedArtworkGen = 0
    private var artworkReady = false
    private var lastFetchedGen = -1
    private var lastLoggedArtworkState = ""

    private init() {}

    // MARK: - 生命周期

    nonisolated static func registerObservers() {
        let center = NotificationCenter.default
        let handler: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in
                CodaLiveActivityController.shared.startIfNeeded()
            }
        }
        center.addObserver(forName: UIApplication.didFinishLaunchingNotification,
                           object: nil, queue: .main, using: handler)
        center.addObserver(forName: UIApplication.didBecomeActiveNotification,
                           object: nil, queue: .main, using: handler)
        // 正常退出 App 时收起卡片；被系统/用户上滑强杀时 iOS 不给进程执行机会，
        // 无法在那一刻主动 end，这是 ActivityKit 的系统限制。
        center.addObserver(forName: UIApplication.willTerminateNotification,
                           object: nil, queue: .main) { _ in
            Task { @MainActor in
                CodaLiveActivityController.shared.end()
            }
        }
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        guard CodaLiveActivityConfig.enabled else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            NSLog("[CodaPlugins/LiveActivity] 系统未开启实时活动")
            return
        }
        // 上次进程留下的同款活动直接接过来继续用，避免锁屏上出现两张卡。
        if activity == nil, let existing = Activity<CodaPluginsActivityAttributesV2>.activities.first {
            activity = existing
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in
                CodaLiveActivityController.shared.tick()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
        tick()
        NSLog("[CodaPlugins/LiveActivity] 已启动 %@", codaLiveVersionMark)
    }

    // MARK: - 同步 now-playing

    private func tick() {
        guard CodaLiveActivityConfig.enabled else {
            end()
            return
        }
        tickCount += 1
        let center = MPNowPlayingInfoCenter.default()
        let info = center.nowPlayingInfo
        let rawTitle = (info?[MPMediaItemPropertyTitle] as? String) ?? ""
        let rawSubtitle = (info?[MPMediaItemPropertyArtist] as? String) ?? ""
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = rawSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let rate = (info?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue ?? 0
        // 暂停判定：优先看系统的 playbackState，暂停/停止都算没在播；
        // 避免歌词插件回写 nowPlayingInfo 时残留的 playbackRate 让卡片以为还在播、进度条继续走。
        let playbackState = center.playbackState
        let playing: Bool
        if playbackState == .paused || playbackState == .stopped {
            playing = false
        } else {
            playing = rate > 0.01
        }

        guard !title.isEmpty else {
            emptyTicks += 1
            if emptyTicks >= 30 { end() }
            return
        }
        emptyTicks = 0

        let shownSubtitle = subtitle.isEmpty ? "Coda" : subtitle
        let titleChanged = title != lastTitle
        let duration = (info?[MPMediaItemPropertyPlaybackDuration] as? NSNumber)?.doubleValue ?? 0
        let elapsed = (info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? NSNumber)?.doubleValue ?? 0
        let album = (info?[MPMediaItemPropertyAlbumTitle] as? String) ?? ""
        let nowLoved = CodaLiveFavoriteStore.isLoved()
        if nowLoved != loved {
            loved = nowLoved
        }

        // —— 歌曲身份：专辑 + 时长 ——
        let trackKey = "\(album)|\(Int(duration.rounded()))"
        let trackChanged = trackKey != lastTrackKey
        if trackChanged {
            lastTrackKey = trackKey
            lastArtworkBase64 = nil
            artworkReady = false
            lastFetchedGen = -1
            lyricLoader.reset()
            currentLyricTimes = nil
            currentLyricTexts = nil
            currentLyricKey = ""
            queuedLyricKey = ""
        }

        // —— 封面 ——
        let gen = Int(codaArtworkCaptureGeneration())
        let hasInfoArtwork = (info?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork) != nil
        if gen > acceptedArtworkGen || hasInfoArtwork {
            acceptedArtworkGen = gen
            artworkReady = true
        }

        artworkTick += 1
        if artworkReady && (lastArtworkBase64 == nil || gen != lastFetchedGen) {
            if let artwork = Self.artworkBase64(from: info) {
                lastArtworkBase64 = artwork
                lastFetchedGen = gen
            }
        }

        let artworkState = lastArtworkBase64 == nil ? "无" : "有"
        if artworkState != lastLoggedArtworkState {
            lastLoggedArtworkState = artworkState
            NSLog("[CodaPlugins/LiveActivity] 封面=%@ ready=%@ gen=%ld",
                  artworkState, artworkReady ? "是" : "否", gen)
        }

        // 从歌词插件缓存里取一段连续歌词（约 6 句）随状态下发，卡片本地按进度切句。
        // 这样宿主每 ~15-20 秒才需要更新一次 ActivityKit，不会每句歌词都 update 被系统限流。
        let batch = lyricLoader.batch(trackKey: trackKey, title: title,
                                      subtitle: shownSubtitle, elapsed: elapsed)
        currentLyricTimes = batch?.times
        currentLyricTexts = batch?.texts
        currentLyricKey = {
            guard let batch else { return "" }
            let times = batch.times.map { String(format: "%.2f", $0) }.joined(separator: ",")
            return times + "|" + batch.texts.joined(separator: "\u{1F}")
        }()
        let hasLyricBatch = currentLyricTexts != nil

        if activity == nil {
            request(title: title, subtitle: shownSubtitle, playing: playing,
                    duration: duration, elapsed: elapsed)
            queuedLyricKey = currentLyricKey
            return
        }

        // 只推真正变化的内容。刷新策略：
        // 1) 切歌 / 播放暂停 / 收藏 / 拖动进度 / 封面变化属于关键事件，立即更新；
        // 2) 有歌词批次时逐句换 title 完全在卡片本地完成；没有批次才退回推 title；
        // 3) 去掉 15 秒定时兜底（进度条和声纹已由卡片本地 TimelineView 驱动）；
        // 4) 轮询 0.25 秒，关键事件低延迟，普通更新仍保持 0.75 秒最小间隔。
        let expectedElapsed: Double = {
            guard pushedElapsed > 0 || pushedTimestamp.timeIntervalSince1970 > 0 else { return elapsed }
            let advance = lastPlaying ? Date().timeIntervalSince(pushedTimestamp) : 0
            return pushedElapsed + max(0, advance)
        }()
        let seeked = abs(elapsed - expectedElapsed) > 2.5 && duration > 0.5
        let artChanged = lastArtworkBase64 != pushedArtworkBase64
        let loveChanged = loved != lastPushedLoved
        let durationChanged = abs(duration - pushedDuration) > 0.5
        let subtitleChanged = shownSubtitle != lastSubtitle
        let critical = trackChanged || playing != lastPlaying
            || artChanged || loveChanged || durationChanged || seeked
        let lyricBlockChanged = currentLyricKey != queuedLyricKey
        // 有歌词批次时，逐句换 title 由卡片本地处理，不再触发 ActivityKit 更新；
        // 没有批次（缓存不可用）才退回用 title 变化推送。
        let titleNeedsUpdate = !hasLyricBatch && titleChanged
        let changed = lyricBlockChanged || titleNeedsUpdate || subtitleChanged || critical
        if changed {
            update(title: title, subtitle: shownSubtitle, playing: playing,
                   duration: duration, elapsed: elapsed, critical: critical || lyricBlockChanged)
        }
    }

    // MARK: - ActivityKit

    /// 封面优先用捕到的 Coda 封面原图（方形），取不到再读 nowPlayingInfo。
    private static func artworkImage(from info: [String: Any]?) -> UIImage? {
        if let raw = codaArtworkCapturedImage(1024) {
            let image = Unmanaged<UIImage>.fromOpaque(raw).takeUnretainedValue()
            if image.size.width > 0, image.size.height > 0 { return image }
        }
        if let artwork = info?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork {
            let requests: [CGSize] = [CGSize(width: 48, height: 48),
                                      CGSize(width: 256, height: 256),
                                      CGSize(width: 512, height: 512),
                                      CGSize(width: 1024, height: 1024)]
            for size in requests {
                if let got = artwork.image(at: size), got.size.width > 0, got.size.height > 0 {
                    return got
                }
            }
        }
        return nil
    }

    /// 把封面裁成正方形再压成小 JPEG，base64 后传给卡片。
    /// 卡片状态上限约 4KB：现在还要塞一小批歌词时间轴，封面 base64 限制到 2600 字符，
    /// 从 128px 起逐档缩图降质，保证整个状态不会被系统判超限丢掉。
    private static func artworkBase64(from info: [String: Any]?) -> String? {
        guard let source = artworkImage(from: info) else { return nil }
        let sides: [CGFloat] = [128, 112, 96, 84, 72, 64, 56, 48]
        let qualities: [CGFloat] = [0.5, 0.4, 0.32, 0.25, 0.18, 0.12]
        for side in sides {
            let target = square(source, side: side)
            for quality in qualities {
                guard let data = target.jpegData(compressionQuality: quality) else { continue }
                let encoded = data.base64EncodedString()
                if encoded.count <= 2_600 { return encoded }
            }
        }
        return nil
    }

    /// 裁成正方形并缩到 side×side，避免把 1024 的大图直接编码。
    private static func square(_ image: UIImage, side: CGFloat) -> UIImage {
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = true
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            let from = image.size
            guard from.width > 0, from.height > 0 else { return }
            let scale = max(size.width / from.width, size.height / from.height)
            let draw = CGRect(x: (size.width - from.width * scale) / 2,
                              y: (size.height - from.height * scale) / 2,
                              width: from.width * scale,
                              height: from.height * scale)
            image.draw(in: draw)
        }
    }

    private func state(title: String, subtitle: String, playing: Bool,
                       duration: Double, elapsed: Double) -> CodaPluginsActivityAttributesV2.ContentState {
        CodaPluginsActivityAttributesV2.ContentState(
            title: title,
            subtitle: subtitle,
            isPlaying: playing,
            artworkBase64: lastArtworkBase64,
            duration: duration,
            elapsed: elapsed,
            timestamp: Date(),
            wavePhase: wavePhase,
            isLoved: loved,
            lyricTimes: currentLyricTimes,
            lyricTexts: currentLyricTexts
        )
    }

    private func request(title: String, subtitle: String, playing: Bool,
                         duration: Double, elapsed: Double) {
        let attributes = CodaPluginsActivityAttributesV2(appName: "Coda")
        let content = ActivityContent(
            state: state(title: title, subtitle: subtitle, playing: playing,
                         duration: duration, elapsed: elapsed),
            staleDate: nil
        )
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            lastTitle = title
            lastSubtitle = subtitle
            lastPlaying = playing
            pushedArtworkBase64 = lastArtworkBase64
            pushedDuration = duration
            pushedElapsed = elapsed
            pushedTimestamp = Date()
            lastPushedLoved = loved
            queuedLyricKey = currentLyricKey
            NSLog("[CodaPlugins/LiveActivity] 已创建实时活动：%@ 歌词批次=%lu句",
                  title, (unsigned long)(currentLyricTexts?.count ?? 0))
        } catch {
            activity = nil
            NSLog("[CodaPlugins/LiveActivity] 创建失败：%@", error.localizedDescription)
        }
    }

    /// 把状态送入发送队列。`critical` 为 true 时立即发（仅与上一次发送保持
    /// 0.2 秒最小间隔）；普通更新最大 0.75 秒发一次，期间只保留最新状态。
    private func update(title: String, subtitle: String, playing: Bool,
                        duration: Double, elapsed: Double, critical: Bool) {
        guard activity != nil else { return }
        lastTitle = title
        lastSubtitle = subtitle
        lastPlaying = playing
        pushedArtworkBase64 = lastArtworkBase64
        pushedDuration = duration
        pushedElapsed = elapsed
        pushedTimestamp = Date()
        lastPushedLoved = loved
        var contentState = state(title: title, subtitle: subtitle, playing: playing,
                                 duration: duration, elapsed: elapsed)
        // 卡片状态整包不能超过 4KB（留 100 字节余量）：超了宁可不带封面，也别让整次更新被系统丢掉。
        if let encoded = try? JSONEncoder().encode(contentState), encoded.count > 3_900 {
            contentState.artworkBase64 = nil
        }
        queuedLyricKey = currentLyricKey
        pendingState = contentState
        if critical { pendingCritical = true }
        guard !isUpdating else { return }
        isUpdating = true
        Task { @MainActor in
            while let next = self.pendingState {
                guard let activity = self.activity else { break }
                let isCritical = self.pendingCritical
                let minGap: TimeInterval = isCritical ? 0.2 : 0.75
                let since = Date().timeIntervalSince(self.lastUpdateStart)
                if since < minGap {
                    let nanos = UInt64((minGap - since) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: nanos)
                    continue
                }
                self.pendingState = nil
                self.pendingCritical = false
                self.lastUpdateStart = Date()
                await activity.update(ActivityContent(state: next, staleDate: nil))
            }
            self.isUpdating = false
        }
    }

    private func end() {
        guard activity != nil || !Activity<CodaPluginsActivityAttributesV2>.activities.isEmpty else { return }
        lastTitle = ""
        lastSubtitle = ""
        lastPlaying = false
        lastTrackKey = ""
        lastArtworkBase64 = nil
        pushedArtworkBase64 = nil
        pushedDuration = -1
        pushedElapsed = 0
        pushedTimestamp = Date()
        pendingState = nil
        pendingCritical = false
        lyricLoader.reset()
        currentLyricTimes = nil
        currentLyricTexts = nil
        currentLyricKey = ""
        queuedLyricKey = ""
        artworkReady = false
        if let activity {
            self.activity = nil
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        for leftover in Activity<CodaPluginsActivityAttributesV2>.activities {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
    }
}

/// 读取 Documents/CodaPlugins.plist 里的 LiveActivityEnabled，默认开启。
enum CodaLiveActivityConfig {
    static var enabled: Bool {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return true
        }
        let path = documents.appendingPathComponent("CodaPlugins.plist")
        guard let data = try? Data(contentsOf: path),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return true
        }
        if let off = dict["LiveActivityDisabled"] {
            if let number = off as? NSNumber, number.boolValue { return false }
            if let string = off as? String, (string as NSString).boolValue { return false }
        }
        guard let value = dict["LiveActivityEnabled"] else { return true }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String { return (string as NSString).boolValue }
        return true
    }
}

/// dyld 加载 dylib 时由 Bootstrap.c 调用。
@_cdecl("CodaLiveActivityBootstrap")
public func CodaLiveActivityBootstrap() {
    if #available(iOS 16.2, *) {
        CodaLiveActivityController.registerObservers()
    }
}
