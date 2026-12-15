#!/usr/bin/env python3
"""给 CodaTweak 源码打补丁：Safari 风格底栏的封面改成正圆、去掉方形灰底。

上游 buildMiddleCapsule 里封面是一个 30x30 的 UIImageView，圆角写死 6pt，
底色是 tertiarySystemFillColor。封面自己圆了，外面那圈 6pt 圆角的灰底还在，
看起来就是个方形框 —— 这就是要修的。

改两处：
  cornerRadius 6  →  kCoverSize / 2（正圆）
  backgroundColor tertiarySystemFillColor  →  clearColor

用法：python3 Scripts/patch_codatweak.py <CodaTweak 源码根目录>
"""
import pathlib
import sys

OLD = """    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = 6;
    cover.backgroundColor = [UIColor tertiarySystemFillColor];"""

NEW = """    cover.clipsToBounds = YES;
    // 底栏封面是正圆：圆角取边长一半，灰底换成透明，否则会露出一圈方形。
    cover.layer.cornerRadius = kCoverSize / 2.0;
    cover.backgroundColor = [UIColor clearColor];"""


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_codatweak.py <CodaTweak 源码根目录>")
    path = pathlib.Path(sys.argv[1]) / "src/CodaTweak.m"
    if not path.exists():
        raise SystemExit(f"找不到源码: {path}")

    text = path.read_text()
    if NEW in text:
        print("  封面已是正圆，跳过")
        return
    if OLD not in text:
        raise SystemExit(f"找不到 buildMiddleCapsule 里的封面样式，源码结构变了：{path}")

    path.write_text(text.replace(OLD, NEW, 1))
    print("  封面：cornerRadius 6 → kCoverSize/2，底色 → 透明")


if __name__ == "__main__":
    main()
