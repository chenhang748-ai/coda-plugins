#!/usr/bin/env python3
"""从插件收纳的清单里删掉「动态封面」这一行，并把收纳自身版本抬一档。

构建时在编译 CodaPluginShelf.dylib 之前跑一次，只改 runner 上的工作区文件，
仓库里的源码保持原样。
"""
import re
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m"
VERSION_FROM, VERSION_TO = "2.47", "2.53"

src = open(PATH, encoding="utf-8").read()
block = re.compile(r"\n[ \t]*// 动态封面：收录进来.*?\n[ \t]*\}\n", re.S)
new, count = block.subn("\n", src)
if count:
    print("已删除动态封面条目 %d 处" % count)
else:
    print("没找到动态封面条目，可能已经删过")

new = new.replace(VERSION_FROM, VERSION_TO)
with open(PATH, "w", encoding="utf-8") as handle:
    handle.write(new)
print("版本号 %s -> %s" % (VERSION_FROM, VERSION_TO))
