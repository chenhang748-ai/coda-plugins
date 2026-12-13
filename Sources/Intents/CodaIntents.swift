//
//  CodaIntents.swift
//  Coda 插件合集 · 快捷指令 / 上车自动播放
//
//  纯 dylib 版本的 App Intents：把官方 Coda 的三个「播放 / 暂停 / 播放暂停」
//  动作补回来，系统后台执行、不亮屏。
//
//  原理：App Intents 的动作清单来自 App 包里的
//  `Metadata.appintents/extract.actionsdata`（构建期由 appintentsmetadataprocessor
//  生成的 JSON）。注入时我们把这个文件放进 App 包，里面的 mangledTypeName
//  指向本 dylib 里的类型；系统执行动作时用 _typeByName 在进程内查找类型，
//  dylib 随主程序一起加载，于是能找到。
//
//  动作本体不碰 Coda 的 Swift 内部类型（PlayerService 是纯 Swift，ObjC 运行时
//  够不着），走系统层：MediaRemote 发播放命令，由 Coda 自己的远程命令处理器
//  响应，进而恢复播放。
//

import Foundation
import AppIntents
import MediaPlayer
import AVFoundation
import UIKit

// MARK: - MediaRemote 桥

/// `MRMediaRemoteSendCommand(command, options)`，command：0=play 1=pause 2=toggle。
private typealias MRMediaRemoteSendCommandFn = @convention(c) (Int32, CFDictionary?) -> UInt8
private typealias MRMediaRemoteSetCanBeNowPlayingFn = @convention(c) (UInt8) -> Void

enum MRCommand: Int32 {
    case play = 0
    case pause = 1
    case togglePlayPause = 2
}

final class MediaRemoteBridge {
    static let shared = MediaRemoteBridge()

    private var sendCommand: MRMediaRemoteSendCommandFn?
    private var setCanBeNowPlaying: MRMediaRemoteSetCanBeNowPlayingFn?

    private init() {
        let candidates = [
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            "/usr/lib/libMediaRemote.dylib",
        ]
        var handle: UnsafeMutableRawPointer?
        for path in candidates where handle == nil {
            handle = dlopen(path, RTLD_NOW)
        }
        guard let image = handle else {
            NSLog("[CodaIntents] MediaRemote 加载失败")
            return
        }
        if let sym = dlsym(image, "MRMediaRemoteSendCommand") {
            sendCommand = unsafeBitCast(sym, to: MRMediaRemoteSendCommandFn.self)
        }
        if let sym = dlsym(image, "MRMediaRemoteSetCanBeNowPlayingApplication") {
            setCanBeNowPlaying = unsafeBitCast(sym, to: MRMediaRemoteSetCanBeNowPlayingFn.self)
        }
        NSLog("[CodaIntents] MediaRemote 就绪 sendCommand=%@", sendCommand == nil ? "否" : "是")
    }

    @discardableResult
    func send(_ command: MRCommand) -> Bool {
        guard let sendCommand else { return false }
        // 让 Coda 保持「可成为 Now Playing 应用」，否则命令可能被系统转给别的播放器
        setCanBeNowPlaying?(1)
        return sendCommand(command.rawValue, nil) != 0
    }

    /// 反复发命令，直到 now-playing 状态符合预期（Coda 冷启动恢复队列需要一点时间）。
    func drive(_ command: MRCommand, expectingPlaying: Bool?, attempts: Int = 6, interval: TimeInterval = 0.4) async {
        for attempt in 0..<attempts {
            if let expectingPlaying {
                let state = MPNowPlayingInfoCenter.default().playbackState
                if expectingPlaying, state == .playing { return }
                if !expectingPlaying, state == .paused { return }
            }
            send(command)
            if attempt < attempts - 1 {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }
}

// MARK: - 三个意图

public struct CodaPlayIntent: AudioPlaybackIntent {
    public init() {}

    public static let title: LocalizedStringResource = "播放"
    public static let description = IntentDescription("继续播放 Coda 里当前这首歌。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        await MediaRemoteBridge.shared.drive(.play, expectingPlaying: true)
        return .result()
    }
}

public struct CodaPauseIntent: AudioPlaybackIntent {
    public init() {}

    public static let title: LocalizedStringResource = "暂停"
    public static let description = IntentDescription("暂停 Coda 正在播放的歌。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        await MediaRemoteBridge.shared.drive(.pause, expectingPlaying: false)
        return .result()
    }
}

public struct CodaPlayPauseIntent: AudioPlaybackIntent {
    public init() {}

    public static let title: LocalizedStringResource = "播放/暂停"
    public static let description = IntentDescription("在 Coda 里切换播放与暂停。")
    public static let openAppWhenRun: Bool = false

    public func perform() async throws -> some IntentResult {
        await MediaRemoteBridge.shared.drive(.togglePlayPause, expectingPlaying: nil)
        return .result()
    }
}

public struct CodaAppShortcuts: AppShortcutsProvider {
    public init() {}

    public static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CodaPlayIntent(), phrases: ["用 \(.applicationName) 播放"],
                    shortTitle: "播放", systemImageName: "play.fill")
        AppShortcut(intent: CodaPauseIntent(), phrases: ["用 \(.applicationName) 暂停"],
                    shortTitle: "暂停", systemImageName: "pause.fill")
        AppShortcut(intent: CodaPlayPauseIntent(), phrases: ["用 \(.applicationName) 播放暂停"],
                    shortTitle: "播放/暂停", systemImageName: "playpause.fill")
    }
}
