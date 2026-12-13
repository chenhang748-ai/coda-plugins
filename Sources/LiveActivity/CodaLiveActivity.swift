import ActivityKit
import Foundation
import MediaPlayer
import UIKit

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
        NSLog("[CodaPlugins/LiveActivity] 已启动")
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
        if activity == nil {
            request(title: title, subtitle: shownSubtitle, playing: playing)
        } else if title != lastTitle || shownSubtitle != lastSubtitle || playing != lastPlaying {
            update(title: title, subtitle: shownSubtitle, playing: playing)
        }
    }

    // MARK: - ActivityKit

    private func request(title: String, subtitle: String, playing: Bool) {
        let attributes = CodaPluginsActivityAttributesV2(appName: "Coda")
        let content = ActivityContent(
            state: CodaPluginsActivityAttributesV2.ContentState(title: title, subtitle: subtitle, isPlaying: playing),
            staleDate: nil
        )
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            lastTitle = title
            lastSubtitle = subtitle
            lastPlaying = playing
            NSLog("[CodaPlugins/LiveActivity] 已创建实时活动：%@", title)
        } catch {
            activity = nil
            NSLog("[CodaPlugins/LiveActivity] 创建失败：%@", error.localizedDescription)
        }
    }

    private func update(title: String, subtitle: String, playing: Bool) {
        guard let activity else { return }
        lastTitle = title
        lastSubtitle = subtitle
        lastPlaying = playing
        let content = ActivityContent(
            state: CodaPluginsActivityAttributesV2.ContentState(title: title, subtitle: subtitle, isPlaying: playing),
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
