#!/usr/bin/env python3
"""给歌词增强（GJY1026/coda-lyrics）打「收纳页开关」补丁，并把版本号同步到上游最新。

插件在 constructor 里装 hook，装了之后收纳页的开关就管不住它了。
这里在 hook 前面补一个读 Documents/CodaPlugins.plist 的判断：
LyricsDisabled=YES 就整套不装（退出 App 重开才生效，和 CodaTweak 一致）。

上游发版时忘了改源码里的 kSetVer（v1.92 的源码里还写着 v1.76），
所以这里顺带问一次上游最新 tag，把 kSetVer 同步成最新版本号。

用法：python3 Scripts/patch_lyrics_toggle.py <歌词源码根目录> [版本号]
（在 lyrics 仓库根目录执行，里面有 src/thin.m）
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
    """问一次上游最新 tag（如 v1.92）；失败返回空串，沿用源码里的 kSetVer。"""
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
    if "CodaLyricsShelfDisabled" in text:
        print("  歌词增强已带收纳页开关，跳过")
        return
    if OLD not in text:
        raise SystemExit(f"找不到 CodaLyricsCtor 的锚点，歌词源码结构变了: {path}")

    path.write_text(text.replace(OLD, NEW, 1), encoding="utf-8")
    print("  歌词增强：已加收纳页开关（LyricsDisabled，重启生效）")


if __name__ == "__main__":
    main()
