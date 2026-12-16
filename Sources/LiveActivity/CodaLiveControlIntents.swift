import AppIntents
import Foundation
import MediaPlayer

// 实时活动卡片 / 灵动岛上的切歌按钮。
//
// 这个文件同时编进两处（module 名都是 CodaPluginsLiveActivityV2）：
//   1. appex（CodaPluginsLiveActivity）：锁屏卡片和灵动岛渲染按钮时用它；
//   2. 宿主里的 CodaLiveActivity.dylib：系统按 LiveActivityIntent 的约定
//      把动作放回 App 进程执行时，能按同一个类型名找到实现。
//
// 真正切歌走 MediaRemote：4 = 下一首，5 = 上一首，2 = 播放/暂停切换。
// Coda 0.1.7 在 MPRemoteCommandCenter 里注册了 nextTrack / previousTrack /
// togglePlayPause，命令由系统转交给它，和锁屏自带卡片上的按钮同一条路。

private typealias CodaMRSendCommandFn = @convention(c) (Int32, CFDictionary?) -> UInt8
private typealias CodaMRSetCanBeNowPlayingFn = @convention(c) (UInt8) -> Void

private enum CodaMediaRemote {
    private static let handle: UnsafeMutableRawPointer? = {
        let candidates = [
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            "/usr/lib/libMediaRemote.dylib",
        ]
        for path in candidates {
            if let h = dlopen(path, RTLD_NOW) { return h }
        }
        return nil
    }()

    private static let sendCommand: CodaMRSendCommandFn? = {
        guard let handle, let sym = dlsym(handle, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(sym, to: CodaMRSendCommandFn.self)
    }()

    private static let setCanBeNowPlaying: CodaMRSetCanBeNowPlayingFn? = {
        guard let handle, let sym = dlsym(handle, "MRMediaRemoteSetCanBeNowPlayingApplication") else { return nil }
        return unsafeBitCast(sym, to: CodaMRSetCanBeNowPlayingFn.self)
    }()

    /// 0=播放 1=暂停 2=播放/暂停 4=下一首 5=上一首。
    @discardableResult
    static func perform(_ command: Int32) -> Bool {
        // 让系统把命令交给 Coda（now-playing 应用），而不是别的播放器。
        setCanBeNowPlaying?(1)
        guard let sendCommand else {
            NSLog("[CodaPlugins/Intents] MediaRemote 不可用")
            return false
        }
        let ok = sendCommand(command, nil) != 0
        NSLog("[CodaPlugins/Intents] 媒体命令 %d -> %@", command, ok ? "已发送" : "失败")
        return ok
    }
}

@available(iOS 17.0, *)
public struct CodaLivePreviousIntent: LiveActivityIntent {
    public init() {}

    public static let title: LocalizedStringResource = "上一首"
    public static let description = IntentDescription("切到 Coda 当前队列的上一首。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        CodaMediaRemote.perform(5)
        return .result()
    }
}

@available(iOS 17.0, *)
public struct CodaLiveNextIntent: LiveActivityIntent {
    public init() {}

    public static let title: LocalizedStringResource = "下一首"
    public static let description = IntentDescription("切到 Coda 当前队列的下一首。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        CodaMediaRemote.perform(4)
        return .result()
    }
}

@available(iOS 17.0, *)
public struct CodaLiveTogglePlayIntent: LiveActivityIntent {
    public init() {}

    public static let title: LocalizedStringResource = "播放/暂停"
    public static let description = IntentDescription("在 Coda 里切换播放与暂停。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        CodaMediaRemote.perform(2)
        return .result()
    }
}

/// 隔空播放（AirPlay）：打开宿主并弹出系统播放设备选择面板。
@available(iOS 17.0, *)
public struct CodaLiveAirPlayIntent: LiveActivityIntent {
    public init() {}

    public static let title: LocalizedStringResource = "隔空播放"
    public static let description = IntentDescription("选择 Coda 的隔空播放输出设备。")
    public static let openAppWhenRun: Bool = true

