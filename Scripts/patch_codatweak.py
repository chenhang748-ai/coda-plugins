#!/usr/bin/env python3
"""给 CodaTweak 源码打补丁：底栏封面改成正圆、去掉方形灰底，并放大到四周留白一致。

上游有两处自绘封面（buildMiddleCapsule 的 Safari 胶囊、
drawnBuildPlayerContentInGlass: 的玻璃播放器），都是 30x30 的 UIImageView，
圆角写死 6pt，底色是 tertiarySystemFillColor。封面自己圆了，外面那圈 6pt
圆角的灰底还在，看起来就是个方形框；而且 30pt 放在 49pt 高的胶囊里明显偏小，
左右边距（8）又和上下边距（3 + 2.5）对不上。

改三件事：
  1. cornerRadius 6  →  kCoverSize / 2（正圆）
  2. backgroundColor tertiarySystemFillColor  →  clearColor
  3. kCoverSize 30 → 38，两个容器的 leading 8 → kCoverInset(5.5)
     这样圆形离胶囊左右和上下都是 5.5pt，四面等距。

用法：python3 Scripts/patch_codatweak.py <CodaTweak 源码根目录>
"""
import pathlib
import sys

# 1) 封面样式：正圆 + 透明底（两个容器各一处）
OLD_STYLE = """    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = 6;
    cover.backgroundColor = [UIColor tertiarySystemFillColor];"""

NEW_STYLE = """    cover.clipsToBounds = YES;
    // 底栏封面是正圆：圆角取边长一半，灰底换成透明，否则会露出一圈方形。
    cover.layer.cornerRadius = kCoverSize / 2.0;
    cover.backgroundColor = [UIColor clearColor];"""

# 2) 封面尺寸与四周留白
OLD_SIZE = "static const CGFloat kCoverSize = 30.0;"

NEW_SIZE = """// 底栏封面的左右留白和上下留白取同一个值：38pt 的圆放在 49pt 高的胶囊里，
// 上下各 5.5pt；两个容器的 leading 也改成 5.5，四面等距。原来写死 30x30 偏小。
// 这里写数值而不是 kBarHeight - kCoverInset * 2：.m 是 C 语义，静态变量的初始化器
// 必须是编译期常量，引用另一个 const 变量会报 initializer element is not a constant。
static const CGFloat kCoverInset = 5.5;
static const CGFloat kCoverSize = 38.0;  // kBarHeight(49) - kCoverInset * 2"""

OLD_LEADING_CAPSULE = (
    "[content.leadingAnchor constraintEqualToAnchor:capsule.contentView.leadingAnchor constant:8]"
)
NEW_LEADING_CAPSULE = (
    "[content.leadingAnchor constraintEqualToAnchor:capsule.contentView.leadingAnchor "
    "constant:kCoverInset]"
)

OLD_LEADING_GLASS = (
    "[content.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor constant:8]"
)
NEW_LEADING_GLASS = (
    "[content.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor "
    "constant:kCoverInset]"
)


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_codatweak.py <CodaTweak 源码根目录>")
    path = pathlib.Path(sys.argv[1]) / "src/CodaTweak.m"
    if not path.exists():
        raise SystemExit(f"找不到源码: {path}")

    text = path.read_text()
    changed = []

    # 封面样式
    if NEW_STYLE in text and OLD_STYLE not in text:
        print("  封面已是正圆，跳过")
    elif OLD_STYLE not in text:
        raise SystemExit(f"找不到封面样式代码，源码结构变了：{path}")
    else:
        count = text.count(OLD_STYLE)
        text = text.replace(OLD_STYLE, NEW_STYLE)
        changed.append("圆角/底色 %d 处" % count)

    # 封面尺寸
    if "static const CGFloat kCoverInset = 5.5;" in text:
        print("  封面尺寸已放大，跳过")
    elif OLD_SIZE not in text:
        raise SystemExit(f"找不到 kCoverSize 定义，源码结构变了：{path}")
    else:
        text = text.replace(OLD_SIZE, NEW_SIZE)
        changed.append("封面 30 → 38")

    # 两处容器的 leading
    for old, new, label in (
        (OLD_LEADING_CAPSULE, NEW_LEADING_CAPSULE, "胶囊 leading"),
        (OLD_LEADING_GLASS, NEW_LEADING_GLASS, "玻璃胶囊 leading"),
    ):
        if new in text:
            print("  %s 已是 kCoverInset，跳过" % label)
            continue
        if old not in text:
            raise SystemExit(f"找不到{label}约束（{old}），源码结构变了：{path}")
        text = text.replace(old, new)
        changed.append("%s 8 → kCoverInset" % label)

    path.write_text(text)
    if changed:
        print("  CodaTweak 底栏封面：" + "，".join(changed))
    else:
        print("  CodaTweak 底栏封面无需改动")


if __name__ == "__main__":
    main()
