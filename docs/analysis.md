# Coda-AutoPlay-v1.5 逆向分析：两个功能是怎么实现的

分析对象：`Coda-AutoPlay-v1.5.ipa`（21,791,705 字节，构建时间 2026-12-13 13:57）。
对照仓库：[Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda)（上游）与 [xxbcf/Coda](https://github.com/xxbcf/Coda)（二次修改）。

---

## 0. 样本信息

| 项 | 值 |
| --- | --- |
| Bundle ID | `wow.caicai.coda` |
| 版本 | 0.1.6（Build 1） |
| 最低系统 | iOS 16.0（Widget 扩展 16.2） |
| 构建 SDK | iphoneos 26.2 / Xcode 26.3（`DTXcode=2630`） |
| 主程序 | `Payload/CodaIOS.app/CodaIOS`，39,414,648 字节，arm64 |
| 扩展 | `PlugIns/CodaLyricsWidget.appex`，可执行文件 39,408,520 字节 |
| App Intents 元数据 | `Metadata.appintents/extract.actionsdata` 4,628 字节 + `root.ssu.yaml` 1,303 字节 |

扩展的可执行文件几乎和主程序一样大，是因为 `CodaCore` 是静态库，两个 target 各链了一份。

Info.plist 里的关键键：

```xml
<key>NSSupportsLiveActivities</key><true/>
<key>NSSupportsLiveActivitiesFrequentUpdates</key><true/>
<key>UIBackgroundModes</key><array><string>audio</string></array>
<key>CFBundleURLTypes</key> … <string>coda</string>
```

---

## 1. 功能一：快捷指令 App Intents

### 1.1 二进制证据

主程序里能直接捞到这些 Swift 符号（未 strip）：

```
$s7CodaIOS0A10PlayIntentV…            → CodaPlayIntent
$s7CodaIOS0A11PauseIntentV…           → CodaPauseIntent
$s7CodaIOS0A15PlayPauseIntentV…       → CodaPlayPauseIntent
$s7CodaIOS0A15AppShortcutsV…          → CodaAppShortcuts
$s8CodaCore16CodaIntentBridgeO4play…  → CodaCore.CodaIntentBridge.play()
$s10AppIntents0A14ShortcutPhraseVy7CodaIOS0A10PlayIntentV…
```

同时 `Metadata.appintents/` 存在，说明构建时跑过 `appintentsmetadataprocessor`——这是 App Intents 能出现在快捷指令里的前提。

### 1.2 源码实现

**（a）意图声明在 App target，不在 CodaCore**

`Sources/iOS&iPadOS/CodaIOSApp.swift`（L64–108）：

```swift
struct CodaPlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "播放"
    static let description = IntentDescription("继续播放 Coda 里当前这首歌。")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { CodaIntentBridge.play() }
        return .result()
    }
}
```

暂停、播放暂停两个意图同构，外加：

```swift
struct CodaAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CodaPlayIntent(), phrases: ["用 \(.applicationName) 播放"],
                    shortTitle: "播放", systemImageName: "play.fill")
        …
    }
}
```

三个意图都实现 `AudioPlaybackIntent` 协议，并把 `openAppWhenRun` 显式设为 `false`。这一步是「后台唤起」的关键：系统把它当作音频播放类意图，在 App 进程里直接执行，不拉起界面。

**（b）CodaCore 开一个公开桥**

`Sources/Coda/Core/AppIntents/CodaIntentBridge.swift`：

```swift
@MainActor
public enum CodaIntentBridge {
    public static func play() {
        guard PlayerService.shared.hasCurrentTrack else { return }
        if !PlayerService.shared.isPlaying { PlayerService.shared.togglePlayPause() }
    }
    …
}
```

`PlayerService` 在 CodaCore 里是 internal，App target 够不着，所以用这个 `public enum` 做门面。意图本身必须写在 App target，因为 App Intents 的元数据只从主 target 提取。

**（c）冷启动能播，是因为播放器会恢复现场**

`PlayerService.swift`：

- `static let shared = PlayerService()`（L118）
- 初始化里调用 `restoreState()`（L516），从 `PlaybackState` 恢复队列、当前曲目、进度；
- `hasCurrentTrack`（L299）判断有没有歌；
- `togglePlayPause()`（L703）是实际起播入口。

所以进程被系统拉起后，`play()` 不是「从零开始播」，而是「恢复上次那首并继续」。

### 1.3 快捷指令侧

用户截图里的自动化是：`蓝牙 Audi_MMI_8172 已连接` → `播放`（Coda 的意图）。因为 `openAppWhenRun=false`，执行时不会跳到前台。

### 1.4 版本线索

| 提交 | 内容 |
| --- | --- |
| `39d6ca0` | intents: CodaCore 提供公开播放桥接 |
| `cd0b1ad` | intents: 注册播放/暂停 App Intents |
| `c8c656f` | intents: AppShortcutsBuilder 直接写 AppShortcut（`appintents` 分支头） |
| `f528c72` | merge: 快捷指令播放/暂停 + 锁屏歌词 |

`v0.1.6` tag 打在 `575e364`，早于这些提交；IPA 仍显示 0.1.6 是 fork 没再改版本号。

---

## 2. 功能二：灵动岛 / 锁屏实时活动

### 2.1 二进制证据

```
$s8CodaCore18LyricsLiveActivityO6update9isPlayingySb_tFZ
$s8CodaCore18LyricsLiveActivityO7refresh9isPlayingySb_tFZ
$s8CodaCore18LyricsLiveActivityO3endyyFZ
$s8CodaCore0A16LyricsAttributesV…
$s11ActivityKit0A0C7request10attributes7content8pushType…
```

Widget 扩展的 `Info.plist`：`NSExtensionPointIdentifier = com.apple.widgetkit-extension`，Bundle ID `wow.caicai.coda.widget`。

### 2.2 数据模型

`Sources/Coda/Core/LiveActivity/CodaLyricsAttributes.swift`：

```swift
public struct CodaLyricsAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var icon: String
        public var text: String
        public var isPlaying: Bool
    }
    public var appName: String
}
```

放在 CodaCore 里，宿主和扩展共用一份类型定义。

### 2.3 宿主侧：谁在开卡片

`Sources/Coda/Core/LiveActivity/LyricsLiveActivity.swift`：

```swift
static func update(isPlaying: Bool) {
    guard SettingsManager.shared.lyricsLiveActivity else { end(); return }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let content = ActivityContent(state: .init(icon: "music.note",
                                               text: SettingsManager.shared.liveActivityText,
                                               isPlaying: isPlaying), staleDate: nil)
    if let activity = current { … await activity.update(content); return }
    current = try Activity.request(attributes: .init(appName: …), content: content, pushType: nil)
}
```

只有一个卡片实例，播放态变化才 update（播放器每秒 tick 好几次，避免刷爆 ActivityKit）。

触发点在 `NowPlayingManager.swift` L214–220：

```swift
private func updateLyricsLiveActivity() {
    #if os(iOS)
    if #available(iOS 16.2, *) { LyricsLiveActivity.update(isPlaying: player?.isPlaying ?? false) }
    #endif
}
```

也就是每次 now-playing 信息刷新时同步一次。设置开关在 `SettingsManager.swift` L478–496，关掉时 `end()`。

### 2.4 卡片侧：点击为什么能进 App

`Sources/CodaLyricsWidget/CodaLyricsLiveActivityWidget.swift`：

```swift
private let codaOpenURL = URL(string: "coda://now-playing")

ActivityConfiguration(for: CodaLyricsAttributes.self) { context in
    LockScreenCard(state: context.state)
        .widgetURL(codaOpenURL)
        .activityBackgroundTint(Color.white.opacity(0.10))
} dynamicIsland: { context in
    DynamicIsland {
        …
        DynamicIslandExpandedRegion(.bottom) {
            Link(destination: codaOpenURL) { Text("打开 Coda") }
        }
    } compactLeading: { Image(systemName: "music.note") }
      compactTrailing: { Text(context.state.text) }
      minimal: { Image(systemName: "music.note") }
      .widgetURL(codaOpenURL)
}
```

两个细节：

1. 锁屏卡片整块 `widgetURL`，灵动岛在 `DynamicIsland` 外层再挂一次 `widgetURL`（`widgetURL` 对 compact/minimal 生效）。
2. 展开态的底部按钮用 `Link`，是独立点击区。

App 的 Info.plist 注册了 `coda` scheme，所以点卡片就是一次 `openURL`。**代码里没有 `onOpenURL` 处理**，所以它只是把 App 打开到上次的界面，不做深链跳转——和截图里「点一下进 Coda」的行为一致。

### 2.5 工程配置

`ios/project.yml` L51–76 新增 target：

```yaml
CodaLyricsWidget:
  type: app-extension
  platform: iOS
  sources: [../Sources/CodaLyricsWidget]
  dependencies: [{ package: Coda, product: CodaCore }]
  settings:
    PRODUCT_BUNDLE_IDENTIFIER: $(CODA_BUNDLE_IDENTIFIER).widget
    INFOPLIST_FILE: ../Sources/CodaLyricsWidget/Info.plist
    IPHONEOS_DEPLOYMENT_TARGET: "16.2"
```

主 target 里 `dependencies: - target: CodaLyricsWidget, embed: true`。

---

## 3. 和上游 Wow-CaiCai/Coda 的差异

对上游全仓库搜 `ActivityKit` / `AppIntent` / `AudioPlaybackIntent` / `CodaIntentBridge`：**0 命中**。两个功能都是 fork 新增，上游 0.1.6 完全没有。

| 能力 | 上游 | fork `official-live` |
| --- | --- | --- |
| 播放/暂停意图 | 无 | 3 个 `AudioPlaybackIntent` |
| 快捷指令动作 | 无 | 「播放 / 暂停 / 播放暂停」 |
| 后台执行意图 | — | `openAppWhenRun = false` |
| 实时活动 | 无 | `CodaLyricsAttributes` + `LyricsLiveActivity` |
| Widget 扩展 | 无 | `CodaLyricsWidget.appex` |
| 灵动岛点击 | — | `widgetURL("coda://now-playing")` |
| `NSSupportsLiveActivities` | 无 | 有 |
| `coda://` scheme | 无 | 有 |

一个容易踩的坑：fork 的 `main` 分支**没有**实时活动代码（只有意图），实时活动在 `official-live` 分支（头 `1150c02`）。IPA v1.5 对应的是把两边合起来的那份构建，不是 `main`。

---

## 4. 为什么这两个功能不能做成「纯 dylib」

这是本次改造最重要的结论：

1. **App Intents 的动作是构建期元数据。**
   `Metadata.appintents/extract.actionsdata` 由 Xcode 的 `appintentsmetadataprocessor` 生成，系统（`appintentsd` / 快捷指令）读的是这份静态清单。dylib 运行时可以 hook 已有意图的 `perform()`，但无法让一个新意图出现在快捷指令的动作列表里。

2. **实时活动的 UI 必须由 WidgetKit 扩展渲染。**
   `Activity.request` 只是向系统登记一个活动；卡片长什么样由 `ActivityConfiguration` 决定，而它只能活在 `PlugIns/*.appex` 里。App 进程内的 dylib 没有扩展就只是一条「无人渲染」的活动。

因此本仓库的插件形态是：

- **CodaAutoPlay.dylib**：用系统层信号（音频路由 + now-playing + MediaRemote）替代 App Intent，做到「打开 App 就续播」；
- **CodaLiveActivity.dylib + CodaPluginsLiveActivity.appex**：宿主负责 request/update/end，扩展负责画卡片，`Info.plist` 由注入脚本补键。

代价是：自动播放会亮屏（快捷指令只能「打开 App」），且 MediaRemote 属于私有 API，仅限自签 / TrollStore。

---

## 5. 复刻时的对应关系

| v1.5 源码做法 | 插件做法 |
| --- | --- |
| `AudioPlaybackIntent` + `CodaIntentBridge` | `AVAudioSession` 路由判断 + `MRMediaRemoteSendCommand(kMRPlay)` |
| `PlayerService.restoreState()` | 复用（Coda 自带），插件等 now-playing 元数据出现再发 play |
| `LyricsLiveActivity.update()` 挂在 `NowPlayingManager` | 宿主每秒轮询 `MPNowPlayingInfoCenter` |
| `CodaLyricsAttributes` | `CodaPluginsActivityAttributes`（宿主/扩展同 module name） |
| `CodaLyricsWidget` 的 `widgetURL` | 同款 `widgetURL` + 灵动岛 `Link` |
| Info.plist 手写 `NSSupportsLiveActivities` | `Scripts/patch_plist.py` 注入时补 |
