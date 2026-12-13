#!/usr/bin/env python3
"""给 Coda 的 Info.plist 补上实时活动和 coda:// 需要的键。

- NSSupportsLiveActivities / NSSupportsLiveActivitiesFrequentUpdates
- CFBundleURLTypes 里追加 coda（如果已有其它 scheme 则保留）
"""

import plistlib
import sys

SCHEME = "coda"


def patch(path: str) -> None:
    with open(path, "rb") as handle:
        info = plistlib.load(handle)

    info["NSSupportsLiveActivities"] = True
    info["NSSupportsLiveActivitiesFrequentUpdates"] = True

    types = info.get("CFBundleURLTypes")
    if not isinstance(types, list):
        types = []
    found = False
    for entry in types:
        schemes = entry.get("CFBundleURLSchemes") if isinstance(entry, dict) else None
        if isinstance(schemes, list) and SCHEME in schemes:
            found = True
            break
    if not found:
        types.append({
            "CFBundleURLName": info.get("CFBundleIdentifier", "wow.caicai.coda"),
            "CFBundleURLSchemes": [SCHEME],
        })
    info["CFBundleURLTypes"] = types

    with open(path, "wb") as handle:
        plistlib.dump(info, handle, fmt=plistlib.FMT_BINARY)
    print(f"[ok] 已更新 {path}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("用法: patch_plist.py <Info.plist>")
    patch(sys.argv[1])
