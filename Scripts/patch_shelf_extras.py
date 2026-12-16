#!/usr/bin/env python3
"""收纳页的几处调整，放在 patch_shelf_dylib_lookup.py 之后跑。"""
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
if "把底部播放器封面改为圆形" not in text and OLD in text:
    text = text.replace(OLD, NEW, 1)

ACCESSORY_FUNC = '''static UIView *CodaShelfSwitchAccessory(UISwitch *toggle, BOOL withChevron) {
    (void)withChevron;
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    toggle.frame = CGRectMake(0, 0, 51, 31);
    [holder addSubview:toggle];
    return holder;
}

'''
CELL_ANCHOR = "static char CodaShelfKeyAssociation;"
if "CodaShelfSwitchAccessory" not in text and CELL_ANCHOR in text:
    text = text.replace(CELL_ANCHOR, CELL_ANCHOR + "\n\n" + ACCESSORY_FUNC.rstrip() + "\n", 1)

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
if OLD_ENABLE in text:
    text = text.replace(OLD_ENABLE, NEW_ENABLE, 1)
OLD_PLUGIN = '''            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;'''
NEW_PLUGIN = '''            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = CodaShelfSwitchAccessory(toggle, NO);
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;'''
if OLD_PLUGIN in text:
    text = text.replace(OLD_PLUGIN, NEW_PLUGIN, 1)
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
OLD_LIVE_SUMMARY = 'live.summary = @"锁屏与灵动岛显示当前播放，点击回到 Coda（源自 xxbcf/Coda）";'
NEW_LIVE_SUMMARY = 'live.summary = @"锁屏与灵动岛显示当前封面、进度，可上一首 / 播放暂停 / 下一首（源自 xxbcf/Coda）";'
if OLD_LIVE_SUMMARY in text:
    text = text.replace(OLD_LIVE_SUMMARY, NEW_LIVE_SUMMARY, 1)

if "CodaShelfAudioInterrupted" not in text:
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

# —— 7. 实时活动设置页：锁屏 / 灵动岛分成两个独立开关 ——
OLD_ROWS = '- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 1; }'
NEW_ROWS = '- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 2 : 1; }'
if OLD_ROWS in text and 'LiveActivityLockScreenEnabled' not in text:
    text = text.replace(OLD_ROWS, NEW_ROWS, 1)
OLD_CELL = '''    if (indexPath.section == 0) {
        cell.textLabel.text = @"功能开关";
        cell.detailTextLabel.text = self.explain;
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = CodaShelfBool(self.prefKey, YES);
        objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, self.prefKey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else {
        cell.textLabel.text = @"说明";
        cell.detailTextLabel.text = @"开关写入 Documents/CodaPlugins.plist，重启 App 后完全生效。";
    }'''
NEW_CELL = '''    if (indexPath.section == 0) {
        BOOL isLock = indexPath.row == 0;
        NSString *key = isLock ? @"LiveActivityLockScreenEnabled" : @"LiveActivityDynamicIslandEnabled";
        cell.textLabel.text = isLock ? @"锁屏显示" : @"灵动岛显示";
        cell.detailTextLabel.text = isLock ? @"在锁屏显示实时活动卡片" : @"在灵动岛显示当前播放与歌词";
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = CodaShelfBool(key, CodaShelfBool(@"LiveActivityEnabled", YES));
        objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else {
        cell.textLabel.text = @"说明";
        cell.detailTextLabel.text = @"两个开关分别控制锁屏卡片与灵动岛；都关闭时会收起实时活动，修改后即时生效。";
    }'''
if OLD_CELL in text and 'LiveActivityLockScreenEnabled' not in text:
    text = text.replace(OLD_CELL, NEW_CELL, 1)
    print("实时活动设置页：已拆成锁屏 / 灵动岛两个开关")
PATH.write_text(text, encoding="utf-8")

