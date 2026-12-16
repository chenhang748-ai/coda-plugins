#!/usr/bin/env python3
"""收纳页的几处调整，放在 patch_shelf_dylib_lookup.py 之后跑。

1. 不再给「没装的插件」占一行：列表只列包里真实存在的插件。
2. 底栏圆形封面（CodaArtRound）改成带开关的一行。
3. 开关行右侧只放开关，去掉箭头。
4. 关掉 CodaTweak / 歌词增强时提示需要重启。
5. 实时活动那一行的说明跟上新功能。
6. 音频会话保护：不抢其他 App 的播放。
"""
import pathlib
import sys

PATH = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m")
text = PATH.read_text(encoding="utf-8")

START = "    // 清单里没写、包里也没有的已知插件，也占一行标「未安装」。"
END = "    return extra;"
if START in text:
    start = text.index(START)
    end = text.index(END, start)
    text = text[:start] + text[end:]
    print("已去掉「未安装」补行")
else:
    print("没找到「未安装」补行，可能已经处理过")

OLD = '''            meta.repo = CodaShelfMetaValue(data, @"repo");
            meta.browseOnly = YES;
            meta.summary = meta.repo.length > 0
                ? [NSString stringWithFormat:@"包里的插件（%@），点一下去作者仓库", file]
                : [NSString stringWithFormat:@"包里的插件（%@），收纳里没有它的设置页", file];'''

NEW = '''            meta.repo = CodaShelfMetaValue(data, @"repo");
            if ([pluginID isEqualToString:@"artround"]) {
                meta.name = @"底栏圆形封面";
                meta.key = @"底栏圆形封面";
                meta.repo = @"lanrenwanji/coda-plugins";
                meta.enableKey = @"RoundEnabled";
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
    print("底栏圆形封面：已改名 / 改介绍 / 加开关")
else:
    print("没找到扩展插件那段的样式，跳过开关")

ACCESSORY_FUNC = '''static UIView *CodaShelfSwitchAccessory(UISwitch *toggle, BOOL withChevron) {
    (void)withChevron;
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    toggle.frame = CGRectMake(0, 0, 51, 31);
    [holder addSubview:toggle];
    return holder;
}

