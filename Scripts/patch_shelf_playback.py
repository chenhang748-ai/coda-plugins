#!/usr/bin/env python3
# v81: playback resume after background + lock-screen lyrics card + island artwork +1pt
import pathlib

def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)

# ===== 1. CodaPluginShelf.m =====
shelf = pathlib.Path("Sources/Shelf/CodaPluginShelf.m")
text = shelf.read_text(encoding="utf-8")

old_activate = """    if (session.category == nil) return;
    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;
    [session setActive:YES error:nil];"""
new_activate = """    if (session.category == nil) return;
    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!foreground && (CodaShelfAudioInterrupted || !CodaShelfPlayingNow())) return;
    [session setActive:YES error:nil];"""
if old_activate in text:
    text = text.replace(old_activate, new_activate, 1)

old_foreground = """        CodaShelfAppBackgrounded = NO;
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说"""
new_foreground = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说"""
if old_foreground in text:
    text = text.replace(old_foreground, new_foreground, 1)

old_active = """        CodaShelfAppBackgrounded = NO;
        if (CodaShelfPlayingNow()) [weakSelf activatePlaybackSession];"""
new_active = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];"""
if old_active in text:
    text = text.replace(old_active, new_active, 1)

# 设置页：锁屏显示 / 锁屏卡片(播放|歌词) / 灵动岛显示
if "LiveActivityLockScreenLyrics" not in text:
    text = rep(text,
        "- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 2 : 1; }",
        "- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 3 : 1; }",
        "settings row count")
    old_cell = """    if (indexPath.section == 0) {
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
    }"""
    new_cell = """    if (indexPath.section == 0) {
        if (indexPath.row == 1) {
            cell.textLabel.text = @"锁屏卡片";
            cell.detailTextLabel.text = @"选择锁屏显示播放控制还是三行歌词";
            UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"播放", @"歌词"]];
            seg.selectedSegmentIndex = CodaShelfBool(@"LiveActivityLockScreenLyrics", NO) ? 1 : 0;
            [seg addTarget:self action:@selector(lockStyleChanged:) forControlEvents:UIControlEventValueChanged];
            seg.frame = CGRectMake(0, 0, 128, 32);
            cell.accessoryView = seg;
        } else {
            BOOL isLock = indexPath.row == 0;
            NSString *key = isLock ? @"LiveActivityLockScreenEnabled" : @"LiveActivityDynamicIslandEnabled";
            cell.textLabel.text = isLock ? @"锁屏显示" : @"灵动岛显示";
            cell.detailTextLabel.text = isLock ? @"在锁屏显示实时活动卡片" : @"在灵动岛显示当前播放与歌词";
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.on = CodaShelfBool(key, CodaShelfBool(@"LiveActivityEnabled", YES));
            objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        }
    } else {
        cell.textLabel.text = @"说明";
        cell.detailTextLabel.text = @"锁屏与灵动岛可分别开关；锁屏卡片可选播放控制或三行歌词，修改后即时生效。";
    }"""
    text = rep(text, old_cell, new_cell, "settings cell")
    old_toggle = """- (void)toggleChanged:(UISwitch *)sender {
    id key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if ([key isKindOfClass:NSString.class] && [key length] > 0) {
        CodaShelfSetBool(key, sender.isOn);
    }
}"""
    new_toggle = old_toggle + """

- (void)lockStyleChanged:(UISegmentedControl *)sender {
    CodaShelfSetBool(@"LiveActivityLockScreenLyrics", sender.selectedSegmentIndex == 1);
}"""
    text = rep(text, old_toggle, new_toggle, "settings toggle method")
shelf.write_text(text, encoding="utf-8")
print("shelf patched")

# ===== 2. Attributes =====
attr_path = pathlib.Path("Sources/LiveActivity/CodaPluginsActivityAttributes.swift")
a = attr_path.read_text(encoding="utf-8")
if "showLockLyrics" not in a:
    a = rep(a, "        public var waveLevels: [Double]?\n        public var showLockScreen: Bool?",
               "        public var waveLevels: [Double]?\n        public var lyricIndex: Int?\n        public var showLockScreen: Bool?", "attr fields")
    a = rep(a, "        public var showDynamicIsland: Bool?\n",
               "        public var showDynamicIsland: Bool?\n        public var showLockLyrics: Bool?\n", "attr field 2")
    a = rep(a, "                    waveLevels: [Double]? = nil,\n                    showLockScreen: Bool? = nil,",
               "                    waveLevels: [Double]? = nil,\n                    lyricIndex: Int? = nil,\n                    showLockScreen: Bool? = nil,", "attr init 1")
    a = rep(a, "                    showDynamicIsland: Bool? = nil) {",
               "                    showDynamicIsland: Bool? = nil,\n                    showLockLyrics: Bool? = nil) {", "attr init 2")
    a = rep(a, "            self.waveLevels = waveLevels\n",
               "            self.waveLevels = waveLevels\n            self.lyricIndex = lyricIndex\n", "attr assign 1")
    a = rep(a, "            self.showDynamicIsland = showDynamicIsland\n",
               "            self.showDynamicIsland = showDynamicIsland\n            self.showLockLyrics = showLockLyrics\n", "attr assign 2")
