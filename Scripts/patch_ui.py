#!/usr/bin/env python3
"""给 Coda 0.1.7 源码打界面补丁：底部迷你播放条的封面改成圆形，并支持灵动岛深链。

四处：
1. DesignSystem/Components.swift  PlayerArtworkFrame 的卡片形状：dock 用正圆。
   （iPad / Mac 的 DockedPlayerBar 走这个 modifier）
2. Features/Player/PlayerBar.swift  DockedPlayerBar 左右内边距 16 → 12，和上下一致。
3. Features/GlassTabBar.swift  iPhone 底栏迷你条 IOSMiniPlayerBar：
   封面从圆角 7 改成正圆，左右内边距改成和上下同值（非内联 6 / 内联 3）。
4. Features/IOSMainWindow.swift 处理 coda-plugins-x://open 深链，直接打开正在播放页。

用法：python3 Scripts/patch_ui.py <Coda 源码根目录>
"""
import pathlib
import sys

OLD_SHAPE = """    private var shape: RoundedRectangle {
        // Keep small portrait covers visibly rounded while scaling larger covers.
        let radius = style == .detail
            ? min(18, max(6, size * 18 / 340))
            : max(4, size * 5 / 40)
        return RoundedRectangle(cornerRadius: cornerRadius ?? radius, style: .continuous)
    }"""

NEW_SHAPE = """    private var shape: AnyShape {
        // 底栏封面用正圆，和播放页的大圆角分开；两者都裁在同一个容器边距里。
        if style == .dock {
            return AnyShape(Circle())
        }
        let radius = min(18, max(6, size * 18 / 340))
        return AnyShape(RoundedRectangle(cornerRadius: cornerRadius ?? radius, style: .continuous))
    }"""

OLD_DOCK_PAD = """            .padding(.horizontal, 16)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""

NEW_DOCK_PAD = """            .padding(.horizontal, 12)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""

OLD_MINI_CLIP = """                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)"""

NEW_MINI_CLIP = """                .clipShape(Circle())
                .mask(Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)"""

OLD_OPEN = """            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .loginSheet(isPresented: $showLogin)"""

NEW_OPEN = """            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .loginSheet(isPresented: $showLogin)
            // 灵动岛/锁屏卡片点开时走 coda-plugins-x://open，直接把正在播放页弹出来；
            // coda-plugins-x://airplay 先把 App 拉到前台，再弹出系统隔空播放面板。
            .onOpenURL { url in
                let scheme = url.scheme?.lowercased() ?? ""
                let host = url.host?.lowercased() ?? ""
                if scheme == "coda-plugins-x" || scheme == "coda-plugins" {
                    if host == "airplay" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                            _ = CodaLiveBridge.presentAirPlay()
                        }
                        return
                    }
                    if host == "like" {
                        _ = CodaLiveBridge.toggleLike()
                        return
                    }
                    player.showNowPlaying = true
                }
            }"""

OLD_MINI_PAD = """        .padding(.horizontal, presentation.isInline ? 8 : 12)
        .padding(.vertical, presentation.isInline ? 3 : 6)"""

NEW_MINI_PAD = """        // 左右内边距直接取和上下一样的值（非内联 6 / 内联 3），
        // 圆形封面才会四面等距；以前写成 4 / 8，左边比上下宽 1-2pt。
        .padding(.horizontal, presentation.isInline ? 3 : 6)
        .padding(.vertical, presentation.isInline ? 3 : 6)"""


def patch(path: pathlib.Path, old: str, new: str, label: str) -> None:
    text = path.read_text()
    if new in text:
        print(f"  {label}: 已经是补丁后的状态，跳过")
        return
    if old not in text:
        raise SystemExit(f"{label}: 找不到要替换的代码，源码结构变了，先检查 {path}")
    path.write_text(text.replace(old, new, 1))
    print(f"  {label}: 已替换")


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_ui.py <Coda 源码根目录>")
    root = pathlib.Path(sys.argv[1])
    components = root / "Sources/Coda/DesignSystem/Components.swift"
    player_bar = root / "Sources/Coda/Features/Player/PlayerBar.swift"
    glass_tab = root / "Sources/Coda/Features/GlassTabBar.swift"
    main_window = root / "Sources/Coda/Features/IOSMainWindow.swift"
    for path in (components, player_bar, glass_tab, main_window):
        if not path.exists():
            raise SystemExit(f"找不到源码文件: {path}")

    print("==> 播放器封面形状")
    patch(components, OLD_SHAPE, NEW_SHAPE, "dock 封面改正圆")
    patch(player_bar, OLD_DOCK_PAD, NEW_DOCK_PAD, "iPad/Mac 底栏内边距 16→12")

    print("==> iPhone 底栏迷你条")
    patch(glass_tab, OLD_MINI_CLIP, NEW_MINI_CLIP, "封面改正圆（clip + mask 双保险）")
    patch(glass_tab, OLD_MINI_PAD, NEW_MINI_PAD, "左右内边距对齐上下（6/3）")

    print("==> 灵动岛深链")
    patch(main_window, OLD_OPEN, NEW_OPEN, "打开 coda-plugins-x://open 直接进正在播放页")
    print("完成")


if __name__ == "__main__":
    main()
