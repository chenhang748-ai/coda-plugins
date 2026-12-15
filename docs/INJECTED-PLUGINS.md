# 当前注入清单（与发布对齐）

发布：`plugins-0.1.8beta1`，含 `Coda-0.1.7-Shortcuts-v55.ipa`（build 107）与 `Coda-0.1.8-beta1-Plugins.ipa`（build 108）。

| 插件 | 文件 | 位置 |
| --- | --- | --- |
| 插件收纳 2.48 | `CodaPluginShelf.dylib` | `Frameworks/` |
| 车机播放 | `CodaAutoPlay.dylib` | `Frameworks/` |
| 灵动岛实时活动 | `CodaLiveActivity.dylib` | `Frameworks/` |
| CodaTweak 1.32 | `CodaTweak.dylib` | `Frameworks/` |
| 歌词增强 1.76 | `CodaLyrics.dylib` | App 根目录 |
| 灵动岛扩展 | `CodaPluginsLiveActivity.appex` | `PlugIns/` |

不注入：`CodaDynamicCover.dylib`（动态封面）、`CodaAutoNext.dylib`（自动切歌）、`CodaAudioFX.dylib`（音效增强）。
收纳页清单在构建时由 `Scripts/strip_shelf_dynamic_cover.py` 剥掉动态封面那一行，源码里的 `CodaPluginShelf.m` 不改。