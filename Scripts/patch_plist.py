#!/usr/bin/env python3
"""给 Coda 的 Info.plist 补上实时活动与深链需要的键。

- NSSupportsLiveActivities / NSSupportsLiveActivitiesFrequentUpdates
- UIBackgroundModes 增加 location（实时活动后台保活）
- NSLocationWhenInUseUsageDescription
- CFBundleURLTypes 里追加 coda、coda-plugins 与 coda-plugins-x
"""

import plistlib
import sys

SCHEMES = ("coda", "coda-plugins", "coda-plugins-x")


def patch(path: str) -> None:
    with open(path, "rb") as handle:
        info = plistlib.load(handle)

    info["NSSupportsLiveActivities"] = True
    info["NSSupportsLiveActivitiesFrequentUpdates"] = True
    modes = info.get("UIBackgroundModes")
    if not isinstance(modes, list):
        modes = []
    for mode in ("audio", "location"):
        if mode not in modes:
            modes.append(mode)
    info["UIBackgroundModes"] = modes
    info["NSLocationWhenInUseUsageDescription"] = "用于在锁屏播放时保持实时活动歌词、封面与进度同步，位置信息不会保存或上传。"

    types = info.get("CFBundleURLTypes")
    if not isinstance(types, list):
        types = []

    for scheme in SCHEMES:
        found = False
        for entry in types:
            schemes = entry.get("CFBundleURLSchemes") if isinstance(entry, dict) else None
            if isinstance(schemes, list) and scheme in schemes:
                found = True
                break
        if not found:
            types.append({
                "CFBundleURLName": info.get("CFBundleIdentifier", "wow.caicai.coda"),
                "CFBundleURLSchemes": [scheme],
            })

    info["CFBundleURLTypes"] = types

    with open(path, "wb") as handle:
        plistlib.dump(info, handle, fmt=plistlib.FMT_BINARY)
    print(f"[ok] 已更新 {path}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("用法: patch_plist.py <Info.plist>")
    patch(sys.argv[1])
