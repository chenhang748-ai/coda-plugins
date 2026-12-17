#!/usr/bin/env python3
# v96: 锁屏/息屏后实时活动后台保活：申请 Always 定位权限，确保锁屏时仍能更新歌词与进度
# 说明：位置信息仅用于保持后台执行权限，不保存不上传。
import pathlib

p = pathlib.Path("Sources/LiveActivity/CodaBackgroundKeeper.swift")
s = p.read_text(encoding="utf-8")

if "requestAlwaysAuthorization" not in s:
    old_start = """        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            break
        default:
            activate()
        }"""
    new_start = """        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            activate()
            // 锁屏后仅 WhenInUse 可能拿不到后台定位，升级申请 Always 以持续更新实时活动
            manager.requestAlwaysAuthorization()
        case .denied, .restricted:
            break
        default:
            activate()
        }"""
    if old_start not in s:
        raise SystemExit("锚点缺失: keeper start")
    s = s.replace(old_start, new_start, 1)
    old_auth = """        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            activate()
        default:
            break
        }"""
    new_auth = """        switch manager.authorizationStatus {
        case .authorizedWhenInUse:
            activate()
            manager.requestAlwaysAuthorization()
        case .authorizedAlways:
            activate()
        default:
            break
        }"""
    if old_auth not in s:
        raise SystemExit("锚点缺失: keeper auth")
    s = s.replace(old_auth, new_auth, 1)
    p.write_text(s, encoding="utf-8")
    print("v96 keepalive patched")

# 同时给 Info.plist 补 Always 说明（0.1.7 与 0.1.8 两个打包脚本）
for name in ("Scripts/patch_plist.py", "Scripts/pack_018.py"):
    f = pathlib.Path(name)
    if not f.exists():
        continue
    t = f.read_text()
    if "NSLocationAlwaysAndWhenInUseUsageDescription" not in t:
        if name.endswith("patch_plist.py"):
            anchor = '    info["NSLocationWhenInUseUsageDescription"] = "用于在锁屏播放时保持实时活动歌词、封面与进度同步，位置信息不会保存或上传。"'
            add = anchor + '\n    info["NSLocationAlwaysAndWhenInUseUsageDescription"] = "用于在锁屏/息屏播放时持续更新实时活动歌词、封面与进度；位置信息不会保存或上传。"'
            if anchor not in t:
                raise SystemExit("锚点缺失: patch_plist key")
            t = t.replace(anchor, add, 1)
        else:
            anchor = 'info["NSLocationWhenInUseUsageDescription"] = "用于在锁屏播放时保持实时活动歌词、封面与进度同步，位置信息不会保存或上传。"'
            add = anchor + '\ninfo["NSLocationAlwaysAndWhenInUseUsageDescription"] = "用于在锁屏/息屏播放时持续更新实时活动歌词、封面与进度；位置信息不会保存或上传。"'
            if anchor not in t:
                raise SystemExit("锚点缺失: pack_018 key")
            t = t.replace(anchor, add, 1)
        f.write_text(t)
print("v96 always-location plist scripts patched")

# v97: 同一入口顺带打 CarPlay small 活动族卡片补丁
widget_patch = pathlib.Path("Scripts/patch_widget_carplay.py")
if widget_patch.exists():
    exec(compile(widget_patch.read_text(encoding="utf-8"), str(widget_patch), "exec"), {"__name__": "__main__"})