attr_path.write_text(a, encoding="utf-8")
print("attributes patched")

# ===== 3. CodaLiveActivity.swift =====
la_path = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = la_path.read_text(encoding="utf-8")
if "LiveActivityLockScreenLyrics" not in la:
    la = rep(la, 'CodaVer|LiveActivity|1.14', 'CodaVer|LiveActivity|1.15', "version")
    la = rep(la, "    private var lastShowIsland: Bool?\n",
                 "    private var lastShowIsland: Bool?\n    private var lastShowLockLyrics: Bool?\n", "vars surface")
    la = rep(la, '    private var queuedLyricKey = ""\n',
                 '    private var queuedLyricKey = ""\n    private var currentLyricIndex: Int?\n    private var queuedLyricIndex: Int?\n', "vars lyric index")
    la = rep(la, "        let showIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n",
                 "        let showIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n        let showLockLyrics = CodaLiveActivityConfig.lockScreenLyricsEnabled\n", "tick config")
    la = rep(la, "            currentLyricKey = \"\"\n            queuedLyricKey = \"\"\n",
                 "            currentLyricKey = \"\"\n            queuedLyricKey = \"\"\n            currentLyricIndex = nil\n            queuedLyricIndex = nil\n", "track reset")
    la = rep(la, "        currentLyricTexts = batch?.texts\n",
                 """        currentLyricTexts = batch?.texts
        currentLyricIndex = {
            guard let times = batch?.times, !times.isEmpty else { return nil }
            var index = 0
            for (i, time) in times.enumerated() {
                if time <= elapsed + 0.05 { index = i } else { break }
            }
            return index
        }()
""", "tick index")
    la = rep(la, "        let surfaceChanged = lastShowLock != showLock || lastShowIsland != showIsland\n        let critical = trackChanged || playing != lastPlaying || artChanged || loveChanged || durationChanged || seeked || surfaceChanged\n        let lyricBlockChanged = currentLyricKey != queuedLyricKey\n",
                 "        let surfaceChanged = lastShowLock != showLock || lastShowIsland != showIsland || lastShowLockLyrics != showLockLyrics\n        let lyricLineChanged = currentLyricIndex != queuedLyricIndex\n        let critical = trackChanged || playing != lastPlaying || artChanged || loveChanged || durationChanged || seeked || surfaceChanged || lyricLineChanged\n        let lyricBlockChanged = currentLyricKey != queuedLyricKey\n", "tick critical")
    la = rep(la, "        if lyricBlockChanged || titleNeedsUpdate || subtitleChanged || critical || waveDue {\n            update(title: title, subtitle: shownSubtitle, playing: playing, duration: duration, elapsed: elapsed, critical: critical || lyricBlockChanged)\n        }",
                 "        if lyricBlockChanged || lyricLineChanged || titleNeedsUpdate || subtitleChanged || critical || waveDue {\n            update(title: title, subtitle: shownSubtitle, playing: playing, duration: duration, elapsed: elapsed, critical: critical || lyricBlockChanged || lyricLineChanged)\n        }", "tick update condition")
    la = rep(la, "waveLevels: waveLevels, showLockScreen: CodaLiveActivityConfig.lockScreenEnabled, showDynamicIsland: CodaLiveActivityConfig.dynamicIslandEnabled)",
                 "waveLevels: waveLevels, lyricIndex: currentLyricIndex, showLockScreen: CodaLiveActivityConfig.lockScreenEnabled, showDynamicIsland: CodaLiveActivityConfig.dynamicIslandEnabled, showLockLyrics: CodaLiveActivityConfig.lockScreenLyricsEnabled)", "state call")
    la = la.replace("            lastShowIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n",
                    "            lastShowIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n            lastShowLockLyrics = CodaLiveActivityConfig.lockScreenLyricsEnabled\n")
    la = la.replace("        lastShowIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n        var contentState",
                    "        lastShowIsland = CodaLiveActivityConfig.dynamicIslandEnabled\n        lastShowLockLyrics = CodaLiveActivityConfig.lockScreenLyricsEnabled\n        var contentState")
    la = rep(la, "            queuedLyricKey = currentLyricKey\n            lastWavePush = Date()",
                 "            queuedLyricKey = currentLyricKey\n            queuedLyricIndex = currentLyricIndex\n            lastWavePush = Date()", "request queued index")
    la = rep(la, "        queuedLyricKey = currentLyricKey\n        pendingState = contentState",
                 "        queuedLyricKey = currentLyricKey\n        queuedLyricIndex = currentLyricIndex\n        pendingState = contentState", "update queued index")
    la = rep(la, "        currentLyricKey = \"\"\n        queuedLyricKey = \"\"\n        artworkReady = false\n        waveLevels = nil\n        lastShowLock = nil\n        lastShowIsland = nil\n",
                 "        currentLyricKey = \"\"\n        queuedLyricKey = \"\"\n        currentLyricIndex = nil\n        queuedLyricIndex = nil\n        artworkReady = false\n        waveLevels = nil\n        lastShowLock = nil\n        lastShowIsland = nil\n        lastShowLockLyrics = nil\n", "end reset")
    la = rep(la, "    static var enabled: Bool { lockScreenEnabled || dynamicIslandEnabled }\n",
                 "    static var lockScreenLyricsEnabled: Bool {\n        if masterDisabled { return false }\n        return boolValue(\"LiveActivityLockScreenLyrics\") ?? false\n    }\n    static var enabled: Bool { lockScreenEnabled || dynamicIslandEnabled }\n", "config style")
