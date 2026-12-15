import ActivityKit
import Foundation
import MediaPlayer
import UIKit

// 插件自己的版本标识，收纳页按 "CodaVer|LiveActivity|" 前缀从这里读，改了功能才动它。
let codaLiveVersionMark = "CodaVer|LiveActivity|1.2"

/// 宿主进程里的实时活动控制器。
///
/// 不 hook Coda 的 Swift 内部（PlayerService 是纯 Swift 类，没有 ObjC 可见性），
/// 而是每秒读一次 MPNowPlayingInfoCenter —— Coda 在播放/暂停/切歌时都会更新它。
/// 这样插件与 App 版本解耦，官方 0.1.6 / 0.1.7 / fork 版都能用。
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
    private var artworkTick = 0
    private var emptyTicks = 0
    private var started = false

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
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        guard CodaLiveActivityConfig.enabled else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            NSLog("[CodaPlugins/LiveActivity] 系统未开启实时活动")
            return
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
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
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        let rawTitle = (info?[MPMediaItemPropertyTitle] as? String) ?? ""
        let rawSubtitle = (info?[MPMediaItemPropertyArtist] as? String) ?? ""
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = rawSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let rate = (info?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue ?? 0
        let playing = rate > 0.01

        guard !title.isEmpty else {
            emptyTicks += 1
            if emptyTicks >= 15 { end() }
            return
        }
        emptyTicks = 0

        let shownSubtitle = subtitle.isEmpty ? "Coda" : subtitle
        let titleChanged = title != lastTitle

        // 封面：还没有就每秒重试，已经有了就每 3 秒刷一次（换歌时立刻重取）。
        // 以前只在「标题变了」时取一次，首次拿不到就一直是音符图标。
        artworkTick += 1
        if titleChanged || lastArtworkBase64 == nil || artworkTick % 3 == 0 {
            if let artwork = Self.artworkBase64(from: info) {
                lastArtworkBase64 = artwork
            } else if titleChanged {
                lastArtworkBase64 = nil
            }
        }

        let duration = (info?[MPMediaItemPropertyPlaybackDuration] as? NSNumber)?.doubleValue ?? 0
        let elapsed = (info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? NSNumber)?.doubleValue ?? 0

        if activity == nil {
            request(title: title, subtitle: shownSubtitle, playing: playing,
                    duration: duration, elapsed: elapsed)
            return
        }

        let changed = titleChanged
            || shownSubtitle != lastSubtitle
            || playing != lastPlaying
            || lastArtworkBase64 != pushedArtworkBase64
        if changed {
            update(title: title, subtitle: shownSubtitle, playing: playing,
                   duration: duration, elapsed: elapsed)
        }
    }

    // MARK: - ActivityKit

    /// 把 now-playing 的封面压成 48×48 JPEG，再 base64 传给卡片。
    /// 卡片内容有 4KB 左右的限制，所以先按质量 0.5 压；还是太长就再降一档。
    private static func artworkBase64(from info: [String: Any]?) -> String? {
        guard let artwork = info?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork else { return nil }
        // 有的 requestHandler 只认某些尺寸，小图要不到就换大图再缩。
        let requests: [CGSize] = [CGSize(width: 48, height: 48),
                                  CGSize(width: 256, height: 256),
                                  CGSize(width: 1024, height: 1024)]
        var image: UIImage?
        for size in requests {
            if let got = artwork.image(at: size) {
                image = got
                break
            }
        }
        guard let source = image else { return nil }
        let target = CodaLiveActivityController.square(source, side: 48)
        for quality in [0.5, 0.35, 0.25] as [CGFloat] {
            guard let data = target.jpegData(compressionQuality: quality) else { continue }
            let encoded = data.base64EncodedString()
            if encoded.count <= 2_600 { return encoded }
        }
        return nil
    }

    /// 裁成正方形并缩到 side×side，避免把 1024 的大图直接编码。
    private static func square(_ image: UIImage, side: CGFloat) -> UIImage {
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = true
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
            timestamp: Date()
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
            NSLog("[CodaPlugins/LiveActivity] 已创建实时活动：%@", title)
        } catch {
            activity = nil
            NSLog("[CodaPlugins/LiveActivity] 创建失败：%@", error.localizedDescription)
        }
    }

    private func update(title: String, subtitle: String, playing: Bool,
                        duration: Double, elapsed: Double) {
        guard let activity else { return }
        lastTitle = title
        lastSubtitle = subtitle
        lastPlaying = playing
        pushedArtworkBase64 = lastArtworkBase64
        let content = ActivityContent(
            state: state(title: title, subtitle: subtitle, playing: playing,
                         duration: duration, elapsed: elapsed),
            staleDate: nil
        )
        Task {
            await activity.update(content)
        }
    }

    private func end() {
        guard activity != nil || !Activity<CodaPluginsActivityAttributesV2>.activities.isEmpty else { return }
        lastTitle = ""
        lastSubtitle = ""
        lastPlaying = false
        pushedArtworkBase64 = nil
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
