#!/usr/bin/env python3
"""收纳页 2.52 的几处调整，放在 patch_shelf_dylib_lookup.py 之后跑。

1. 不再给「没装的插件」占一行：列表只列包里真实存在的插件。
2. 圆形封面（CodaArtRound）从「包里的插件，只能看」改成带开关的一行，
   开关写 CodaPlugins.plist 的 RoundEnabled。
3. 开关行右侧统一容器：开关固定在 0–51、箭头固定在 57–66，
   有没有设置页都用同一个宽度，所有行的开关严格对齐。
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

if NEW.splitlines()[2] in text:
    print("圆形封面已有开关，跳过")
elif OLD in text:
    text = text.replace(OLD, NEW, 1)
    print("圆形封面：已加开关（RoundEnabled）")
else:
    print("没找到扩展插件那段的样式，跳过开关")

# —— 3. 开关行右侧统一容器 ——
ACCESSORY_FUNC = '''/// 开关行统一右侧容器：开关固定占 0–51，箭头固定占 57–66。
/// 以前有设置页的行塞一个 73pt 的自定义容器、没有的直接挂 UISwitch，
/// 两边的开关右边缘差十几点，列表里看着就是歪的。
static UIView *CodaShelfSwitchAccessory(UISwitch *toggle, BOOL withChevron) {
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 66, 31)];
    toggle.frame = CGRectMake(0, 0, 51, 31);
    [holder addSubview:toggle];

    UIImageView *chevron = [[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"chevron.right"]];
    chevron.tintColor = UIColor.tertiaryLabelColor;
    chevron.contentMode = UIViewContentModeScaleAspectFit;
    chevron.frame = CGRectMake(57, 9, 9, 14);
    chevron.hidden = !withChevron;
    [holder addSubview:chevron];
    return holder;
}

'''

CELL_ANCHOR = "static char CodaShelfKeyAssociation;"
if "CodaShelfSwitchAccessory" in text:
    print("开关容器已统一，跳过")
elif CELL_ANCHOR in text:
    # 必须放在文件作用域：@implementation 里面不能定义 C 函数。
    text = text.replace(CELL_ANCHOR, CELL_ANCHOR + "\n\n" + ACCESSORY_FUNC.rstrip() + "\n", 1)
    print("已插入统一的开关容器")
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

NEW_ENABLE = '''        // 有没有设置页都用同一个右侧容器，各行开关严格对齐。
        cell.accessoryView = CodaShelfSwitchAccessory(toggle, row.pluginKey.length > 0);
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;'''

if NEW_ENABLE.splitlines()[1] in text:
    print("enableKey 行已用统一容器，跳过")
elif OLD_ENABLE in text:
    text = text.replace(OLD_ENABLE, NEW_ENABLE, 1)
    print("enableKey 行：改用统一容器")
else:
    print("没找到 enableKey 行的开关布局，跳过")

OLD_PLUGIN = '''            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;'''

NEW_PLUGIN = '''            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = CodaShelfSwitchAccessory(toggle, YES);
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;'''

if NEW_PLUGIN in text:
    print("pluginKey 行已用统一容器，跳过")
elif OLD_PLUGIN in text:
    text = text.replace(OLD_PLUGIN, NEW_PLUGIN, 1)
    print("pluginKey 行：改用统一容器")
else:
    print("没找到 pluginKey 行的开关布局，跳过")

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
