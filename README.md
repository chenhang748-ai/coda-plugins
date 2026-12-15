# Coda 插件合集

给 [Coda](https://github.com/Wow-CaiCai/Coda)（iOS / iPadOS 原生音乐客户端）加一个插件收纳入口，并把车机自动播放、灵动岛实时活动、六条快捷指令和几个社区插件整进同一个包。插件以 `dylib`（外加 WidgetKit `appex`）注入，不改动官方 App 的源码结构，也不上架 App Store。

## 当前发布

Releases 里的 `plugins-0.1.8beta1` 一次带两个 ipa：

| 文件 | 本体 | 构建号 | 快捷指令 | 做法 |
| --- | --- | --- | --- | --- |
| `Coda-0.1.7-Shortcuts-v56.ipa` | 官方 0.1.7 源码 | 108 | 六条齐全 | 源码编译后再注入，推荐日常用 |
| `Coda-0.1.8-beta1-Plugins.ipa` | 官方 0.1.8-beta1 ipa | 109 | 没有 | 官方未公开 0.1.8 源码，只能二进制注入 |

两个包都没有签名，用 TrollStore / AltStore / SideStore / Sideloadly 重签安装；重签时保留 `PlugIns/` 里的扩展，别把 appex 丢了。

## 注入了哪些插件

| 插件 | 版本 | 文件 | 位置 | 作用 |
| --- | --- | --- | --- | --- |
| **插件收纳** | 2.49 | `CodaPluginShelf.dylib` | `Frameworks/` | 设置页统一入口、插件列表、联网检测更新 |
| **车机播放** | 1.0 | `CodaAutoPlay.dylib` | `Frameworks/` | 上车自动续播、蓝牙与车机路由切换时补播放 |
| **灵动岛实时活动** | 1.1 | `CodaLiveActivity.dylib` | `Frameworks/` | 锁屏与灵动岛显示在播歌曲，点一下回 App |
| **CodaTweak** | 1.33 | `CodaTweak.dylib` | `Frameworks/` | 多平台账号与播放增强、诊断页、更新检查 |
| **歌词增强** | 1.76 | `CodaLyrics.dylib` | App 根目录 | 七源歌词、AMLL 逐字、翻译与罗马音 |
| **灵动岛扩展** | — | `CodaPluginsLiveActivity.appex` | `PlugIns/` | 灵动岛与锁屏卡片界面本体 |

主程序里对应写入 6 条 `LC_LOAD_DYLIB`（五个 `Frameworks/` 下的，加上根目录的歌词），缺一个对应的功能就不加载。

## 没有注入的插件

| 插件 | 文件 | 不注入的原因 |
| --- | --- | --- |
| 动态封面 | `CodaDynamicCover.dylib` | 官方 0.1.8 自带 MotionCover，第三方这只会抢同一个视频层 |
| 自动切歌 | `CodaAutoNext.dylib` | 卡顿自动跳歌容易误杀正常缓冲，当前取舍是不做 |
| 音效增强 | `CodaAudioFX.dylib` | 它把 EQ 节点插进 `AVAudioEngine`，装上容易让锁屏暂停失灵 |

这三个不只是不加载：dylib 不放进包，收纳页也不再列这三行。剥清单的逻辑在 `Scripts/strip_shelf_dynamic_cover.py`，构建时跑一次，仓库里的 `CodaPluginShelf.m` 保持原样。

## 检测更新页

插件收纳里的「检测更新」逐行联网比对上游 release：Coda 比 `Wow-CaiCai/Coda`，CodaTweak 比 `meizijiu-18/CodaTweak`，歌词增强比 `GJY1026/coda-lyrics`。

插件收纳、车机播放、灵动岛三行都在本仓库，而本仓库的 release tag 是包名（`plugins-0.1.8beta1`、`build-latest`），不是版本号。把它们拿去跟 `releases/latest` 比只会显示成「最新 vplugins-0.1.8beta1」这种怪文，所以这三行固定显示「随整包发布」，不联网。补丁在 `Scripts/patch_shelf_update.py`，同样只在构建时改 runner 上的文件。

## 快捷指令

六条：播放、暂停、播放暂停、播放我喜欢的音乐、播放每日推荐、播放猜你喜欢。

只存在于 0.1.7 那个包。AppIntents 必须在编译期编进主程序并生成 `Metadata.appintents`，官方 0.1.8 的 ipa 里没有这份索引，二进制注入塞不进去，所以 0.1.8 包没有快捷指令。

实测：装好后打开「快捷指令」App 搜 Coda，六个动作都在；也可以对 Siri 说「用 Coda 播放我喜欢的音乐」。前提是先在 Coda 里登录过一次，否则会提示「先登录 Coda」。

## 构建

两条流水线，都在 GitHub Actions：

**`.github/workflows/build-app.yml`**（`macos-26` + Xcode 26.3）

1. 跑 `Scripts/strip_shelf_dynamic_cover.py`，从收纳清单里剥掉动态封面那一行，并把收纳版本抬到 2.49
2. 跑 `Scripts/patch_shelf_update.py`，把检测更新页里自带插件那三行改成「随整包发布」
3. `make all` 编译本仓库的 dylib 与 appex
4. 问一次上游 latest，取 CodaTweak 最新 release
5. 克隆歌词仓库（失败重试三次）并编译
6. 下载官方 `v0.1.7` 源码，把 `AppIntents/` 下的桥接与六条 AppShortcut 追进去
7. `Scripts/patch_ui.py` 打底栏圆形封面补丁
8. `xcodebuild` 编未签名 App，`pack_ipa.py` 注入插件并打包
9. 产物挂到 `build-latest` 预览版，失败时日志回写仓库

**`.github/workflows/pack-018.yml`**（`ubuntu-latest`，等 build-app 成功后自动跑）

下载官方 0.1.8-beta1 的 ipa 和最新的 0.1.7 包，由 `Scripts/build018.py` 做二进制注入：放 dylib、写 `LC_LOAD_DYLIB`、补 `NSSupportsLiveActivities` 与三个 URL scheme、构建号抬到 109、删掉失效的 `_CodeSignature`，然后校验包内结构（包括收纳里没有「动态封面」字样、检测更新页里带「随整包发布」），最后和 0.1.7 包一起发到 `plugins-0.1.8beta1`。

每次构建都会重新问一遍上游 latest，所以第三方插件不会停在旧版本。

## 目录

```
AppIntents/              快捷指令源码（编译期追进官方源码）
Sources/Shelf/           插件收纳
Sources/AutoPlay/        车机播放
Sources/LiveActivity/    实时活动宿主
Sources/Widget/          灵动岛扩展
Scripts/                 add_load_command / patch_plist / patch_ui / build018
                         strip_shelf_dynamic_cover / patch_shelf_update
.github/workflows/       build-app（0.1.7）、pack-018（0.1.8）
docs/                    技术说明与逆向分析
```

## 已知限制

1. 自动播放一类功能依赖私有 `MediaRemote`，只能自签或 TrollStore，App Store 版本用不了。
2. 实时活动依赖 appex 与主 App 同 team 重签，否则卡片不显示。
3. 0.1.8 包里的插件是按 0.1.7 编的，靠运行时方法交换挂上去，属于实验性兼容；个别开关可能无效，属预期。
4. 0.1.8 官方包原本带 `_CodeSignature`，注入后已删除，务必重签再装。
5. 动态封面的技术说明保留在 `docs/dynamic-cover.md`，仅作存档，当前构建不再注入。

## 鸣谢

- [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) — Coda 本体，注入目标与实现参照，AGPL-3.0
- [xxbcf/Coda](https://github.com/xxbcf/Coda)（`official-live` 分支）— 车机播放、实时活动、播放歌单桥接的方法来源
- [GJY1026/coda-lyrics](https://github.com/GJY1026/coda-lyrics) — 歌词增强
- [meizijiu-18/CodaTweak](https://github.com/meizijiu-18/CodaTweak) — CodaTweak
- [kang12138250-byte/coda-dynamic-cover](https://github.com/kang12138250-byte/coda-dynamic-cover)、[kang12138250-byte/CodaAudioFX](https://github.com/kang12138250-byte/CodaAudioFX) — 动态封面与音效增强（当前不注入）

## 许可

AGPL-3.0，与上游 Coda 一致。本仓库自制的插件是独立实现；收录的第三方插件版权归原作者，问题请去对应仓库反馈。
