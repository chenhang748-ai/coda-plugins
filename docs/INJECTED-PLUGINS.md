# 当前注入清单（与发布对齐）

发布：`plugins-0.1.8beta1`，含 `Coda-0.1.7-Shortcuts-v56.ipa`（build 108）与 `Coda-0.1.8-beta1-Plugins.ipa`（build 109）。

| 插件 | 文件 | 位置 |
| --- | --- | --- |
| 插件收纳 2.49 | `CodaPluginShelf.dylib` | `Frameworks/` |
| 车机播放 | `CodaAutoPlay.dylib` | `Frameworks/` |
| 灵动岛实时活动 | `CodaLiveActivity.dylib` | `Frameworks/` |
| CodaTweak 1.33 | `CodaTweak.dylib` | `Frameworks/` |
| 歌词增强 1.76 | `CodaLyrics.dylib` | App 根目录 |
| 灵动岛扩展 | `CodaPluginsLiveActivity.appex` | `PlugIns/` |

不注入：`CodaDynamicCover.dylib`（动态封面）、`CodaAutoNext.dylib`（自动切歌）、`CodaAudioFX.dylib`（音效增强）。

构建时改两处收纳逻辑，源码里的 `CodaPluginShelf.m` 不动：

- `Scripts/strip_shelf_dynamic_cover.py`：剥掉收纳页清单里的动态封面那一行，版本抬到 2.49
- `Scripts/patch_shelf_update.py`：检测更新页里插件收纳的版本改成固定显示「随整包发布」，不再拿本仓库的 release tag（包名）当版本号
