#!/usr/bin/env python3
"""给 Coda 0.1.7 源码打界面补丁。

目前只做一件事：底部迷你播放栏的专辑封面改成圆形，并且让它的上、下、左边距
都和播放栏容器的内边距一致（64pt 高的栏 + 40pt 圆的封面 + 左右各 12pt）。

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

OLD_PAD = """            .padding(.horizontal, 16)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""

NEW_PAD = """            .padding(.horizontal, 12)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""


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
    for path in (components, player_bar):
        if not path.exists():
            raise SystemExit(f"找不到源码文件: {path}")
    print("==> 底栏圆形封面")
    patch(components, OLD_SHAPE, NEW_SHAPE, "封面形状")
    patch(player_bar, OLD_PAD, NEW_PAD, "底栏左右边距")
    print("完成")


if __name__ == "__main__":
    main()
