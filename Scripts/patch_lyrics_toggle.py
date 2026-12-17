#!/usr/bin/env python3
"""给歌词增强（GJY1026/coda-lyrics）打「收纳页开关」补丁，并把版本号同步到上游最新。

另外修复：歌词增强设置页左侧入口被 SwiftUI 清掉后反复补挂造成的死循环
（每 0.3s 触发大量 dispatch_after 与导航栏重写，主线程 99%、后台被系统结束）。
"""
import pathlib
import re
import subprocess
import sys

OLD = """__attribute__((constructor)) static void CodaLyricsCtor(void)
{
    if (LRCStaleComparedToSiblings()) { LRC(@"休眠：同目录存在更新版本，本旧版不挂钩"); return; }"""

NEW = """/// 收纳页的「歌词增强」开关：Documents/CodaPlugins.plist 里 LyricsDisabled=YES 就不装 hook。
/// 钩子在启动时装上，拨了开关要退出 App 再打开才真正生效。
static BOOL CodaLyricsShelfDisabled(void)
{
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (documents.length == 0) return NO;
    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:
        [documents stringByAppendingPathComponent:@"CodaPlugins.plist"]];
    id value = [config isKindOfClass:[NSDictionary class]] ? config[@"LyricsDisabled"] : nil;
    if ([value isKindOfClass:[NSNumber class]]) return [value boolValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value boolValue];
    return NO;
}

__attribute__((constructor)) static void CodaLyricsCtor(void)
{
    if (CodaLyricsShelfDisabled()) { LRC(@"休眠：收纳页把歌词增强关了"); return; }
    if (LRCStaleComparedToSiblings()) { LRC(@"休眠：同目录存在更新版本，本旧版不挂钩"); return; }"""


def latest_upstream_tag() -> str:
    try:
        out = subprocess.run(
            ["git", "ls-remote", "--tags", "--refs", "--sort=-v:refname",
             "https://github.com/GJY1026/coda-lyrics", "v*"],
            capture_output=True, text=True, timeout=40, check=True).stdout
        lines = [line.strip() for line in out.splitlines() if line.strip()]
        if lines:
            return lines[0].split("refs/tags/")[-1].strip()
    except Exception as exc:
        print(f"  歌词增强：查上游最新 tag 失败（{exc}），沿用源码里的版本号")
    return ""


def patch_entry_churn(text: str) -> str:
    if "LRC_ENTRY_THROTTLE" in text:
        return text
    anchor = "    if (bar) {\n        if (gEntryVC && gEntryVC != vc) { LRCEntryClear(gEntryVC); }"
    if anchor not in text:
        print("  歌词增强：找不到导航入口锚点，跳过入口死循环修复")
        return text
    repl = ("    if (bar) {\n"
            "        static CFAbsoluteTime lrcLastEntry = 0; // LRC_ENTRY_THROTTLE\n"
            "        CFAbsoluteTime lrcNow = CFAbsoluteTimeGetCurrent();\n"
            "        if (lrcNow - lrcLastEntry < 2.0) return;\n"
            "        lrcLastEntry = lrcNow;\n"
            "        if (gEntryVC && gEntryVC != vc) { LRCEntryClear(gEntryVC); }")
    text = text.replace(anchor, repl, 1)
    start = text.find("            // SwiftUI 会重写 navigationItem")
    if start >= 0:
        end = text.find("            return;", start)
        if end > start:
            text = text[:start] + text[end:]
    print("  歌词增强：已修复导航入口反复补挂死循环")
    return text


def main() -> None:
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    version = sys.argv[2].strip() if len(sys.argv) > 2 else ""
    if len(sys.argv) <= 2:
        version = latest_upstream_tag()
    path = root / "src/thin.m"
    if not path.exists():
        raise SystemExit(f"找不到歌词源码: {path}")

    text = path.read_text(encoding="utf-8")
    if version:
        tag = version if re.match(r"^[vV]\d", version) else "v" + version
        new_text, n = re.subn(r'(static NSString \*const kSetVer = @")[^"]*(";)',
                              lambda m: m.group(1) + tag + m.group(2), text, count=1)
        if n == 1:
            text = new_text
            print(f"  歌词增强：kSetVer 同步为 {tag}")
        else:
            raise SystemExit(f"找不到 kSetVer 声明: {path}")
    text = patch_entry_churn(text)
    if "CodaLyricsShelfDisabled" not in text:
        if OLD not in text:
            raise SystemExit(f"找不到 CodaLyricsCtor 的锚点，歌词源码结构变了: {path}")
        text = text.replace(OLD, NEW, 1)
        print("  歌词增强：已加收纳页开关（LyricsDisabled，重启生效）")
    else:
        print("  歌词增强已带收纳页开关，跳过")
    path.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
