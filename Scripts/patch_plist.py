#!/usr/bin/env python3
"""给 Coda 的 Info.plist 补上实时活动与深链需要的键。

- NSSupportsLiveActivities / NSSupportsLiveActivitiesFrequentUpdates
- CFBundleURLTypes 里追加 coda 与 coda-plugins
  coda 是为了兼容歌词插件等已有逻辑；coda-plugins 是本插件合集专用的
  唯一 scheme，机器上同时装了别的 Coda 副本时不会串到别的 App。
"""

import plistlib
import sys

SCHEMES = ("coda", "coda-plugins")


def patch(path: str) -> None:
    with open(path, "rb") as handle:
        info = plistlib.load(handle)

    info["NSSupportsLiveActivities"] = True
    info["NSSupportsLiveActivitiesFrequentUpdates"] = True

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