'''
CELL_ANCHOR = "static char CodaShelfKeyAssociation;"
if "CodaShelfSwitchAccessory" in text:
    print("开关容器已存在，跳过")
elif CELL_ANCHOR in text:
    text = text.replace(CELL_ANCHOR, CELL_ANCHOR + "\n\n" + ACCESSORY_FUNC.rstrip() + "\n", 1)
    print("已插入只含开关的容器")
else:
    print("没找到 CodaShelfKeyAssociation，跳过开关容器")

OLD_ENABLE = '''        if (row.pluginKey.length > 0) {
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

NEW_ENABLE = '''        cell.accessoryView = CodaShelfSwitchAccessory(toggle, NO);
        cell.selectionStyle = row.pluginKey.length > 0
            ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;'''
if "只放开关" in text or "CodaShelfSwitchAccessory(toggle, NO)" in text:
    if OLD_ENABLE in text:
        text = text.replace(OLD_ENABLE, NEW_ENABLE, 1)
        print("enableKey 行：只放开关，去掉箭头")
    else:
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
if OLD_PLUGIN in text:
    text = text.replace(OLD_PLUGIN, NEW_PLUGIN, 1)
    print("pluginKey 行：只放开关，去掉箭头")
else:
    print("pluginKey 行已处理或未找到，跳过")

OLD_BROWSE = '''        if (meta.browseOnly) {
            row.pluginKey = nil;
            row.repoKey = meta.repo;
        }'''
NEW_BROWSE = '''        if (meta.browseOnly) {
            row.pluginKey = nil;
            row.repoKey = meta.enableKey.length > 0 ? nil : meta.repo;
        }'''
if OLD_BROWSE in text:
    text = text.replace(OLD_BROWSE, NEW_BROWSE, 1)
    print("browseOnly 行：带开关的不再跳仓库")
else:
    print("browseOnly 行已处理或未找到，跳过")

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
if OLD_ALERT in text:
    text = text.replace(OLD_ALERT, NEW_ALERT, 1)
    print("关闭提示：CodaTweak / 歌词改为提示重启")
else:
    print("关闭提示已处理或未找到，跳过")

OLD_LIVE_SUMMARY = 'live.summary = @"锁屏与灵动岛显示当前播放，点击回到 Coda（源自 xxbcf/Coda）";'
NEW_LIVE_SUMMARY = 'live.summary = @"锁屏与灵动岛显示当前封面、进度，可上一首 / 播放暂停 / 下一首（源自 xxbcf/Coda）";'
if OLD_LIVE_SUMMARY in text:
    text = text.replace(OLD_LIVE_SUMMARY, NEW_LIVE_SUMMARY, 1)
    print("实时活动说明已更新")
else:
    print("实时活动说明已处理或未找到，跳过")

if "CodaShelfAudioInterrupted" in text:
    print("音频会话保护已存在，跳过")
else:
    text = text.replace("static BOOL CodaShelfAppBackgrounded = NO;", "static BOOL CodaShelfAppBackgrounded = NO;\nstatic BOOL CodaShelfAudioInterrupted = NO;", 1)
    helper = r"""static BOOL CodaShelfBridgeNumber(NSString *selectorName, BOOL fallback) {
    Class cls = NSClassFromString(@"CodaLiveBridge");
    if (!cls) return fallback;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = class_getClassMethod(cls, sel);
    if (!method) return fallback;
    typedef id (*Fn)(id, SEL);
    id result = ((Fn)method_getImplementation(method))((id)cls, sel);
    if ([result isKindOfClass:[NSNumber class]]) return [(NSNumber *)result boolValue];
    return fallback;
}

static BOOL CodaShelfCodaOwnsAudio(void) {
    if (!NSClassFromString(@"CodaLiveBridge")) return YES;
    if (CodaShelfBridgeNumber(@"isOtherAudioPlaying", NO)) return NO;
    return CodaShelfBridgeNumber(@"isCodaPlaying", NO);
}

"""
    text = text.replace("static BOOL CodaShelfPlayingNow(void) {", helper + "static BOOL CodaShelfPlayingNow(void) {\n    if (!CodaShelfCodaOwnsAudio()) return NO;", 1)
    text = text.replace("static void CodaShelfSendPlayCommand(void) {\n    static dispatch_once_t once;", "static void CodaShelfSendPlayCommand(void) {\n    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;\n    static dispatch_once_t once;", 1)
    text = text.replace("static BOOL CodaShelfShouldHoldPause(void) {\n    if (!CodaShelfAppBackgrounded) return NO;", "static BOOL CodaShelfShouldHoldPause(void) {\n    if (CodaShelfAudioInterrupted) return NO;\n    if (!CodaShelfAppBackgrounded) return NO;\n    if (!CodaShelfPlayingNow()) return NO;", 1)
    text = text.replace('    if (!active && CodaShelfShouldHoldPause() && CodaShelfBool(@"KeepPlayingWhenLocked", YES)) {', '    if (active) CodaShelfAudioInterrupted = NO;\n    if (!active && CodaShelfShouldHoldPause() && CodaShelfBool(@"KeepPlayingWhenLocked", YES) && CodaShelfPlayingNow() && !CodaShelfAudioInterrupted) {', 1)
    text = text.replace("    if (session.category == nil) return;\n    [session setActive:YES error:nil];", "    if (session.category == nil) return;\n    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;\n    [session setActive:YES error:nil];", 1)
    text = text.replace('if (CodaShelfBool(@"KeepPlayingWhenLocked", YES)) CodaShelfSendPlayCommand();', 'if (CodaShelfBool(@"KeepPlayingWhenLocked", YES) && !CodaShelfAudioInterrupted && CodaShelfPlayingNow()) CodaShelfSendPlayCommand();', 1)
    text = text.replace("        CodaShelfAppBackgrounded = NO;\n        [weakSelf activatePlaybackSession];", "        CodaShelfAppBackgrounded = NO;\n        if (CodaShelfPlayingNow()) [weakSelf activatePlaybackSession];", 1)
    old_obs = """    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
        [weakSelf activatePlaybackSession];
    }];"""
    new_obs = """    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan) {
            CodaShelfAudioInterrupted = YES;
        }
    }];"""
    if old_obs in text:
        text = text.replace(old_obs, new_obs, 1)
    print("音频会话保护：已禁止抢回其他 App 播放")
PATH.write_text(text, encoding="utf-8")
print("完成")
