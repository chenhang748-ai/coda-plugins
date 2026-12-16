#!/usr/bin/env python3
"""用新插件替换 0.1.8-beta1 基础包里的旧插件，重新打 IPA。

用法: pack_018.py <0.1.8 基础 ipa> <插件 build 目录> <输出目录> <临时目录>
"""
import os, plistlib, shutil, sys, zipfile

BASE_IPA, PLUGINS, OUT, WORK = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
if os.path.isdir(WORK):
    shutil.rmtree(WORK)
os.makedirs(WORK)
with zipfile.ZipFile(BASE_IPA) as z:
    z.extractall(WORK)

APP = os.path.join(WORK, "Payload", "Coda.app")
if not os.path.isdir(APP):
    raise SystemExit("0.1.8 基础包里没有 Payload/Coda.app")

fw = os.path.join(APP, "Frameworks")
os.makedirs(fw, exist_ok=True)
for name in ["CodaPluginShelf.dylib", "CodaAutoPlay.dylib", "CodaArtRound.dylib",
             "CodaLiveActivity.dylib", "CodaTweak.dylib"]:
    src = os.path.join(PLUGINS, name)
    if not os.path.exists(src):
        raise SystemExit("缺少插件 " + src)
    shutil.copyfile(src, os.path.join(fw, name))
    print("替换 Frameworks/%s" % name)

lyrics = os.path.join(PLUGINS, "CodaLyricsEnhance.dylib")
if not os.path.exists(lyrics):
    raise SystemExit("缺少歌词增强")
shutil.copyfile(lyrics, os.path.join(APP, "CodaLyrics.dylib"))
print("替换 CodaLyrics.dylib")

appex_src = os.path.join(PLUGINS, "CodaPluginsLiveActivity.appex")
plug_dir = os.path.join(APP, "PlugIns")
os.makedirs(plug_dir, exist_ok=True)
appex_dst = os.path.join(plug_dir, "CodaPluginsLiveActivity.appex")
if os.path.isdir(appex_dst):
    shutil.rmtree(appex_dst)
shutil.copytree(appex_src, appex_dst)

with open(os.path.join(APP, "Info.plist"), "rb") as fh:
    info = plistlib.load(fh)
app_id = info.get("CFBundleIdentifier", "wow.caicai.coda")
with open(os.path.join(appex_dst, "Info.plist"), "rb") as fh:
    ext = plistlib.load(fh)
ext["CFBundleIdentifier"] = app_id + ".CodaPluginsLiveActivity"
with open(os.path.join(appex_dst, "Info.plist"), "wb") as fh:
    plistlib.dump(ext, fh, fmt=plistlib.FMT_BINARY)
print("0.1.8 扩展 Bundle ID:", ext["CFBundleIdentifier"])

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
for scheme in ("coda", "coda-plugins", "coda-plugins-x"):
    if not any(isinstance(e, dict) and scheme in (e.get("CFBundleURLSchemes") or []) for e in types):
        types.append({"CFBundleURLName": app_id, "CFBundleURLSchemes": [scheme]})
info["CFBundleURLTypes"] = types
info["CFBundleVersion"] = "109"
with open(os.path.join(APP, "Info.plist"), "wb") as fh:
    plistlib.dump(info, fh, fmt=plistlib.FMT_BINARY)

sig = os.path.join(APP, "_CodeSignature")
if os.path.isdir(sig):
    shutil.rmtree(sig)

for dirpath, dirs, files in os.walk(APP):
    for fn in files:
        if fn.endswith(".dylib") or fn == "CodaIOS" or fn == "CodaPluginsLiveActivity":
            os.chmod(os.path.join(dirpath, fn), 0o755)

os.makedirs(OUT, exist_ok=True)
out_ipa = os.path.join(OUT, "Coda-0.1.8-beta1-Plugins-v73.ipa")
if os.path.exists(out_ipa):
    os.remove(out_ipa)
payload_root = os.path.join(WORK, "Payload")
with zipfile.ZipFile(out_ipa, "w") as z:
    for base, dirs, files in os.walk(payload_root):
        for fn in files:
            full = os.path.join(base, fn)
            rel = os.path.relpath(full, WORK).replace(os.sep, "/")
            zi = zipfile.ZipInfo(rel)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o755 if os.access(full, os.X_OK) else 0o644) << 16
            with open(full, "rb") as fh:
                z.writestr(zi, fh.read(), compresslevel=9)
print("ipa", out_ipa, os.path.getsize(out_ipa))
