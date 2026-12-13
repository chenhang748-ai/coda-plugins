#!/usr/bin/env python3
"""生成注入用的 Metadata.appintents/。

App Intents 的动作清单是构建期由 appintentsmetadataprocessor 写进
`Metadata.appintents/extract.actionsdata` 的 JSON，里面记录每个动作的
`mangledTypeName`。系统执行动作时用 `_typeByName` 在进程内按这个
mangled name 找类型 —— 我们的 dylib 只要定义了同名同 mangled 的类型，
就能被找到。

所以这里做两件事：
1. 从编译好的 dylib 的符号表里读出我们三个意图和 AppShortcuts 的
   mangled name（不同 Swift 版本可能给出不同编码，不能写死）；
2. 用模板（取自 Coda 0.1.6 / official-live 的元数据）改写这些字段，
   其余结构与文案保持不变。

用法：
  gen_intents_metadata.py <dylib> <template_dir> <out_dir> [module]
"""

import json
import os
import shutil
import subprocess
import sys

TYPE_TO_ACTION = {
    "CodaPlayIntent": "CodaPlayIntent",
    "CodaPauseIntent": "CodaPauseIntent",
    "CodaPlayPauseIntent": "CodaPlayPauseIntent",
}


def nm_symbols(dylib: str):
    out = subprocess.check_output(["nm", "-arch", "arm64", dylib], text=True, errors="ignore")
    return [line.split()[-1] for line in out.splitlines() if line.strip()]


def pick(symbols, type_name: str):
    """在符号表里找某个 struct 的类型元数据符号。

    注意：Swift 会给类型名做前缀压缩，比如 module 叫 CodaIOS 时
    `CodaPlayIntent` 会被编码成 `...0A10PlayIntentV`，整串里并不出现
    "CodaPlayIntent"。所以只能按「结尾的标识符片段」匹配。
    """
    # 由长到短，避免 PlayIntent 命中 PlayPauseIntent
    order = ["CodaPlayPauseIntent", "CodaPauseIntent", "CodaPlayIntent", "CodaAppShortcuts"]
    tail_names = {name: name.replace("Coda", "", 1) for name in order}
    target = tail_names.get(type_name, type_name)
    hits = [s for s in symbols
            if s.startswith("_$s") and s.endswith("V") and s.endswith(target + "V")]
    if not hits:
        raise SystemExit(
            f"符号表里找不到 {type_name} 的类型元数据（找结尾 {target}V）。\n"
            + "\n".join(s for s in symbols if "Intent" in s or "Shortcut" in s)[:2000]
        )
    hits.sort(key=len)
    return hits[0]


def main():
    if len(sys.argv) < 4:
        raise SystemExit(__doc__)
    dylib, template, out_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    module = sys.argv[4] if len(sys.argv) > 4 else "CodaIOS"

    symbols = nm_symbols(dylib)
    mangled = {name: pick(symbols, name) for name in TYPE_TO_ACTION}
    shortcuts = pick(symbols, "CodaAppShortcuts")

    with open(os.path.join(template, "extract.actionsdata"), encoding="utf-8") as f:
        meta = json.load(f)

    for action_id, type_name in TYPE_TO_ACTION.items():
        entry = meta["actions"].get(action_id)
        if entry is None:
            raise SystemExit(f"模板里没有 {action_id}")
        mangled_name = mangled[type_name]
        entry["fullyQualifiedTypeName"] = f"{module}.{type_name}"
        entry["mangledTypeName"] = mangled_name
        entry["mangledTypeNameV2"] = mangled_name
        entry["mangledTypeNameByBundleIdentifier"] = {}
        entry["mangledTypeNameByBundleIdentifierV2"] = {}

    meta["autoShortcutProviderMangledName"] = shortcuts

    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "extract.actionsdata"), "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, separators=(",", ":"))

    for name in ("version.json", "root.ssu.yaml"):
        src = os.path.join(template, name)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(out_dir, name))

    nlu_src = os.path.join(template, "nlu")
    nlu_dst = os.path.join(out_dir, "nlu")
    if os.path.isdir(nlu_src):
        os.makedirs(nlu_dst, exist_ok=True)
        for name in os.listdir(nlu_src):
            shutil.copy2(os.path.join(nlu_src, name), os.path.join(nlu_dst, name))

    print("[ok] Metadata.appintents ->", out_dir)
    for k, v in mangled.items():
        print("   ", k, "=", v)
    print("    CodaAppShortcuts =", shortcuts)


if __name__ == "__main__":
    main()
