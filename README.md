# Coda 插件合集

给 [Coda](https://github.com/Wow-CaiCai/Coda)（iOS / iPadOS 原生音乐客户端）补上收纳入口、车机自动播放、灵动岛实时活动、快捷指令动作，并把三个社区插件收进同一个入口里。全部以 `dylib`（+ WidgetKit `appex`）注入官方包，不重编 App。

目标版本：官方 Coda 0.1.6 / 0.1.7-beta1（bundle id `wow.caicai.coda`，iOS 16.2+）。

## 收录清单

| 插件 | 版本 | 形态 | 作用 | 来源 |
| --- | --- | --- | --- | --- |
| **插件收纳** | v2.16 | `CodaPluginShelf.dylib` | 设置页统一入口 + 插件列表 + 联网检测更新 | 本仓库自制 |
| **车机播放** | v2.16 | `CodaAutoPlay.dylib` + `CodaIntents.dylib` + `Metadata.appintents` | 上车自动续播 + 播放/暂停/播放暂停三个后台动作，收纳里是一个入口、一个页面 | 源自 [xxbcf/Coda](https://github.com/xxbcf/Coda)（`official-live`） |
| **灵动岛实时活动** | v2.16 | `CodaLiveActivity.dylib` + `CodaPluginsLiveActivity.appex` | 锁屏 / 灵动岛显示在播歌曲，点击回 App | 源自 [xxbcf/Coda](https://github.com/xxbcf/Coda)（`official-live`） |
| **歌词增强** | v1.51 | `CodaLyricsEnhance.dylib` | 锁屏与播放页歌词、歌词入口 | [GJY1026/coda-lyrics](https://github.com/GJY1026/coda-lyrics) |
| **CodaTweak** | v1.29 | `CodaTweak.dylib` | 播放页与设置页的一批界面增强 | [meizijiu-18/CodaTweak](https://github.com/meizijiu-18/CodaTweak) |
| **音效增强** | v1.0.0 | `CodaAudioFX.dylib` | 十段均衡、七组预设、低音增强与悬浮 FX 面板 | [kang12138250-byte/CodaAudioFX](https://github.com/kang12138250-byte/CodaAudioFX) |
| **动态封面** | 未发版 | `CodaDynamicCover.dylib` | 锁屏 / 灵动岛的 3:4 动态封面：按歌名歌手匹配网易云 songID，下载视频裁成 3:4 注入 `MPNowPlayingInfoProperty3x4AnimatedArtwork` | [kang12138250-byte/coda-dynamic-cover](https://github.com/kang12138250-byte/coda-dynamic-cover) |

---

## 一、插件收纳（统一入口）

注入后设置页左上角出现一颗红色「插件」按钮（与右侧「完成」同宽同高同基线），点开进入**插件收纳**页，它是上面全部插件的唯一入口：

- 每行第一行是「名称 + 版本」，第二行是该插件的说明；点击进入对应页面，内置插件各有独立设置页。
- 「检测更新」按每个插件自己的 GitHub 仓库做联网对比，结果是列表页：每行显示「当前 vX · 最新 vY · 可更新 / 已最新」，可更新的行标红、带箭头，点一下跳到该插件的 `releases/latest`。
- 页面底部居中两行：`插件收纳 v2.16` 与 `github.com/lanrenwanji/coda-plugins`，仓库那行可点。
- 第三方插件页左上角统一换成文字「返回」。

源码：`Sources/Shelf/CodaPluginShelf.m`。入口标识与清理逻辑：收纳会把歌词增强 / CodaTweak 自绘的入口胶囊（tag `0x2329` / `9001–9004`）以及系统 `leftBarButtonItem` 上的「歌词显示」「x插件」全部拦掉，只留这一颗「插件」按钮，避免设置页左上并排三个胶囊。

## 二、车机播放（自动播放 + 快捷指令，一个入口一个页面）

这两个能力都来自 [xxbcf/Coda](https://github.com/xxbcf/Coda) 的 `official-live` 分支，本包把它们做成注入版，并在收纳里合成**一个**插件：列表一行「车机播放」，点进去同一页里既有自动续播开关，也有三个快捷指令动作的说明。

### 自动续播（CodaAutoPlay）

- 判断音区：`AVAudioSession.currentRoute` 的 `CarAudio` / `BluetoothA2DP` / `BluetoothHFP` / `BluetoothLE`；用 `MPNowPlayingInfoCenter.nowPlayingInfo` 判断是否已暂停且有曲目。
- 发命令：私有 `MediaRemote` 的 `MRMediaRemoteSendCommand(kMRPlay)`，由 Coda 自己的远程命令处理器响应。
- 触发点：冷启动 `didFinishLaunching`、长时间回前台 `didBecomeActive`、`AVAudioSessionRouteChange`。冷启动时连发 6 次、间隔 0.6s 等 `restoreState()` 把队列恢复出来。
- 源码：`Sources/AutoPlay/CodaAutoPlay.m`（纯 ObjC，不 hook Coda 的 Swift 类）。

### 快捷指令动作（CodaIntents）

- 三个动作：`CodaPlayIntent` / `CodaPauseIntent` / `CodaPlayPauseIntent`，`openAppWhenRun = false`，后台执行不亮屏。
- 动作清单是构建期写进 `Metadata.appintents/extract.actionsdata` 的 JSON；dylib 里定义同名同 mangled name 的类型，系统用 `_typeByName` 在进程里就能取到。`CodaIntents.dylib` 与 `Metadata.appintents` **必须成对注入**，缺一个动作就不出现。
- 动作本体同样走 `MRMediaRemoteSendCommand(0/1/2)`，不依赖 Coda 的 Swift 内部类型。
- 源码：`Sources/Intents/`。

## 二-B、灵动岛 / 锁屏实时活动（CodaLiveActivity）

同样来自 `xxbcf/Coda` 的 `official-live`，注入版独立成一个插件页。

- 宿主 dylib 每秒读 `MPNowPlayingInfoCenter`：有歌名就 `Activity.request`，元数据变化就 `update`，连续 15 秒无元数据就 `end`。
- 卡片在 `CodaPluginsLiveActivity.appex`：`ActivityConfiguration(for: CodaPluginsActivityAttributes.self)`，锁屏卡片与灵动岛都挂 `.widgetURL("coda://now-playing")`，点击直接进 Coda。
- 宿主与扩展共用同一份 `CodaPluginsActivityAttributes.swift`，扩展模块名必须是 `CodaPluginsLiveActivity`，ActivityKit 才认得出同一类型。
- 源码：`Sources/LiveActivity/`、`Sources/Widget/`。

## 三、第三方插件（收录，版权归原作者）

| 插件 | 版本 | 仓库 | 说明 |
| --- | --- | --- | --- |
| 歌词增强 | v1.51 | [GJY1026/coda-lyrics](https://github.com/GJY1026/coda-lyrics) | 锁屏歌词、播放页歌词、可开关的「歌词显示」入口 |
| CodaTweak | v1.29 | [meizijiu-18/CodaTweak](https://github.com/meizijiu-18/CodaTweak) | 播放页 / 设置页界面增强，自带「x插件」设置页 |
| 音效增强 | v1.0.0 | [kang12138250-byte/CodaAudioFX](https://github.com/kang12138250-byte/CodaAudioFX) | 十段均衡 / 七组预设 / 低音增强 / 悬浮 FX 面板，fishhook 拦 AudioUnit 做实时 DSP |
| 动态封面 | 未发版 | [kang12138250-byte/coda-dynamic-cover](https://github.com/kang12138250-byte/coda-dynamic-cover) | iOS 26 锁屏动态封面；用 Coda 里已登录的网易云 `MUSIC_U` 匹配 songID，视频裁 3:4 后缓存再注入系统动画封面 |

这些插件在本仓库只做**收录与入口整合**：二进制直接取各自仓库的最新 release，源码与著作权属于原作者，问题请到对应仓库反馈。收纳页的「检测更新」也各自指向它们的发布页。

## 四、安装

**整包（推荐）**：Releases 里的 `Coda-0.1.6-Plugins-vN.ipa` 已经注入全部 6 个 dylib + appex + 元数据，TrollStore 直接安装；AltStore / SideStore / Sideloadly 重签时注意保留 `PlugIns/` 嵌套扩展。

**单插件**：Releases 里同时提供单个产物（`CodaPluginShelf-v2.16.dylib`、`CodaAutoPlay-v1.0.dylib`、`CodaLiveActivity-v1.0.dylib`、`CodaIntents-v1.0.dylib`、`CodaPluginsLiveActivity.appex.zip`），自行用 `Scripts/inject.sh` 注入；注入 appex 时 Info.plist 要补 `NSSupportsLiveActivities` 与 `coda://` scheme。

**配置**：把 `Config/CodaPlugins.plist` 放到「文件」App → 我的 iPhone → Coda，键 `AutoplayEnabled`（自动播放）、`LiveActivityEnabled`（实时活动）、`LyricsEnabled`（歌词）等，改完杀掉 App 重开生效。

## 五、构建

需要 macOS + Xcode，CI 跑在 `macos-15` / Xcode 16.4 / iOS 18.5 SDK：

```bash
brew install xcodegen
make all      # build/*.dylib、build/CodaPluginsLiveActivity.appex、build/Metadata.appintents
./Scripts/inject.sh Coda.ipa
```

注入脚本做的事：解包 → dylib 放进 `Payload/CodaIOS.app/` 并写 `LC_LOAD_DYLIB` → appex 放进 `PlugIns/` → 补 Info.plist 的 scheme 与实时活动声明 → 从内到外签名 → 重新打包。

## 六、已知限制

1. 自动播放与快捷指令动作依赖私有 `MediaRemote`，仅限自签 / TrollStore，App Store 不可用；个别系统版本会拦 `MRMediaRemoteSendCommand`，日志里有 `MediaRemote 不可用`。
2. 实时活动依赖 appex 签名：appex 与主 App 的 team 不一致时卡片不显示，重签工具要保留 `PlugIns/`。
3. 官方包本身不含 App Intents 索引，快捷指令 App 的 Apps 列表里可能搜不到 Coda（注入 dylib 不产生索引），三个动作的实际可用性视系统版本而定。
4. 与源码版 `Coda-AutoPlay-v1.5` 同装会重复：那份自带实时活动与意图，二选一。
5. 动态封面只作用于锁屏 / 灵动岛，需要 iOS 26 + 已登录网易云；详见证 `docs/dynamic-cover.md`。

## 七、鸣谢

- [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) — Coda 本体，本仓库的注入目标与实现参照，AGPL-3.0。
- [xxbcf/Coda](https://github.com/xxbcf/Coda)（`official-live` 分支）— 车机自动播放、App Intents 三个动作、实时活动 Widget 的实现思路来源，也是逆向对比的基准。
- [GJY1026/coda-lyrics](https://github.com/GJY1026/coda-lyrics) — 歌词增强插件的作者与仓库。
- [meizijiu-18/CodaTweak](https://github.com/meizijiu-18/CodaTweak) — CodaTweak 插件的作者与仓库。
- [kang12138250-byte/coda-dynamic-cover](https://github.com/kang12138250-byte/coda-dynamic-cover) — 动态封面插件的作者与仓库。
- 注入与打包工具链：`optool` 思路的 `add_load_command.py`、`xcodegen`、GitHub Actions（macos-15 runner）。

## 八、许可

AGPL-3.0，与上游 Coda 一致。本仓库自制插件为独立实现，未复制上游源码；收录的第三方插件版权归原作者，`docs/analysis.md` 中引用的上游代码片段版权归 Wow-CaiCai / xxbcf 所有。