la_path.write_text(la, encoding="utf-8")
print("live activity patched")

# ===== 4. Widget =====
widget = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = widget.read_text(encoding="utf-8")
w = w.replace("let showIsland = context.state.showDynamicIsland ?? true\n            DynamicIsland {", "let showIsland = context.state.showDynamicIsland ?? true\n            return DynamicIsland {")
w = w.replace("ArtworkBox(base64: context.state.artworkBase64, size: 26, circle: true)", "ArtworkBox(base64: context.state.artworkBase64, size: 27, circle: true)")
w = w.replace("ArtworkBox(base64: context.state.artworkBase64, size: 22, circle: true)", "ArtworkBox(base64: context.state.artworkBase64, size: 23, circle: true)")
old_lock = """            if context.state.showLockScreen ?? true {
                LockScreenCard(state: context.state)
                    .widgetURL(codaOpenURL)
                    .activityBackgroundTint(Color.white.opacity(0.10))
            } else {"""
new_lock = """            if context.state.showLockScreen ?? true {
                if context.state.showLockLyrics ?? false {
                    LockScreenLyricsCard(state: context.state)
                        .widgetURL(codaOpenURL)
                        .activityBackgroundTint(Color.white.opacity(0.10))
                } else {
                    LockScreenCard(state: context.state)
                        .widgetURL(codaOpenURL)
                        .activityBackgroundTint(Color.white.opacity(0.10))
                }
            } else {"""
if "LockScreenLyricsCard" not in w:
    w = rep(w, old_lock, new_lock, "lock style switch")
    lyrics_card = r'''

private struct LockScreenLyricsCard: View {
    let state: CodaPluginsActivityAttributesV2.ContentState

    private var currentIndex: Int {
        if let idx = state.lyricIndex { return idx }
        guard let times = state.lyricTimes, !times.isEmpty else { return 0 }
        let live = state.elapsed + (state.isPlaying ? max(0, Date().timeIntervalSince(state.timestamp)) : 0)
        var idx = 0
        for (i, time) in times.enumerated() {
            if time <= live + 0.05 { idx = i } else { break }
        }
        return idx
    }

    private var rows: [LyricRow] {
        guard let texts = state.lyricTexts, !texts.isEmpty else { return [] }
        let center = max(0, min(currentIndex, texts.count - 1))
        return (-1...1).compactMap { offset in
            let i = center + offset
            guard texts.indices.contains(i) else { return nil }
            return LyricRow(index: i, text: texts[i], isCurrent: offset == 0)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ArtworkBox(base64: state.artworkBase64, size: 22)
                Text(state.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                EqualizerBars(playing: state.isPlaying, phase: state.wavePhase, height: 14, levels: state.waveLevels)
            }
            if rows.isEmpty {
                Text("暂无歌词")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 78)
            } else {
                VStack(spacing: 2) {
                    ForEach(rows) { row in
                        Text(row.text)
                            .font(.system(size: row.isCurrent ? 20 : 15, weight: row.isCurrent ? .semibold : .regular))
                            .foregroundStyle(row.isCurrent ? Color.primary : Color.primary.opacity(0.45))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: row.isCurrent ? 28 : 22)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)
                            ))
                    }
                }
                .frame(height: 78, alignment: .center)
                .clipped()
                .animation(state.isPlaying ? .easeInOut(duration: 0.35) : nil, value: currentIndex)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct LyricRow: Identifiable {
    let index: Int
    let text: String
    let isCurrent: Bool
    var id: Int { index }
}
'''
    w = w.rstrip() + "\n" + lyrics_card
widget.write_text(w, encoding="utf-8")
print("widget patched")