    public func perform() async throws -> some IntentResult {
        CodaLiveBridgeProxy.presentAirPlay()
        return .result()
    }
}

@_silgen_name("CodaHostBridgeLikeState")
private func codaHostBridgeLikeState(_ known: UnsafeMutablePointer<Bool>?) -> Bool

@_silgen_name("CodaHostBridgeToggleLike")
private func codaHostBridgeToggleLike() -> Bool

@_silgen_name("CodaHostBridgePresentAirPlay")
private func codaHostBridgePresentAirPlay() -> Bool

/// 卡片上的收藏按钮：通过宿主里编译的 CodaLiveBridge 真正调用 Coda 的
/// AccountStore.toggleLike，写进平台「我喜欢的音乐」，不是本地假开关。
enum CodaLiveBridgeProxy {
    static func likeState() -> Bool? {
        var known = false
        let value = withUnsafeMutablePointer(to: &known) { pointer in
            codaHostBridgeLikeState(pointer)
        }
        return known ? value : nil
    }

    @discardableResult
    static func toggleLike() -> Bool {
        codaHostBridgeToggleLike()
    }

    @discardableResult
    static func presentAirPlay() -> Bool {
        codaHostBridgePresentAirPlay()
    }
}

enum CodaLiveFavoriteStore {
    /// 优先读 Coda 曲库里的真实收藏状态；桥不可用时才退回旧本地开关。
    static func isLoved() -> Bool {
        if let state = CodaLiveBridgeProxy.likeState() { return state }
        return localLoved()
    }

    @discardableResult
    static func toggle() -> Bool {
        if CodaLiveBridgeProxy.toggleLike() {
            // 乐观返回翻转值，真正状态由宿主下一拍读到后刷新。
            return !localLoved()
        }
        // 扩展进程里拿不到宿主主程序里的 CodaLiveBridge；发 Darwin 通知让
        // CodaLiveActivity.dylib 在宿主进程内调用 AccountStore.toggleLike，
        // 这样收藏才真正写进 Coda 的「我喜欢的音乐」，而不是改扩展沙盒里的本地值。
        codaPostDarwinNotification("com.lanrenwanji.coda.toggleLike")
        return !localLoved()
    }

    private static func codaPostDarwinNotification(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center,
                                             CFNotificationName(name as CFString),
                                             nil, nil, true)
    }

    private static var plistURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CodaPlugins.plist")
    }

    private static func localLoved() -> Bool {
        guard let url = plistURL,
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else { return false }
        if let n = dict["LiveActivityLoved"] as? NSNumber { return n.boolValue }
        if let s = dict["LiveActivityLoved"] as? String { return (s as NSString).boolValue }
        return false
    }

    @discardableResult
    private static func toggleLocal() -> Bool {
        guard let url = plistURL else { return false }
        var dict: [String: Any] = [:]
        if let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let existing = plist as? [String: Any] {
            dict = existing
        }
        let next = !localLoved()
        dict["LiveActivityLoved"] = NSNumber(value: next)
        if let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) {
            try? data.write(to: url, options: .atomic)
        }
        return next
    }
}

@available(iOS 17.0, *)
public struct CodaLiveFavoriteIntent: LiveActivityIntent {
    public init() {}

    public static let title: LocalizedStringResource = "收藏"
    public static let description = IntentDescription("切换实时活动卡片上的收藏星标。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        CodaLiveFavoriteStore.toggle()
        return .result()
    }
}

@available(iOS 17.0, *)
public struct CodaLiveOpenIntent: LiveActivityIntent {
    public init() {}

    public static let title: LocalizedStringResource = "打开 Coda"
    public static let description = IntentDescription("打开 Coda 并进入正在播放页。")
    public static let openAppWhenRun: Bool = true

    public func perform() async throws -> some IntentResult {
        return .result()
    }
}