# —— 8. 实时活动内容状态与配置 ——
pathlib.Path("Sources/LiveActivity/CodaPluginsActivityAttributes.swift").write_text('''import ActivityKit
import Foundation

@available(iOS 16.2, *)
public struct CodaPluginsActivityAttributesV2: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var title: String
        public var subtitle: String
        public var isPlaying: Bool
        public var artworkBase64: String?
        public var duration: Double
        public var elapsed: Double
        public var timestamp: Date
        public var wavePhase: Int
        public var isLoved: Bool?
        public var lyricTimes: [Double]?
        public var lyricTexts: [String]?
        public var waveLevels: [Double]?
        public var showLockScreen: Bool?
        public var showDynamicIsland: Bool?

        public init(title: String,
                    subtitle: String,
                    isPlaying: Bool,
                    artworkBase64: String? = nil,
                    duration: Double = 0,
                    elapsed: Double = 0,
                    timestamp: Date = Date(),
                    wavePhase: Int = 0,
                    isLoved: Bool = false,
                    lyricTimes: [Double]? = nil,
                    lyricTexts: [String]? = nil,
                    waveLevels: [Double]? = nil,
                    showLockScreen: Bool? = nil,
                    showDynamicIsland: Bool? = nil) {
            self.title = title
            self.subtitle = subtitle
            self.isPlaying = isPlaying
            self.artworkBase64 = artworkBase64
            self.duration = duration
            self.elapsed = elapsed
            self.timestamp = timestamp
            self.wavePhase = wavePhase
            self.isLoved = isLoved
            self.lyricTimes = lyricTimes
            self.lyricTexts = lyricTexts
            self.waveLevels = waveLevels
            self.showLockScreen = showLockScreen
            self.showDynamicIsland = showDynamicIsland
        }
    }

    public var appName: String
    public init(appName: String) { self.appName = appName }
}
''', encoding="utf-8")

la_path = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = la_path.read_text(encoding="utf-8")
if "LiveActivityLockScreenEnabled" not in la:
    la = la.replace("CodaVer|LiveActivity|1.13", "CodaVer|LiveActivity|1.14", 1)
    la = la.replace("    private var lastPushedLoved: Bool?\n", "    private var lastPushedLoved: Bool?\n    private var lastShowLock: Bool?\n    private var lastShowIsland: Bool?\n", 1)
    la = la.replace("    private func tick() {\n        guard CodaLiveActivityConfig.enabled else { end(); return }\n", "    private func tick() {\n        guard CodaLiveActivityConfig.enabled else { end(); return }\n        let showLock = CodaLiveActivityConfig.lockScreenEnabled\n        let showIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n", 1)
    la = la.replace("        let critical = trackChanged || playing != lastPlaying || artChanged || loveChanged || durationChanged || seeked\n", "        let surfaceChanged = lastShowLock != showLock || lastShowIsland != showIsland\n        let critical = trackChanged || playing != lastPlaying || artChanged || loveChanged || durationChanged || seeked || surfaceChanged\n", 1)
    old_state = "        CodaPluginsActivityAttributesV2.ContentState(title: title, subtitle: subtitle, isPlaying: playing, artworkBase64: lastArtworkBase64, duration: duration, elapsed: elapsed, timestamp: Date(), wavePhase: wavePhase, isLoved: loved, lyricTimes: currentLyricTimes, lyricTexts: currentLyricTexts, waveLevels: waveLevels)"
    new_state = "        CodaPluginsActivityAttributesV2.ContentState(title: title, subtitle: subtitle, isPlaying: playing, artworkBase64: lastArtworkBase64, duration: duration, elapsed: elapsed, timestamp: Date(), wavePhase: wavePhase, isLoved: loved, lyricTimes: currentLyricTimes, lyricTexts: currentLyricTexts, waveLevels: waveLevels, showLockScreen: CodaLiveActivityConfig.lockScreenEnabled, showDynamicIsland: CodaLiveActivityConfig.dynamicIslandEnabled)"
    if old_state in la:
        la = la.replace(old_state, new_state, 1)
    la = la.replace("            lastPushedLoved = loved\n", "            lastPushedLoved = loved\n            lastShowLock = CodaLiveActivityConfig.lockScreenEnabled\n            lastShowIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n", 1)
    la = la.replace("        lastPushedLoved = loved\n        var contentState", "        lastPushedLoved = loved\n        lastShowLock = CodaLiveActivityConfig.lockScreenEnabled\n        lastShowIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n        var contentState", 1)
    la = la.replace("        waveLevels = nil\n        if let activity {", "        waveLevels = nil\n        lastShowLock = nil\n        lastShowIsland = nil\n        if let activity {", 1)
    start = la.find("enum CodaLiveActivityConfig {")
    end = la.find('@_cdecl("CodaLiveActivityBootstrap")', start)
    if start >= 0 and end > start:
        cfg = '''enum CodaLiveActivityConfig {
    private static var dict: [String: Any] {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return [:] }
        guard let data = try? Data(contentsOf: documents.appendingPathComponent("CodaPlugins.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else { return [:] }
        return dict
    }
    private static func boolValue(_ key: String) -> Bool? {
        guard let value = dict[key] else { return nil }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String { return (string as NSString).boolValue }
        return nil
    }
    private static var masterDisabled: Bool { boolValue("LiveActivityDisabled") == true }
    private static var legacyEnabled: Bool { boolValue("LiveActivityEnabled") ?? true }
    static var lockScreenEnabled: Bool {
        if masterDisabled { return false }
        if let value = boolValue("LiveActivityLockScreenEnabled") { return value }
        return legacyEnabled
    }
    static var dynamicIslandEnabled: Bool {
        if masterDisabled { return false }
        if let value = boolValue("LiveActivityDynamicIslandEnabled") { return value }
        return legacyEnabled
    }
    static var enabled: Bool { lockScreenEnabled || dynamicIslandEnabled }
}

'''
        la = la[:start] + cfg + la[end:]
    la_path.write_text(la, encoding="utf-8")

