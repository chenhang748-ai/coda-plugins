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

/// 收藏星标只用插件自己的开关（写 Documents/CodaPlugins.plist 的 LiveActivityLoved），
/// 宿主控制器下一拍读到后把状态推给卡片，星标变实心；不碰 Coda 的曲库数据。
enum CodaLiveFavoriteStore {
    private static var plistURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CodaPlugins.plist")
    }

    static func isLoved() -> Bool {
        guard let url = plistURL,
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else { return false }
        if let n = dict["LiveActivityLoved"] as? NSNumber { return n.boolValue }
        if let s = dict["LiveActivityLoved"] as? String { return (s as NSString).boolValue }
        return false
    }

    @discardableResult
    static func toggle() -> Bool {
        guard let url = plistURL else { return false }
        var dict: [String: Any] = [:]
        if let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let existing = plist as? [String: Any] {
            dict = existing
        }
        let next = !isLoved()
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
