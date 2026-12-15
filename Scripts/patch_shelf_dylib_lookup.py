#!/usr/bin/env python3
"""让收纳找 dylib 时容忍带版本号的文件名。

签名工具注入时经常保留上游的文件名（CodaTweak-v1.33.dylib、CodaLyrics_1.76.dylib），
而收纳是按固定名 CodaTweak.dylib / CodaLyrics.dylib 去找文件的，名字对不上就当成没装，
版本一路回落到 1.0。

这里在构建时补一段查找逻辑：
1. 精确名找不到时，按「前缀 + 分隔符」在 Frameworks 与 App 根目录再扫一遍；
2. 版本先从二进制里的标记读，读不到就从文件名里抠（-v1.33 / _1.76）。

只改 runner 上的工作区文件，仓库源码保持原样。
"""
import pathlib
import re
import sys

PATH = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m")

ANCHOR = "/// 歌词增强在包里可能叫 CodaLyrics.dylib"

BLOCK = '''/// 精确名找不到时，按「前缀 + 分隔符」在 Frameworks 与 App 根目录再扫一遍。
/// 签名工具常保留上游文件名（CodaTweak-v1.33.dylib），不这样找就认不出来。
static NSString *CodaShelfBinaryPath(NSString *fileName) {
    if (fileName.length == 0) return nil;
    NSArray<NSString *> *dirs = @[
        [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"Frameworks"],
        [[NSBundle mainBundle] bundlePath]
    ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in dirs) {
        NSString *exact = [dir stringByAppendingPathComponent:fileName];
        if ([fm fileExistsAtPath:exact]) return exact;
    }
    NSString *base = [fileName stringByDeletingPathExtension];
    NSString *ext = [fileName pathExtension];
    for (NSString *dir in dirs) {
        for (NSString *item in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
            if (![[item pathExtension] isEqualToString:ext]) continue;
            NSString *stem = [item stringByDeletingPathExtension];
            if (stem.length <= base.length) continue;
            if (![stem hasPrefix:base]) continue;
            unichar sep = [stem characterAtIndex:base.length];
            if (sep == '-' || sep == '_' || sep == '.' || sep == ' ') {
                return [dir stringByAppendingPathComponent:item];
            }
        }
    }
    return nil;
}

/// 从文件名里抠版本号：CodaTweak-v1.33 → 1.33，CodaLyrics_1.76 → 1.76。
static NSString *CodaShelfVersionFromName(NSString *path) {
    NSString *stem = [[path lastPathComponent] stringByDeletingPathExtension];
    if (stem.length == 0) return nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[0-9]+(?:\\\\.[0-9]+)+"
                                                                      options:0
                                                                        error:NULL];
    NSArray<NSTextCheckingResult *> *matches = [re matchesInString:stem
                                                           options:0
                                                             range:NSMakeRange(0, stem.length)];
    NSTextCheckingResult *last = matches.lastObject;
    if (!last) return nil;
    return [stem substringWithRange:last.range];
}

/// 先读二进制里的标记，读不到就用文件名里的版本号。
static NSString *CodaShelfVersion(NSString *fileName, NSString *token) {
    NSString *path = CodaShelfBinaryPath(fileName);
    if (path.length == 0) return nil;
    NSString *version = CodaShelfVersionAfterToken([NSData dataWithContentsOfFile:path], token);
    if (version.length > 0) return version;
    return CodaShelfVersionFromName(path);
}

'''

NEW_LYRICS = '''static NSString *CodaShelfLyricsVersion(void) {
    NSString *version = CodaShelfVersion(@"CodaLyrics.dylib", @"v");
    if ([version isKindOfClass:NSString.class] && version.length > 0) return version;
    return CodaShelfVersion(@"CodaLyricsEnhance.dylib", @"v");
}
'''

OLD_LYRICS = '''static NSString *CodaShelfLyricsVersion(void) {
    NSData *data = CodaShelfBinaryData(@"CodaLyrics.dylib");
    if (data.length == 0) data = CodaShelfBinaryData(@"CodaLyricsEnhance.dylib");
    return CodaShelfVVersion(data);
}
'''

CALL = re.compile(r'CodaShelfVersionAfterToken\(CodaShelfBinaryData\((@"[^"]+")\), (@"[^"]+")\)')

src = PATH.read_text()
if "CodaShelfBinaryPath" in src:
    print("已经打过补丁，跳过")
    sys.exit(0)

if ANCHOR not in src:
    raise SystemExit("找不到歌词函数前的注释，源码结构变了")
src = src.replace(ANCHOR, BLOCK + ANCHOR, 1)

if OLD_LYRICS in src:
    src = src.replace(OLD_LYRICS, NEW_LYRICS, 1)
    print("歌词版本改为带文件名兜底")
else:
    print("歌词函数结构不匹配，保留原样（其余插件仍会被修复）")

src, count = CALL.subn(r'CodaShelfVersion(\1, \2)', src)
print("版本读取调用点替换 %d 处" % count)
if count == 0:
    raise SystemExit("一处都没替换到，先检查源码")

PATH.write_text(src)
print("完成：%s" % PATH)
