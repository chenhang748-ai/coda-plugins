#!/usr/bin/env python3
"""收纳页 2.52 的两处调整，放在 patch_shelf_dylib_lookup.py 之后跑。

1. 不再给「没装的插件」占一行：列表只列包里真实存在的插件。
   （原先动态封面/音效增强/自动切歌没装也会显示成「未安装」。）
2. 圆形封面（CodaArtRound）从「包里的插件，只能看」改成带开关的一行，
   开关写 CodaPlugins.plist 的 RoundEnabled，关掉后两部分一起停。

用法：python3 Scripts/patch_shelf_extras.py Sources/Shelf/CodaPluginShelf.m
"""
import pathlib
import sys

PATH = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m")
text = PATH.read_text(encoding="utf-8")

# —— 1. 删掉补「未安装」的那一段 ——
START = "    // 清单里没写、包里也没有的已知插件，也占一行标「未安装」。"
END = "    return extra;"
if START in text:
    start = text.index(START)
    end = text.index(END, start)
    text = text[:start] + text[end:]
    print("已去掉「未安装」补行")
else:
    print("没找到「未安装」补行，可能已经处理过")

# —— 2. 圆形封面挂开关 ——
OLD = '''            meta.repo = CodaShelfMetaValue(data, @"repo");
            meta.browseOnly = YES;
            meta.summary = meta.repo.length > 0
                ? [NSString stringWithFormat:@"包里的插件（%@），点一下去作者仓库", file]
                : [NSString stringWithFormat:@"包里的插件（%@），收纳里没有它的设置页", file];'''

NEW = '''            meta.repo = CodaShelfMetaValue(data, @"repo");
            // 自带的功能插件也能一键关掉：开关直接写插件自己读的键。
            if ([pluginID isEqualToString:@"artround"]) {
                meta.enableKey = @"RoundEnabled";
                meta.browseOnly = NO;
                meta.summary = @"把正在播放的封面改成圆形：灵动岛 / 锁屏的小图裁圆，底栏的方形封面底也一起圆掉";
            } else {
                meta.browseOnly = YES;
                meta.summary = meta.repo.length > 0
                    ? [NSString stringWithFormat:@"包里的插件（%@），点一下去作者仓库", file]
                    : [NSString stringWithFormat:@"包里的插件（%@），收纳里没有它的设置页", file];
            }'''

if 'meta.enableKey = @"RoundEnabled"' in text:
    print("圆形封面已有开关，跳过")
elif OLD in text:
    text = text.replace(OLD, NEW, 1)
    print("圆形封面：已加开关（RoundEnabled）")
else:
    print("没找到扩展插件那段的样式，跳过开关")

PATH.write_text(text, encoding="utf-8")
print("完成")
