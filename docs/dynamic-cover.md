# 动态封面（第三方收录）

上游：[kang12138250-byte/coda-dynamic-cover](https://github.com/kang12138250-byte/coda-dynamic-cover)

## 它做什么

- hook `MPNowPlayingInfoCenter` 的 `setNowPlayingInfo:`，在锁屏 / 灵动岛补一个 3:4 动画封面。
- 匹配链路：从 Coda 的 Cookie 里取网易云 `MUSIC_U`（`NSHTTPCookieStorage`、`NSMutableURLRequest`、`WKWebView` 三处都会抓）→ 按「歌名 + 歌手」搜网易云 songID → 取动态封面视频 → 裁成 3:4 → 缓存到 `Documents` 下 → 用 `MPMediaItemAnimatedArtwork` 注入 `MPNowPlayingInfoProperty3x4AnimatedArtwork`。
- 兜底：视频取不到时用原方形封面居中裁一张 540×720 预览图，保证系统拿到的预览不是 0×0。
- 日志：`Documents/CodaCoverLog.txt`，匹配、下载、裁剪、注入每一步都有时间戳。排查时先看它。

## 硬性前提

1. **iOS 26 及以上**：`MPMediaItemAnimatedArtwork` 与 `MPNowPlayingInfoProperty3x4AnimatedArtwork` 是 iOS 26 才有的 API，低版本只会打印「当前系统不支持动态封面 Key」后返回。
2. **Coda 里登录过网易云音乐**：`MUSIC_U` 来自网易云账号，没有就找不到 songID。
3. **只在锁屏 / 灵动岛生效**：它改的是 Now Playing 信息，不动 App 内播放页的封面。

## 编译

上游仓库没有 Release 产物，只有 GitHub Actions 的编译条件，需要自己编：

```bash
git clone --depth 1 https://github.com/kang12138250-byte/coda-dynamic-cover.git
cd coda-dynamic-cover
xcrun -sdk iphoneos clang -arch arm64 -shared -fobjc-arc \
  -miphoneos-version-min=16.0 \
  -install_name @executable_path/Frameworks/CodaDynamicCover.dylib \
  -framework Foundation -framework UIKit -framework MediaPlayer \
  -framework AVFoundation -framework CoreGraphics -framework CoreMedia \
  CodaDynamicCover.m -o CodaDynamicCover.dylib
```

**注意 SDK**：源码引用 iOS 26 的类与常量，编译必须用 **iOS 26 SDK（Xcode 26）**。本仓库 CI 是 `macos-15` / Xcode 16.4 / iOS 18.5 SDK，编不出来；要么把这一步单独放到 Xcode 26 的机器（或 `macos-26` runner）上，要么本地 Xcode 26 编好再把 dylib 放进 `build/`。

## 注入

`Scripts/inject.sh` 已经按「有就装、没有就跳过」的方式处理：

```bash
cp build/CodaDynamicCover.dylib "$APP/Frameworks/"
python3 Scripts/add_load_command.py "$BIN" "@executable_path/Frameworks/CodaDynamicCover.dylib"
```

签名同其它 dylib，重签整包时不要漏掉。

## 已知问题

- 依赖网易云登录态；退出网易云账号后新歌不会再匹配（已缓存的仍能显示）。
- 视频下载是同步阻塞在后台队列，弱网时锁屏封面会晚几秒才动，属正常。
- 缓存没有上限，长期使用会占 `Documents`；清缓存要手动删 `Documents` 下的 `*_3x4.mp4`。
