#!/usr/bin/env python3
"""给 Coda 的 Info.plist 补上实时活动与深链需要的键。

- NSSupportsLiveActivities / NSSupportsLiveActivitiesFrequentUpdates
- CFBundleURLTypes 里追加 coda、coda-plugins 与 coda-plugins-x
  coda 是为了兼容歌词插件等已有逻辑；coda-plugins 是上一版用的；
  coda-plugins-x 是本版专用，机器上装着旧版本 Coda 时不会串到旧包。
"""

import plistlib
import sys

SCHEMES = ("coda", "coda-plugins", "coda-plugins-x")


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
