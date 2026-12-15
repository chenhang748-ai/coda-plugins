#!/usr/bin/env python3
"""把插件注入 0.1.7 源码编译出来的 app，打成 ipa。

用法: pack_ipa.py <CodaIOS.app 路径> <插件产物目录> <输出目录>
"""
import os, shutil, subprocess, sys, zipfile

APP, PLUGINS, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LOAD = ["CodaPluginShelf.dylib", "CodaAutoPlay.dylib", "CodaAutoNext.dylib", "CodaArtRound.dylib", "CodaLiveActivity.dylib", "CodaTweak.dylib"]


def run(*args):
    r = subprocess.run(args, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit("失败: %s\n%s\n%s" % (args, r.stdout, r.stderr))
    print(r.stdout.strip() or r.stderr.strip())


fw = os.path.join(APP, "Frameworks")
os.makedirs(fw, exist_ok=True)


def stamp_version(dylib, token):
    """上游 dylib 里没写版本号时，往文件尾部补一条 CodaVer|<token>|<版本>。

    Mach-O 只按 load commands 读文件，尾部多一段数据不影响加载（本来也不签名）；
    插件收纳就是靠这段字符串显示「当前版本」的。
    """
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

# 某个插件这次没编出来就别把整包打废：跳过并打日志，余下的照常注入。
def present(name):
    if os.path.exists(os.path.join(PLUGINS, name)):
        return True
    print("跳过缺失的插件:", name)
    return False

LOAD = [name for name in LOAD if present(name)]
for name in LOAD:
    shutil.copyfile(os.path.join(PLUGINS, name), os.path.join(fw, name))

# 歌词增强走 App 根目录的老位置（CodaLyrics.dylib），和以前一样。
lyrics = os.path.join(PLUGINS, "CodaLyricsEnhance.dylib")
if os.path.exists(lyrics):
    shutil.copyfile(lyrics, os.path.join(APP, "CodaLyrics.dylib"))

# 动态封面自己的 install_name 就是 @executable_path/CodaDynamicCover.dylib，
# 所以它跟歌词一样放 App 根目录，不能塞进 Frameworks。
dynamic_cover = os.path.join(PLUGINS, "CodaDynamicCover.dylib")
if os.path.exists(dynamic_cover):
    shutil.copyfile(dynamic_cover, os.path.join(APP, "CodaDynamicCover.dylib"))
    # 标记名必须和 CodaPluginShelf.m 里读的 key 一致：CodaVer|DynamicCover|
    stamp_version(os.path.join(APP, "CodaDynamicCover.dylib"), "DynamicCover")
else:
    print("跳过缺失的插件: CodaDynamicCover.dylib")

fx = os.path.join(PLUGINS, "CodaAudioFX.dylib")
if os.path.exists(fx):
    shutil.copyfile(fx, os.path.join(fw, "CodaAudioFX.dylib"))

appex_src = os.path.join(PLUGINS, "CodaPluginsLiveActivity.appex")
plug = os.path.join(APP, "PlugIns")
os.makedirs(plug, exist_ok=True)
appex_dst = os.path.join(plug, "CodaPluginsLiveActivity.appex")
if os.path.isdir(appex_dst):
    shutil.rmtree(appex_dst)
shutil.copytree(appex_src, appex_dst)

exe = os.path.join(APP, "CodaIOS")
for name in LOAD:
    run(sys.executable, os.path.join(ROOT, "Scripts", "add_load_command.py"), exe,
        "@executable_path/Frameworks/" + name)
run(sys.executable, os.path.join(ROOT, "Scripts", "add_load_command.py"), exe,
    "@executable_path/CodaLyrics.dylib")
if os.path.exists(os.path.join(APP, "CodaDynamicCover.dylib")):
    run(sys.executable, os.path.join(ROOT, "Scripts", "add_load_command.py"), exe,
        "@executable_path/CodaDynamicCover.dylib")
run(sys.executable, os.path.join(ROOT, "Scripts", "patch_plist.py"), os.path.join(APP, "Info.plist"))

for dirpath, dirs, files in os.walk(APP):
    for fn in files:
        if fn.endswith(".dylib") or fn == "CodaIOS" or fn == "CodaPluginsLiveActivity":
            os.chmod(os.path.join(dirpath, fn), 0o755)

meta = os.path.join(APP, "Metadata.appintents")
print("Metadata.appintents 存在:", os.path.isdir(meta))
if os.path.isdir(meta):
    data = os.path.join(meta, "extract.actionsdata")
    if os.path.exists(data):
        import json
        m = json.load(open(data))
        for key, entry in m.get("actions", {}).items():
            print("  intent", key, "->", entry.get("mangledTypeName"))

os.makedirs(OUT, exist_ok=True)
stage = os.path.join(OUT, "Payload")
if os.path.isdir(stage):
    shutil.rmtree(stage)
os.makedirs(stage)
shutil.copytree(APP, os.path.join(stage, "CodaIOS.app"))

ipa = os.path.join(OUT, "Coda-0.1.7-Shortcuts-v53.ipa")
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