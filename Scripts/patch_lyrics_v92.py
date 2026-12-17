#!/usr/bin/env python3
# v92: 关闭锁屏/灵动岛时彻底结束实时活动，避免残留空容器
import pathlib


def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)


p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")

# ActivityKit 不支持只保留锁屏或只保留灵动岛：任一开关关闭就结束整个实时活动，
# 否则隐藏内容后系统仍会保留黑色胶囊 / 空白锁屏卡片容器。
la = la.replace(
    'static var enabled: Bool { lockScreenEnabled || dynamicIslandEnabled }',
    'static var enabled: Bool { lockScreenEnabled && dynamicIslandEnabled }',
    1,
)

old_obs = '''        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: handler)'''
new_obs = '''        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: handler)
        center.addObserver(forName: Notification.Name("CodaLiveActivityConfigChanged"), object: nil, queue: .main) { _ in
            Task { @MainActor in CodaLiveActivityController.shared.refreshConfig() }
        }'''
if "CodaLiveActivityConfigChanged" not in la:
    la = rep(la, old_obs, new_obs, "config observer")

old_start = '''    func startIfNeeded() {
        guard !started else { return }
        started = true
        guard CodaLiveActivityConfig.enabled else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if activity == nil, let existing = Activity<CodaPluginsActivityAttributesV2>.activities.first {
            activity = existing
            backgroundKeeper.start()
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            Task { @MainActor in CodaLiveActivityController.shared.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        tick()
        NSLog("[CodaPlugins/LiveActivity] 已启动 %@", codaLiveVersionMark)
    }
'''
new_start = '''    func startIfNeeded() {
        guard CodaLiveActivityConfig.enabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            end()
            return
        }
        if !started {
            started = true
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                Task { @MainActor in CodaLiveActivityController.shared.tick() }
            }
            if let timer { RunLoop.main.add(timer, forMode: .common) }
            NSLog("[CodaPlugins/LiveActivity] 已启动 %@", codaLiveVersionMark)
        }
        if activity == nil, let existing = Activity<CodaPluginsActivityAttributesV2>.activities.first {
            activity = existing
            backgroundKeeper.start()
        }
        tick()
    }

    func refreshConfig() {
        if CodaLiveActivityConfig.enabled {
            startIfNeeded()
        } else {
            end()
        }
    }
'''
if "func refreshConfig()" not in la:
    la = rep(la, old_start, new_start, "startIfNeeded")

old_end = '''    private func end() {
        backgroundKeeper.stop()
        guard activity != nil || !Activity<CodaPluginsActivityAttributesV2>.activities.isEmpty else { return }'''
new_end = '''    private func end() {
        backgroundKeeper.stop()
        started = false
        timer?.invalidate()
        timer = nil
        guard activity != nil || !Activity<CodaPluginsActivityAttributesV2>.activities.isEmpty else { return }'''
if "timer?.invalidate()\n        timer = nil\n        guard activity != nil" not in la:
    la = rep(la, old_end, new_end, "end cleanup")

# 结束后再把所有残留活动统一关闭一次，防止切开关时旧的异步 end 尚未执行完。
old_loop = '''        for leftover in Activity<CodaPluginsActivityAttributesV2>.activities {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }'''
new_loop = '''        for leftover in Activity<CodaPluginsActivityAttributesV2>.activities {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            for leftover in Activity<CodaPluginsActivityAttributesV2>.activities {
                await leftover.end(nil, dismissalPolicy: .immediate)
            }
        }'''
if "300_000_000" not in la:
    la = rep(la, old_loop, new_loop, "end retry")

la = la.replace("CodaVer|LiveActivity|1.15", "CodaVer|LiveActivity|1.16", 1)
p.write_text(la, encoding="utf-8")

# 设置页写入后立通知实时活动模块刷新，不用等下一次 0.2 秒轮询。
p = pathlib.Path("Sources/Shelf/CodaPluginShelf.m")
sh = p.read_text(encoding="utf-8")
old_set = '''    NSMutableDictionary *config = CodaShelfConfig();
    config[key] = @(value);
    [config writeToFile:path atomically:YES];
}'''
new_set = '''    NSMutableDictionary *config = CodaShelfConfig();
    config[key] = @(value);
    [config writeToFile:path atomically:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"CodaLiveActivityConfigChanged" object:nil];
}'''
if "CodaLiveActivityConfigChanged" not in sh:
    sh = rep(sh, old_set, new_set, "shelf notify")

old_tip = '@"锁屏与灵动岛可分别开关；锁屏卡片可选播放控制或三行歌词，修改后即时生效。";'
new_tip = '@"受 iOS 限制，关闭任意一项会收起整个实时活动；重新打开后恢复。锁屏可选播放或三行歌词。";'
if old_tip not in sh:
    # 兼容详情文案已被其它脚本微调的情况
    for line in sh.splitlines():
        if "锁屏与灵动岛可分别开关" in line:
            old_tip = line.strip().split('@"', 1)[1].rsplit('";', 1)[0]
            old_tip = '@"' + old_tip + '";'
            break
sh = sh.replace(old_tip, new_tip, 1)
p.write_text(sh, encoding="utf-8")
print("v92 patched")
