#!/usr/bin/env python3
"""把插件注入官方 0.1.8-beta1 的 ipa（二进制后处理，不需要源码）。

用法: build018.py <0.1.8 官方 ipa> <v54 插件包 ipa> <输出 ipa> <仓库根>

官方 0.1.8 没有公开源码，所以走「解包 → 注入 dylib → 补 Info.plist → 重新打包」。
不注入：动态封面、自动切歌、音效增强。
"""
import os, plistlib, shutil, sys, zipfile

SRC_IPA, PLUG_IPA, OUT_IPA, ROOT = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
sys.path.insert(0, os.path.join(ROOT, "Scripts"))
from add_load_command import add_load_command_bytes  # noqa: E402

WORK = os.path.dirname(os.path.abspath(OUT_IPA))
SRC = os.path.join(WORK, "src018")
PLUG = os.path.join(WORK, "plug54")

for d in (SRC, PLUG):
    if os.path.isdir(d):
        shutil.rmtree(d)
    os.makedirs(d)
    with zipfile.ZipFile(SRC_IPA if d == SRC else PLUG_IPA) as z:
        z.extractall(d)

APP = os.path.join(SRC, "Payload", "Coda.app")
if not os.path.isdir(APP):
    raise SystemExit("0.1.8 包里没有 Payload/Coda.app")
PAPP = os.path.join(PLUG, "Payload", "CodaIOS.app")

FRAMEWORKS = ["CodaPluginShelf.dylib", "CodaAutoPlay.dylib", "CodaArtRound.dylib",
              "CodaLiveActivity.dylib", "CodaTweak.dylib"]

fw = os.path.join(APP, "Frameworks")
os.makedirs(fw, exist_ok=True)
for name in FRAMEWORKS:
    src = os.path.join(PAPP, "Frameworks", name)
    if not os.path.exists(src):
        raise SystemExit("插件包缺少 " + name)
    shutil.copyfile(src, os.path.join(fw, name))
    print("注入 Frameworks/%s %d B" % (name, os.path.getsize(os.path.join(fw, name))))

lyrics = os.path.join(PAPP, "CodaLyrics.dylib")
shutil.copyfile(lyrics, os.path.join(APP, "CodaLyrics.dylib"))
print("注入 CodaLyrics.dylib %d B" % os.path.getsize(os.path.join(APP, "CodaLyrics.dylib")))

appex_src = os.path.join(PAPP, "PlugIns", "CodaPluginsLiveActivity.appex")
plug_dir = os.path.join(APP, "PlugIns")
os.makedirs(plug_dir, exist_ok=True)
appex_dst = os.path.join(plug_dir, "CodaPluginsLiveActivity.appex")
if os.path.isdir(appex_dst):
    shutil.rmtree(appex_dst)
if os.path.isdir(appex_src):
    shutil.copytree(appex_src, appex_dst)
    print("注入 PlugIns/CodaPluginsLiveActivity.appex")

EXE = os.path.join(APP, "CodaIOS")
data = bytearray(open(EXE, "rb").read())
paths = ["@executable_path/Frameworks/" + n for n in FRAMEWORKS] + ["@executable_path/CodaLyrics.dylib"]
for path in paths:
    add_load_command_bytes(data, path)
    print("  LC_LOAD_DYLIB <-", path)
open(EXE, "wb").write(data)

# Info.plist：补实时活动与深链，构建号抬到 107，方便直接覆盖旧的 106 包。
info_path = os.path.join(APP, "Info.plist")
with open(info_path, "rb") as handle:
    info = plistlib.load(handle)
info["NSSupportsLiveActivities"] = True
info["NSSupportsLiveActivitiesFrequentUpdates"] = True
types = info.get("CFBundleURLTypes")
if not isinstance(types, list):
    types = []
for scheme in ("coda", "coda-plugins", "coda-plugins-x"):
    if not any(isinstance(e, dict) and scheme in (e.get("CFBundleURLSchemes") or []) for e in types):
        types.append({"CFBundleURLName": info.get("CFBundleIdentifier", "wow.caicai.coda"),
                      "CFBundleURLSchemes": [scheme]})
info["CFBundleURLTypes"] = types
info["CFBundleVersion"] = "107"
with open(info_path, "wb") as handle:
    plistlib.dump(info, handle, fmt=plistlib.FMT_BINARY)
print("Info.plist: 版本", info.get("CFBundleShortVersionString"), "构建", info.get("CFBundleVersion"))

sig = os.path.join(APP, "_CodeSignature")
if os.path.isdir(sig):
    shutil.rmtree(sig)
    print("删除旧 _CodeSignature（内容已改，交给侧载工具重签）")

for dirpath, dirs, files in os.walk(APP):
    for fn in files:
        if fn.endswith(".dylib") or fn == "CodaIOS" or fn == "CodaPluginsLiveActivity":
            os.chmod(os.path.join(dirpath, fn), 0o755)

payload = os.path.join(SRC, "Payload")
if os.path.exists(OUT_IPA):
    os.remove(OUT_IPA)
with zipfile.ZipFile(OUT_IPA, "w") as z:
    for base, dirs, files in os.walk(payload):
        for fn in files:
            full = os.path.join(base, fn)
            rel = os.path.relpath(full, SRC).replace(os.sep, "/")
            zi = zipfile.ZipInfo(rel)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o755 if os.access(full, os.X_OK) else 0o644) << 16
            with open(full, "rb") as fh:
                z.writestr(zi, fh.read(), compresslevel=9)
print("ipa", OUT_IPA, os.path.getsize(OUT_IPA))