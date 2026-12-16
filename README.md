<h1 align="center">Coda 插件合集</h1>

<h3 align="center">好的音乐，没有“围墙”；好的体验，不应被系统藏起来。</h3>

<p align="center">为 Coda（iPhone / iPad 原生 SwiftUI 音乐客户端）准备的插件发行版。</p>

<p align="center">
  iOS / iPadOS 16+ · 未签名 IPA · TrollStore / 自签 · 开源免费
</p>

<p align="center">
  基于 <a href="https://github.com/Wow-CaiCai/Coda">Wow-CaiCai/Coda</a> · 上游交流群见仓库说明
</p>

---

Coda 本体已经把手势、歌词与封面流做得很完整。这个仓库做的事很简单：在不改动官方 App 源码结构的前提下，把插件收纳、车机自动播放、锁屏与灵动岛实时活动、六条系统快捷指令，以及社区里的歌词与增强插件，统一注入到同一个安装包里。

所有插件以 `dylib` 与 WidgetKit `appex` 的形式随包发布，不经过 App Store，也不需要越狱。

## 一次安装，把车机和锁屏都补齐。

| 插件 | 版本 | 文件 | 位置 | 作用 |
| --- | --- | --- | --- | --- |
| **插件收纳** | 2.50+ | `CodaPluginShelf.dylib` | `Frameworks/` | 设置页统一入口、插件列表、联网检测更新 |
| **车机播放** | 1.0 | `CodaAutoPlay.dylib` | `Frameworks/` | 上车自动续播、蓝牙与车机路由切换时补播放 |
| **灵动岛实时活动** | 1.14+ | `CodaLiveActivity.dylib` | `Frameworks/` | 锁屏与灵动岛显示歌曲、封面、逐句歌词与实时频谱 |
| **CodaTweak** | 1.36+ | `CodaTweak.dylib` | `Frameworks/` | 多平台账号与播放增强、诊断页、更新检查 |
| **歌词增强** | 1.76+ | `CodaLyrics.dylib` | App 根目录 | 七源歌词、AMLL 逐字、翻译与罗马音 |
| **灵动岛扩展** | — | `CodaPluginsLiveActivity.appex` | `PlugIns/` | 锁屏卡片与灵动岛界面本体 |

主程序会写入 6 条 `LC_LOAD_DYLIB`，缺一个对应的功能就不加载；重签时请保留 `PlugIns/` 里的扩展，别把 `appex` 丢了。

## 两个安装包，按需选择。

Releases 里每个版本会同时带上两个 IPA：

| 文件 | 本体 | 构建号 | 快捷指令 | 做法 |
| --- | --- | --- | --- | --- |
| `Coda-0.1.7-Plugins-v78.ipa` | 官方 0.1.7 源码 | 108 | 六条齐全 | 源码编译后再注入，推荐日常使用 |
| `Coda-0.1.8-beta1-Plugins-v78.ipa` | 官方 0.1.8-beta1 IPA | 109 | 暂不支持 | 官方未公开 0.1.8 源码，二进制注入 |

两个包都没有签名，使用 TrollStore、AltStore、SideStore 或 Sideloadly 重签安装即可。

> 说明：0.1.8 包没有宿主源码，无法加入快捷指令、宿主桥与真实频谱桥；实时活动的频谱会回退到预设节奏，收藏与隔空播放等宿主桥能力也暂不可用。想要完整体验，请选 0.1.7 包。

## 把正在听的歌，带到锁屏和灵动岛。

这是本仓库投入最多的一枚插件。锁屏卡片与灵动岛共用同一套状态，实时跟随 Coda 的播放：

- **逐句歌词**：随播放进度推送当前句与下一句，锁屏也能看到正在唱哪一句。
- **真实音频频谱**：从宿主 `AudioSpectrum` 读取 FFT 频段，五根声纹柱随真实声音起伏，暂停时收成一排小圆点。
- **全宽胶囊进度条**：与系统原版卡片同宽同高的灰色轨道与白色填充，左右两端显示已播与剩余时间。
- **锁屏操作**：收藏、上一首、播放 / 暂停、下一首与隔空播放都留在卡片上，点歌名直接回到 Coda。
- **不抢音频会话**：息屏守护会先判断是否真的是 Coda 在播放；其他 App 正在出声时，不再抢回 `AVAudioSession`，也不会把其他播放器打断。
- **后台不卡顿**：降低 FFT 采样频率、只在播放时保持采样、收敛状态推送频率，避免实时活动拖慢 Coda 本体。

## 六条快捷指令，开口就能放。

只随 0.1.7 包提供，安装后在「快捷指令」App 搜索 Coda 即可看到：

1. 播放
2. 暂停
3. 播放 / 暂停
4. 播放我喜欢的音乐
5. 播放每日推荐
6. 播放猜你喜欢

也可以直接对 Siri 说「用 Coda 播放我喜欢的音乐」。首次使用前需要先在 Coda 登录过一次账号，否则会提示先登录。

## 不注入的插件，也是一种取舍。

