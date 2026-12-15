#!/usr/bin/env python3
"""收纳页的几处调整，放在 patch_shelf_dylib_lookup.py 之后跑。

1. 不再给「没装的插件」占一行：列表只列包里真实存在的插件。
2. 底栏圆形封面（CodaArtRound）改成带开关的一行：
   名字「底栏圆形封面」、说明「把底部播放器封面改为圆形」，
   开关写 CodaPlugins.plist 的 RoundEnabled；没有设置页，整行不跳转。
3. 开关行右侧只放开关，去掉箭头（chevron），所有行的开关右边缘对齐。
4. 关掉 CodaTweak / 歌词增强时提示需要重启（它们在启动时装 hook）。
5. 实时活动那一行的说明跟上新功能（封面 + 切歌按钮）。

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

# —— 2. 底栏圆形封面：改名、改介绍、挂开关、无设置页 ——
OLD = '''            meta.repo = CodaShelfMetaValue(data, @"repo");
            meta.browseOnly = YES;
            meta.summary = meta.repo.length > 0
                ? [NSString stringWithFormat:@"包里的插件（%@），点一下去作者仓库", file]
                : [NSString stringWithFormat:@"包里的插件（%@），收纳里没有它的设置页", file];'''

NEW = '''            meta.repo = CodaShelfMetaValue(data, @"repo");
            // 自带的功能插件也能一键关掉：开关直接写插件自己读的键。
            if ([pluginID isEqualToString:@"artround"]) {
                meta.name = @"底栏圆形封面";
                meta.key = @"底栏圆形封面";
                meta.repo = @"lanrenwanji/coda-plugins";
                meta.enableKey = @"RoundEnabled";
                // 没有自己的设置页：点行不跳转，只有右边一个开关。
                meta.browseOnly = YES;
                meta.summary = @"把底部播放器封面改为圆形";
            } else {
                meta.browseOnly = YES;
                meta.summary = meta.repo.length > 0
                    ? [NSString stringWithFormat:@"包里的插件（%@），点一下去作者仓库", file]
                    : [NSString stringWithFormat:@"包里的插件（%@），收纳里没有它的设置页", file];
            }'''

if "把底部播放器封面改为圆形" in text:
    print("底栏圆形封面已有开关，跳过")
elif OLD in text:
    text = text.replace(OLD, NEW, 1)
    print("底栏圆形封面：已改名 / 改介绍 / 加开关（RoundEnabled）")
else:
    print("没找到扩展插件那段的样式，跳过开关")

# —— 3. 开关行右侧只放开关，不要箭头 ——
ACCESSORY_FUNC = '''/// 开关行统一右侧容器：只放开关（0–51），不再带箭头。
/// 有设置页的行点整行仍可进入，但右侧不再显示 chevron。
static UIView *CodaShelfSwitchAccessory(UISwitch *toggle, BOOL withChevron) {
    (void)withChevron;
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    toggle.frame = CGRectMake(0, 0, 51, 31);
    [holder addSubview:toggle];
    return holder;
}

'''

CELL_ANCHOR = "static char CodaShelfKeyAssociation;"
if "CodaShelfSwitchAccessory" in text:
    print("开关容器已存在（旧构建残留），跳过")
elif CELL_ANCHOR in text:
    text = text.replace(CELL_ANCHOR, CELL_ANCHOR + "\n\n" + ACCESSORY_FUNC.rstrip() + "\n", 1)
    print("已插入只含开关的容器")
else:
    print("没找到 CodaShelfKeyAssociation，跳过开关容器")

OLD_ENABLE = '''        if (row.pluginKey.length > 0) {
            // 这个插件还有设置页：开关右边挂一个箭头，点行进去，开关本身照旧可点。
            UIImageView *chevron = [[UIImageView alloc] initWithImage:
                [UIImage systemImageNamed:@"chevron.right"]];
            chevron.tintColor = UIColor.tertiaryLabelColor;
            chevron.contentMode = UIViewContentModeScaleAspectFit;
            chevron.frame = CGRectMake(0, 9, 9, 14);
            toggle.frame = CGRectMake(22, 0, 51, 31);
            UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 73, 31)];
            [holder addSubview:chevron];
            [holder addSubview:toggle];
            cell.accessoryView = holder;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }'''

NEW_ENABLE = '''        // 只放开关，右侧不带箭头；没有设置页的行整行不可点。
        cell.accessoryView = CodaShelfSwitchAccessory(toggle, NO);
        cell.selectionStyle = row.pluginKey.length > 0
            ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;'''

if "只放开关，右侧不带箭头" in text:
    print("enableKey 行已处理，跳过")
elif OLD_ENABLE in text:
    text = text.replace(OLD_ENABLE, NEW_ENABLE, 1)
    print("enableKey 行：只放开关，去掉箭头")
else:
    print("没找到 enableKey 行的开关布局，跳过")

OLD_PLUGIN = '''            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;'''

NEW_PLUGIN = '''            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = CodaShelfSwitchAccessory(toggle, NO);
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;'''

if NEW_PLUGIN in text:
    print("pluginKey 行已处理，跳过")
elif OLD_PLUGIN in text:
    text = text.replace(OLD_PLUGIN, NEW_PLUGIN, 1)
    print("pluginKey 行：只放开关，去掉箭头")
else:
    print("没找到 pluginKey 行的开关布局，跳过")

# —— 3b. 带开关的行不挂仓库跳转 ——
OLD_BROWSE = '''        if (meta.browseOnly) {
            // 没有自己的设置页：点一下开作者仓库，别弹「没找到设置页」。
            row.pluginKey = nil;
            row.repoKey = meta.repo;
        }'''
NEW_BROWSE = '''        if (meta.browseOnly) {
            // 没有自己的设置页：点一下开作者仓库，别弹「没找到设置页」。
            // 带开关的行（底栏圆形封面）只有开关，不挂仓库跳转，点行不动。
            row.pluginKey = nil;
            row.repoKey = meta.enableKey.length > 0 ? nil : meta.repo;
        }'''
if "带开关的行（底栏圆形封面）只有开关" in text:
    print("browseOnly 行已处理，跳过")
elif OLD_BROWSE in text:
    text = text.replace(OLD_BROWSE, NEW_BROWSE, 1)
    print("browseOnly 行：带开关的不再跳仓库")
else:
    print("没找到 browseOnly 的 rebuild 片段，跳过")

# —— 4. 关掉这两个插件要重启才生效，提示一下 ——
OLD_ALERT = '''    if (!sender.isOn) {
        [self.tableView reloadData];
        [self presentAlertTitle:[NSString stringWithFormat:@"%@ 已关闭", pluginKey]
                         message:@"关闭后该插件立即停止工作：入口会提示已关闭，悬浮按钮与实时活动也会收起。重新打开即可恢复。"];
        return;
    }'''

NEW_ALERT = '''    if (!sender.isOn) {
        [self.tableView reloadData];
        BOOL needsRestart = [pluginKey containsString:@"Tweak"] || [pluginKey containsString:@"歌词"];
        NSString *message = needsRestart
            ? @"这个插件在启动时挂钩子，关掉后要退出 App 再打开才真正停用。重新打开同样需要再启动一次。"
            : @"关闭后该插件立即停止工作，重新打开即可恢复。";
        [self presentAlertTitle:[NSString stringWithFormat:@"%@ 已关闭", pluginKey]
                         message:message];
        return;
    }'''

if NEW_ALERT.splitlines()[2] in text:
    print("关闭提示已更新，跳过")
elif OLD_ALERT in text:
    text = text.replace(OLD_ALERT, NEW_ALERT, 1)
    print("关闭提示：CodaTweak / 歌词改为提示重启")
else:
    print("没找到关闭提示，跳过")

# —— 5. 实时活动的说明文字跟上新功能（封面 + 切歌按钮） ——
OLD_LIVE_SUMMARY = 'live.summary = @"锁屏与灵动岛显示当前播放，点击回到 Coda（源自 xxbcf/Coda）";'
NEW_LIVE_SUMMARY = 'live.summary = @"锁屏与灵动岛显示当前封面、进度，可上一首 / 播放暂停 / 下一首（源自 xxbcf/Coda）";'

if NEW_LIVE_SUMMARY in text:
    print("实时活动说明已更新，跳过")
elif OLD_LIVE_SUMMARY in text:
    text = text.replace(OLD_LIVE_SUMMARY, NEW_LIVE_SUMMARY, 1)
    print("实时活动说明：已改为封面 + 切歌按钮")
else:
    print("没找到实时活动说明，跳过")

PATH.write_text(text, encoding="utf-8")
print("完成")
