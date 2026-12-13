# Coda 插件合集

给 [Coda](https://github.com/Wow-CaiCai/Coda)（iOS / iPadOS 原生音乐客户端）补上两个「车机场景」能力，做成可注入的插件：

| 插件 | 形态 | 作用 |
| --- | --- | --- |
| **CodaAutoPlay** | `CodaAutoPlay.dylib` | 检测到车机音区（蓝牙 / CarPlay / 可选 USB）且处于暂停时，自动续播上次那首 |
| **CodaLiveActivity** | `CodaLiveActivity.dylib` + `CodaPluginsLiveActivity.appex` | 灵动岛 / 锁屏实时活动，显示歌名歌手，点一下直接进 Coda |

目标版本：官方 Coda 0.1.6 / 0.1.7（bundle id `wow.caicai.coda`，iOS 16.2+）。也兼容 `xxbcf/Coda` 的 `official-live` 分支构建（那份已经自带这两个功能，二选一即可）。

> 逆向分析、与上游的逐行对比、以及「为什么不能是纯 dylib」的结论都在 [docs/analysis.md](docs/analysis.md)。

---

## 一、它和 Coda-AutoPlay-v1.5 有什么不同

v1.5 是在源码里改的，插件版是注入的，**能力边界不一样**，先看这张表：

| | Coda-AutoPlay-v1.5（源码构建） | 本插件（注入） |
| --- | --- | --- |
| 自动播放触发 | 快捷指令自动化 → Coda 的 `AudioPlaybackIntent`（后台执行，不亮屏） | 快捷指令自动化 → 打开 Coda → 插件检测车机音区后续播（会亮屏） |
| App 被杀死 | 系统在后台拉起进程执行意图 | 打开 App，`PlayerService` 恢复队列后插件发 play |
| 播放/暂停/切歌意图 | 有（App Intents，三个动作） | 无（dylib 不能注册新的快捷指令动作） |
| 实时活动 | 源码里的 Widget 扩展 | 独立 `appex`，注入进 `PlugIns/` |
| 点击卡片进 App | `widgetURL("coda://now-playing")` | 同样 `widgetURL("coda://now-playing")` |
| 需要重签 | 是 | 是（多了 dylib 与 appex） |

**为什么不能纯 dylib：**

- App Intents 的动作清单是构建期写进 `Metadata.appintents/extract.actionsdata` 的 JSON，运行时不能"注册"新动作；但清单里记的是类型的 mangled name，只要 dylib 里定义了同名同 mangled 的类型，系统用 `_typeByName` 在进程里就能找到它。所以这套是「dylib + 一份配套的元数据 JSON」，不是纯 dylib，但动作本身完全由 dylib 实现。
- 实时活动的 UI 必须由 WidgetKit 扩展渲染（独立进程、独立 bundle）。App 进程里的 dylib 只能 `Activity.request`，没有扩展就没有卡片。

所以本仓库是「**dylib + appex + 注入脚本**」的组合，两个 dylib 仍然各管一件事，能单独用。

---

## 二、快速开始

### 1. 构建（需要 macOS + Xcode）

```bash
brew install xcodegen
make all
```

产物：

```
build/CodaAutoPlay.dylib
build/CodaLiveActivity.dylib
build/CodaPluginsLiveActivity.appex
```

GitHub Actions 也会在 `macos-15` 上跑同样的流程，直接下 artifact 即可。

### 2. 注入 IPA

```bash
./Scripts/inject.sh Coda.ipa
# 输出 dist/Coda-Plugins-<时间>.ipa
```

脚本做的事：解包 → 把 dylib 放进 `Payload/Coda.app/Frameworks/` → 给主程序写两条 `LC_LOAD_DYLIB` → 把 appex 放进 `PlugIns/` → 给 Info.plist 补 `NSSupportsLiveActivities` 和 `coda://` scheme → 从内到外签名 → 重新打包。

### 3. 安装

- **TrollStore**：直接安装，插件随 App 常驻。
- **AltStore / SideStore / Sideloadly**：会重新签名，注意勾选保留嵌套扩展（或安装后再用工具签一次 appex）。
- 自签证书需要给 appex 同样的 team，否则实时活动不显示。

---

## 三、快捷指令怎么配

自动播放走的是「打开 App + 插件判断」，所以不需要 Coda 提供意图：

1. 快捷指令 → 自动化 → 新建
2. 触发条件：**蓝牙** → 选择车机（例如 `Audi_MMI_8172`）；要覆盖 CarPlay 就再加一条「CarPlay 连接」
3. 动作：**打开 App** → Coda
4. 关闭「运行前询问」

上车后：蓝牙连上 → 自动化打开 Coda → 插件发现当前输出是车机音区、且播放器是暂停 → 发 play。

想更精确地控制，也可以把动作换成「打开 URL」→ `coda://play`（需要插件已注入，scheme 已补）。不过当前版本插件是「打开即判断」，两种都能用。

> 如果你用的是 v1.5 那种源码版，动作列表里会直接出现 Coda 的「播放 / 暂停 / 播放暂停」三个意图，选「播放」即可，不亮屏。

---

## 四、配置

把 `Config/CodaPlugins.plist` 放到「文件」App → 我的 iPhone → Coda（Coda 开了文件共享），文件名保持 `CodaPlugins.plist`。

| 键 | 默认 | 说明 |
| --- | --- | --- |
| `AutoplayEnabled` | `true` | 自动播放总开关 |
| `USBAudioAsCar` | `false` | 把 USB 音频也当车机（外接 DAC 时建议关） |
| `LaunchDelay` | `1.2` | 冷启动后延迟多久发 play |
| `Cooldown` | `45` | 两次自动播放的冷却秒数，防止手动暂停被反复拉起 |
| `LongBackground` | `600` | 后台超过这么久再回前台，视为一次「上车」 |
| `BackgroundAfterPlay` | `false` | 播完把 App 压回后台（私有 `suspend`，可能被系统杀） |
| `LiveActivityEnabled` | `true` | 实时活动开关 |

改完杀掉 App 重开生效。

---

## 五、实现要点

### CodaAutoPlay

- 不 hook Coda 的任何 Swift 类（`PlayerService` 是纯 Swift，ObjC 运行时够不着），只依赖系统层：
  - `AVAudioSession.currentRoute` 判断输出端口（`CarAudio` / `BluetoothA2DP` / `BluetoothHFP` / `BluetoothLE`）
  - `MPNowPlayingInfoCenter.nowPlayingInfo` 判断是否在播、是否已有歌
  - `MediaRemote` 的 `MRMediaRemoteSendCommand(kMRPlay)` 发播放命令
- 触发点：`didFinishLaunching`（冷启动）、`didBecomeActive`（长时间回前台）、`AVAudioSessionRouteChange`（新设备接入）。
- 冷启动时 Coda 会 `restoreState()`，now-playing 元数据晚一点才出现，所以 play 会连发 6 次（间隔 0.6s），元数据没出现就跳过这一轮。

### CodaLiveActivity

- 宿主 dylib 每秒读一次 `MPNowPlayingInfoCenter`：有歌名就 `Activity.request`，歌名/歌手/播放态变化就 `update`，连续 15 秒没有元数据就 `end`。
- 卡片在 `CodaPluginsLiveActivity.appex` 里，`ActivityConfiguration(for: CodaPluginsActivityAttributes.self)`，锁屏卡片与灵动岛都挂了 `.widgetURL(URL(string: "coda://now-playing"))`，灵动岛展开区还放了一个 `Link("打开 Coda")`。
- 宿主与扩展共用同一份 `CodaPluginsActivityAttributes.swift`，两边 module name 都是 `CodaPluginsLiveActivity`，ActivityKit 才认得出是同一个类型。

---

## 六、已知限制

1. **会亮屏**：没有 App Intents，快捷指令只能「打开 App」，无法像 v1.5 那样纯后台执行。
2. **MediaRemote 是私有 API**：App Store 不可用，仅限自签 / TrollStore。个别系统版本若拦了 `MRMediaRemoteSendCommand`，自动播放会静默失败（日志里有 `MediaRemote 不可用`）。
3. **实时活动依赖 appex 签名**：appex 与主 App 的 team 不一致时，卡片不显示；重签工具要保留 `PlugIns/`。
4. **和 v1.5 同装会重复**：v1.5 已自带实时活动，再注入会多一张卡片；自动播放也可能被两边各触发一次。二选一。
5. **编译已通过，真机未验证**：GitHub Actions（macos-15 / Xcode 16.4 / iOS 18.5 SDK）已跑通 `make all`，三个产物都能生成；MediaRemote、ActivityKit 卡片、appex 签名还需要在真机上过一遍。

---

## 七、目录

```
Sources/
  AutoPlay/CodaAutoPlay.m                  # 自动播放 dylib（纯 ObjC）
  LiveActivity/CodaLiveActivity.swift      # 实时活动宿主
  LiveActivity/CodaPluginsActivityAttributes.swift  # 宿主与扩展共用
  LiveActivity/Bootstrap.c                 # dylib constructor
  Widget/                                  # WidgetKit 扩展（xcodegen）
Scripts/
  inject.sh                                # 注入 + 签名 + 打包
  add_load_command.py                      # 写 LC_LOAD_DYLIB
  patch_plist.py                           # 补 Info.plist
docs/analysis.md                           # 逆向分析报告
```

## 八、许可

AGPL-3.0，与上游 Coda 一致。插件代码为独立实现，未复制上游源码；`docs/analysis.md` 中引用的代码片段版权归 Wow-CaiCai / xxbcf 所有。
---

## 九、快捷指令插件（CodaIntents.dylib）

把官方 Coda 缺的三个动作补回来，注入后快捷指令里就能选到「Coda · 播放 / 暂停 / 播放暂停」，`openAppWhenRun = false`，系统后台执行、**不亮屏**，App 后台关闭也能唤起。

- 源码：`Sources/Intents/CodaIntents.swift`（模块名必须叫 `CodaIOS`）
- 元数据：`Sources/Intents/project.yml` 让 Xcode 编一个只含同一份源码的壳 App，用它的 `appintentsmetadataprocessor` 产出 `Metadata.appintents`；`make metadata` 即可
- 注入时 `Metadata.appintents` 与 `CodaIntents.dylib` 必须成对出现，缺一个动作就不出现

动作本体不走 Coda 的 Swift 内部类型（`PlayerService` 是纯 Swift，ObjC 运行时够不着），而是 `MRMediaRemoteSendCommand(0/1/2)` 配合 `MRMediaRemoteSetCanBeNowPlayingApplication` 发播放命令，由 Coda 自己的远程命令处理器响应；冷启动时反复发 6 次、间隔 0.4 秒等它恢复队列。

`make all` 之后的产物多了两个：`build/CodaIntents.dylib`、`build/Metadata.appintents`。