| 插件 | 文件 | 不注入的原因 |
| --- | --- | --- |
| 动态封面 | `CodaDynamicCover.dylib` | 官方 0.1.8 自带 MotionCover，第三方会抢同一个视频层 |
| 自动切歌 | `CodaAutoNext.dylib` | 卡顿自动跳歌容易误杀正常缓冲 |
| 音效增强 | `CodaAudioFX.dylib` | 向 `AVAudioEngine` 插入 EQ 节点后，容易导致锁屏暂停失灵 |

这三个 dylib 不放进安装包，插件收纳页里也不会出现对应条目。

## 检测更新，逐行联网比对。

插件收纳里的「检测更新」会分别查询上游 Release：

- Coda 本体 → [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda)
- CodaTweak → [meizijiu-18/CodaTweak](https://github.com/meizijiu-18/CodaTweak)
- 歌词增强 → [GJY1026/coda-lyrics](https://github.com/GJY1026/coda-lyrics)

插件收纳、车机播放与灵动岛三行由本仓库随整包维护，因此固定显示「随整包发布」，不参与单独的版本号比较。

## 构建

两条 GitHub Actions 流水线，每次构建都会重新获取上游最新版本，第三方插件不会停在旧版：

**`.github/workflows/build-app.yml`**（`macos-26` + Xcode 26）

1. 清理插件收纳清单并统一收纳版本
2. 调整内置插件的更新显示
3. `make all` 编译本仓库的 dylib 与 appex
4. 拉取 CodaTweak 最新 Release 并编译
5. 拉取歌词增强仓库并编译
6. 下载官方 `v0.1.7` 源码，追入 `AppIntents/` 快捷指令与宿主桥
7. 运行 `Scripts/patch_ui.py` 写入界面与频谱桥补丁
8. `xcodebuild` 编译未签名 App，`pack_ipa.py` 注入插件并打包
9. 产物上传到 `build-latest` 预览 Release；失败时日志自动回写仓库

**`.github/workflows/pack-018.yml`**（`ubuntu-latest`，等待 `build-app` 成功后运行）

下载官方 0.1.8-beta1 IPA 与最新 0.1.7 包，由 `Scripts/build018.py` 做二进制注入：放入 dylib、写入 `LC_LOAD_DYLIB`、补充 `NSSupportsLiveActivities` 与 URL scheme、提升构建号并删除旧签名，校验包结构后一起发布到正式 Release。

## 目录

```text
AppIntents/              快捷指令与宿主桥源码（编译期追入官方源码）
Sources/Shelf/           插件收纳与音频会话保护
Sources/AutoPlay/        车机播放
Sources/LiveActivity/    实时活动宿主、频谱桥
Sources/Widget/          锁屏卡片与灵动岛扩展
Scripts/                 patch_ui / patch_shelf_extras / patch_codatweak
                         add_load_command / patch_plist / build018 / pack_018
.github/workflows/       build-app（0.1.7）、pack-018（0.1.8）
docs/                    技术说明与逆向分析
```

## 已知限制

1. 车机自动播放依赖私有 `MediaRemote`，只能在 TrollStore 或自签环境使用，App Store 版本不可用。
2. 实时活动要求主 App 与 `CodaPluginsLiveActivity.appex` 使用同一签名团队，否则锁屏卡片不会显示。
3. 0.1.8 包内的插件基于 0.1.7 编译，通过运行时方法交换挂载，属于实验性兼容，个别开关可能无效。
4. 0.1.8 官方包原有的 `_CodeSignature` 在注入后已删除，安装前必须重新签名。
5. 动态封面相关技术说明保留在 `docs/dynamic-cover.md`，仅作存档，当前构建不再注入。

## 下载与安装

前往 [Releases](https://github.com/lanrenwanji/coda-plugins/releases) 下载最新版本：

- **TrollStore**：直接安装未签名 IPA，插件与实时活动扩展可完整使用。
- **AltStore / SideStore / Sideloadly**：使用自己的证书重签，务必保留 `PlugIns/CodaPluginsLiveActivity.appex`。
- 安装完成后先打开 Coda，确认插件收纳出现在设置页；实时活动需要在系统设置中允许「实时活动」。

## 鸣谢

| 项目 | 说明 |
| --- | --- |
| [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) | Coda 本体、注入目标与实现参照，AGPL-3.0 |
| [xxbcf/Coda](https://github.com/xxbcf/Coda)（`official-live` 分支） | 车机播放、实时活动、播放歌单桥接的方法来源 |
| [GJY1026/coda-lyrics](https://github.com/GJY1026/coda-lyrics) | 歌词增强 |
| [meizijiu-18/CodaTweak](https://github.com/meizijiu-18/CodaTweak) | CodaTweak |
| [kang12138250-byte/coda-dynamic-cover](https://github.com/kang12138250-byte/coda-dynamic-cover) | 动态封面参考（当前不注入） |
| [kang12138250-byte/CodaAudioFX](https://github.com/kang12138250-byte/CodaAudioFX) | 音效增强参考（当前不注入） |

## 许可

本仓库以 AGPL-3.0 发布，与上游 Coda 一致。仓库内自研插件为独立实现；收录的第三方插件版权归原作者所有，相关问题请前往对应仓库反馈。
