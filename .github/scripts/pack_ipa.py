#!/usr/bin/env python3
import os, shutil, subprocess, sys, zipfile

APP, PLUGINS, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LOAD = ["CodaPluginShelf.dylib", "CodaAutoPlay.dylib", "CodaArtRound.dylib", "CodaLiveActivity.dylib", "CodaTweak.dylib"]

def run(*args):
    r = subprocess.run(args, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit("失败: %s\n%s\n%s" % (args, r.stdout, r.stderr))
    print(r.stdout.strip() or r.stderr.strip())

fw = os.path.join(APP, "Frameworks")
os.makedirs(fw, exist_ok=True)

def stamp_version(dylib, token):
    marker = ("CodaVer|" + token + "|").encode()
    with open(dylib, "rb") as handle:
        if marker in handle.read():
            print("  %s 已自带版本标记，跳过" % token)
            return
    verfile = os.path.join(PLUGINS, token + ".version")
    if not os.path.exists(verfile):
        print("  %s 没有版本记录，跳过版本标记" % token)
        return
    version = open(verfile, encoding="utf-8").read().strip()
    if not version:
        return
    with open(dylib, "ab") as handle:
        handle.write(b"\x00" + marker + version.encode("utf-8") + b"\x00")
    print("  写入版本标记: CodaVer|%s|%s" % (token, version))

def present(name):
    if os.path.join(PLUGINS, name) and os.path.exists(os.path.join(PLUGINS, name)):
        return True
    print("跳过缺失的插件:", name)
    return False

LOAD = [name for name in LOAD if present(name)]
for name in LOAD:
    shutil.copyfile(os.path.join(PLUGINS, name), os.path.join(fw, name))

lyrics = os.path.join(PLUGINS, "CodaLyricsEnhance.dylib")
if os.path.exists(lyrics):
    shutil.copyfile(lyrics, os.path.join(APP, "CodaLyrics.dylib"))

appex_src = os.path.join(PLUGINS, "CodaPluginsLiveActivity.appex")
plug = os.path.join(APP, "PlugIns")
os.makedirs(plug, exist_ok=True)
appex_dst = os.path.join(plug, "CodaPluginsLiveActivity.appex")
if os.path.isdir(appex_dst):
    shutil.rmtree(appex_dst)
shutil.copytree(appex_src, appex_dst)

try:
    import plistlib
    with open(os.path.join(APP, "Info.plist"), "rb") as fh:
        app_info = plistlib.load(fh)
    app_bundle_id = app_info.get("CFBundleIdentifier", "wow.caicai.coda")
    ext_plist_path = os.path.join(appex_dst, "Info.plist")
    with open(ext_plist_path, "rb") as fh:
        ext_info = plistlib.load(fh)
    ext_info["CFBundleIdentifier"] = app_bundle_id + ".CodaPluginsLiveActivity"
    with open(ext_plist_path, "wb") as fh:
        plistlib.dump(ext_info, fh, fmt=plistlib.FMT_BINARY)
    print("扩展 Bundle ID:", ext_info["CFBundleIdentifier"])
except Exception as exc:
    print("改写扩展 Bundle ID 失败:", exc)

exe = os.path.join(APP, "CodaIOS")
for name in LOAD:
    run(sys.executable, os.path.join(ROOT, "Scripts", "add_load_command.py"), exe,
        "@executable_path/Frameworks/" + name)
run(sys.executable, os.path.join(ROOT, "Scripts", "add_load_command.py"), exe,
    "@executable_path/CodaLyrics.dylib")
run(sys.executable, os.path.join(ROOT, "Scripts", "patch_plist.py"), os.path.join(APP, "Info.plist"))

for dirpath, dirs, files in os.walk(APP):
    for fn in files:
        if fn.endswith(".dylib") or fn == "CodaIOS" or fn == "CodaPluginsLiveActivity":
            os.chmod(os.path.join(dirpath, fn), 0o755)

meta = os.path.join(APP, "Metadata.appintents")
print("Metadata.appintents 存在:", os.path.isdir(meta))

os.makedirs(OUT, exist_ok=True)
stage = os.path.join(OUT, "Payload")
if os.path.isdir(stage):
    shutil.rmtree(stage)
os.makedirs(stage)
shutil.copytree(APP, os.path.join(stage, "CodaIOS.app"))

ipa = os.path.join(OUT, "Coda-0.1.7-Plugins-v72.ipa")
with zipfile.ZipFile(ipa, "w") as z:
    for base, dirs, files in os.walk(OUT):
        for fn in files:
            if not base.startswith(stage):
                continue
            full = os.path.join(base, fn)
            rel = os.path.relpath(full, OUT).replace(os.sep, "/")
            zi = zipfile.ZipInfo(rel)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o755 if os.access(full, os.X_OK) else 0o644) << 16
            with open(full, "rb") as fh:
                z.writestr(zi, fh.read(), compresslevel=9)
print("ipa", ipa, os.path.getsize(ipa))
