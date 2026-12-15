#!/usr/bin/env python3
"""修「检测更新」页里自带插件那一行。

插件收纳、车机播放、灵动岛都随整包发布，而 github.com/lanrenwanji/coda-plugins
的 release tag 是包名（build-latest、plugins-0.1.8beta1），拿去当版本号会显示成
「最新 vplugins-0.1.8beta1」。这里给这几行换成固定文案「随整包发布」，不联网比对。

构建时在编译 CodaPluginShelf.dylib 之前跑一次，只改 runner 上的工作区文件。
说明见 README 的「检测更新页」一节。
"""
# 2026-12-15：上一次构建因子没有拿到 macOS runner（容量不足）失败，重新触发。
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m"

ANCHOR = '''    if (item.loading) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · 正在检测…",'''

BLOCK = '''    // 自带插件随整包发布，仓库的 release tag 是包名而不是版本号，
    // 拿它比对只会显示成「vplugins-0.1.8beta1」。这里直接给固定文案，不联网。
    if ([item.repo isEqualToString:@"lanrenwanji/coda-plugins"]) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · 随整包发布",
                                     CodaShelfUpdateText(item.current, @"当前 ")];
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

'''

src = open(PATH, encoding="utf-8").read()
if "随整包发布" in src:
    print("已经打过补丁，跳过")
else:
    count = src.count(ANCHOR)
    if count != 1:
        raise SystemExit("锚点数量异常：%d（期望 1）" % count)
    src = src.replace(ANCHOR, BLOCK + ANCHOR, 1)
    with open(PATH, "w", encoding="utf-8") as handle:
        handle.write(src)
    print("已插入「随整包发布」分支")