w_path = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = w_path.read_text(encoding="utf-8")
if "showLockScreen" not in w:
    old_top = '''        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self) { context in
            LockScreenCard(state: context.state)
                .widgetURL(codaOpenURL)
                .activityBackgroundTint(Color.white.opacity(0.10))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CodaOpenLink(url: codaOpenURL) { ArtworkBox(base64: context.state.artworkBase64, size: 52) }
                        .padding(.leading, 8).padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    CodaOpenLink(url: codaOpenURL) {
                        VStack(alignment: .leading, spacing: 2) {
                            LyricTitleText(state: context.state, font: .system(size: 17, weight: .semibold))
                            Text(context.state.subtitle).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CodaOpenLink(url: codaOpenURL) {
                        EqualizerBars(playing: context.state.isPlaying, phase: context.state.wavePhase, height: 20, levels: context.state.waveLevels)
                            .frame(width: 40, height: 40).contentShape(Rectangle())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        CodaOpenLink(url: codaOpenURL) {
                            ProgressRow(state: context.state).frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                        TransportControls(state: context.state, spacing: 26, symbolSize: 21)
                    }.padding(.bottom, 2)
                }
            } compactLeading: {
                ArtworkBox(base64: context.state.artworkBase64, size: 26, circle: true).widgetURL(codaOpenURL)
            } compactTrailing: {
                EqualizerBars(playing: context.state.isPlaying, phase: context.state.wavePhase, height: 16, levels: context.state.waveLevels).widgetURL(codaOpenURL)
            } minimal: {
                ArtworkBox(base64: context.state.artworkBase64, size: 22, circle: true).widgetURL(codaOpenURL)
            }.widgetURL(codaOpenURL)
        }'''
    new_top = '''        ActivityConfiguration(for: CodaPluginsActivityAttributesV2.self) { context in
            if context.state.showLockScreen ?? true {
                LockScreenCard(state: context.state)
                    .widgetURL(codaOpenURL)
                    .activityBackgroundTint(Color.white.opacity(0.10))
            } else {
                Color.clear.frame(width: 0, height: 0).activityBackgroundTint(Color.clear)
            }
        } dynamicIsland: { context in
            let showIsland = context.state.showDynamicIsland ?? true
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if showIsland {
                        CodaOpenLink(url: codaOpenURL) { ArtworkBox(base64: context.state.artworkBase64, size: 52) }
                            .padding(.leading, 8).padding(.top, 4)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if showIsland {
                        CodaOpenLink(url: codaOpenURL) {
                            VStack(alignment: .leading, spacing: 2) {
                                LyricTitleText(state: context.state, font: .system(size: 17, weight: .semibold))
                                Text(context.state.subtitle).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if showIsland {
                        CodaOpenLink(url: codaOpenURL) {
                            EqualizerBars(playing: context.state.isPlaying, phase: context.state.wavePhase, height: 20, levels: context.state.waveLevels)
                                .frame(width: 40, height: 40).contentShape(Rectangle())
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if showIsland {
                        VStack(spacing: 6) {
                            CodaOpenLink(url: codaOpenURL) {
                                ProgressRow(state: context.state).frame(maxWidth: .infinity).contentShape(Rectangle())
                            }
                            TransportControls(state: context.state, spacing: 26, symbolSize: 21)
                        }.padding(.bottom, 2)
                    }
                }
            } compactLeading: {
                if showIsland { ArtworkBox(base64: context.state.artworkBase64, size: 26, circle: true).widgetURL(codaOpenURL) } else { EmptyView() }
            } compactTrailing: {
                if showIsland { EqualizerBars(playing: context.state.isPlaying, phase: context.state.wavePhase, height: 16, levels: context.state.waveLevels).widgetURL(codaOpenURL) } else { EmptyView() }
            } minimal: {
                if showIsland { ArtworkBox(base64: context.state.artworkBase64, size: 22, circle: true).widgetURL(codaOpenURL) } else { EmptyView() }
            }.widgetURL(codaOpenURL)
        }'''
    if old_top in w:
        w = w.replace(old_top, new_top, 1)
        w_path.write_text(w, encoding="utf-8")
print("完成")
