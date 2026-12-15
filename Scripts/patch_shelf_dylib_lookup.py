#!/usr/bin/env python3
"""构建期补丁：收纳容忍带版本号的 dylib 文件名，并把未收录的 dylib 也列出来。

元数据约定（写进 dylib 的 ASCII 串，三个键都可省）：
    CodaPluginInfo|name=显示名|version=1.33|repo=owner/repo
没有这段就退回文件名解析。

只改 runner 上的工作区文件，仓库源码保持原样。
"""
import pathlib
import re
import sys

PATH = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m")
ANCHOR = "/// 歌词增强在包里可能叫 CodaLyrics.dylib"

BLOCK = '''/// 精确名找不到时，按「前缀 + 分隔符」在 Frameworks 与 App 根目录再扫一遍。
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
            if (stem.length <= base.length || ![stem hasPrefix:base]) continue;
            unichar sep = [stem characterAtIndex:base.length];
            if (sep == '-' || sep == '_' || sep == '.' || sep == ' ') {
                return [dir stringByAppendingPathComponent:item];
            }
        }
    }
    return nil;
}

/// CodaTweak-v1.33 → 1.33，CodaLyrics_1.76 → 1.76。
static NSString *CodaShelfVersionFromName(NSString *path) {
    NSString *stem = [[path lastPathComponent] stringByDeletingPathExtension];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[0-9]+(?:\\\\.[0-9]+)+"
                                                                      options:0 error:NULL];
    NSArray<NSTextCheckingResult *> *matches = [re matchesInString:stem options:0 range:NSMakeRange(0, stem.length)];
    if (matches.count == 0) return nil;
    return [stem substringWithRange:matches.lastObject.range];
}

/// 先读二进制里的标记，读不到就用文件名里的版本号。
/// 注意名字不能叫 CodaShelfVersion，文件顶部那个是 NSString 常量。
static NSString *CodaShelfReadVersion(NSString *fileName, NSString *token) {
    NSString *path = CodaShelfBinaryPath(fileName);
    if (path.length == 0) return nil;
    NSString *version = CodaShelfVersionAfterToken([NSData dataWithContentsOfFile:path], token);
    if (version.length > 0) return version;
    return CodaShelfVersionFromName(path);
}

/// 读 CodaPluginInfo|name=..|version=..|repo=.. 里的某个键。
static NSString *CodaShelfMetaValue(NSData *data, NSString *key) {
    if (data.length == 0) return nil;
    const char *bytes = data.bytes;
    NSUInteger n = data.length;
    const char *needle = "CodaPluginInfo|";
    NSUInteger needleLen = 15;
    NSRange found = [data rangeOfData:[NSData dataWithBytes:needle length:needleLen]
                               options:0 range:NSMakeRange(0, n)];
    if (found.location == NSNotFound) return nil;
    NSUInteger start = found.location + needleLen, cursor = start;
    while (cursor < n && bytes[cursor] != 0 && bytes[cursor] != '\\n' && bytes[cursor] != '\\r') cursor++;
    if (cursor <= start) return nil;
    NSString *body = [[NSString alloc] initWithBytes:bytes + start length:cursor - start encoding:NSUTF8StringEncoding];
    for (NSString *pair in [body componentsSeparatedByString:@"|"]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        if ([[pair substringToIndex:eq.location] caseInsensitiveCompare:key] != NSOrderedSame) continue;
        NSString *value = [pair substringFromIndex:eq.location + 1];
        if (value.length > 0) return value;
    }
    return nil;
}

/// CodaTweak-v1.33 → CodaTweak。
static NSString *CodaShelfNameFromFile(NSString *file) {
    NSString *stem = [file stringByDeletingPathExtension];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[._\\\\- ]?[vV]?[0-9]+(?:\\\\.[0-9]+)+$"
                                                                      options:0 error:NULL];
    NSRange hit = [re rangeOfFirstMatchInString:stem options:0 range:NSMakeRange(0, stem.length)];
    if (hit.location != NSNotFound && hit.location > 0) stem = [stem substringToIndex:hit.location];
    stem = [stem stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-_ ."]];
    return stem.length > 0 ? stem : [file stringByDeletingPathExtension];
}

/// 扫 Frameworks 与 App 根目录，把清单里没写的 dylib 补成列表项。
static NSArray *CodaShelfExtraPluginMetas(NSArray *listed) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundle = [[NSBundle mainBundle] bundlePath];
    NSMutableArray<NSString *> *known = [NSMutableArray arrayWithArray:@[
        @"CodaAutoPlay", @"CodaLiveActivity", @"CodaTweak", @"CodaLyrics", @"CodaLyricsEnhance",
        @"CodaAudioFX", @"CodaAutoNext", @"CodaDynamicCover", @"CodaPluginShelf", @"CodaArtRound"
    ]];
    NSMutableSet<NSString *> *knownPaths = [NSMutableSet set];
    for (NSString *name in known) {
        NSString *path = CodaShelfBinaryPath([name stringByAppendingString:@".dylib"]);
        if (path.length > 0) [knownPaths addObject:path];
    }
    for (CodaShelfPluginMeta *meta in listed) {
        if (meta.name.length > 0) [known addObject:meta.name];
    }

    NSMutableArray *extra = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSString *dir in @[[bundle stringByAppendingPathComponent:@"Frameworks"], bundle]) {
        for (NSString *file in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
            if (![[file pathExtension].lowercaseString isEqualToString:@"dylib"]) continue;
            if ([seen containsObject:file]) continue;
            [seen addObject:file];
            NSString *path = [dir stringByAppendingPathComponent:file];
            if ([knownPaths containsObject:path]) continue;

            NSString *base = CodaShelfNameFromFile(file);
            BOOL covered = NO;
            for (NSString *name in known) {
                if ([base caseInsensitiveCompare:name] == NSOrderedSame ||
                    (base.length >= name.length &&
                     [[base substringToIndex:name.length] caseInsensitiveCompare:name] == NSOrderedSame)) {
                    covered = YES;
                    break;
                }
            }
            if (covered) continue;

            NSData *data = [NSData dataWithContentsOfFile:path];
            CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
            meta.name = CodaShelfMetaValue(data, @"name") ?: base;
            meta.key = meta.name;
            meta.version = CodaShelfMetaValue(data, @"version") ?: CodaShelfVersionFromName(path) ?: @"未知";
            meta.repo = CodaShelfMetaValue(data, @"repo");
            meta.browseOnly = (meta.repo.length > 0);
            meta.summary = meta.repo.length > 0
                ? [NSString stringWithFormat:@"未收录的插件（%@），点一下去作者仓库", file]
                : [NSString stringWithFormat:@"未收录的插件（%@），收纳里没有它的设置页", file];
            [extra addObject:meta];
        }
    }
    [extra sortUsingComparator:^NSComparisonResult(CodaShelfPluginMeta *a, CodaShelfPluginMeta *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    return extra;
}

'''

NEW_LYRICS = '''static NSString *CodaShelfLyricsVersion(void) {
    NSString *version = CodaShelfReadVersion(@"CodaLyrics.dylib", @"v");
    if ([version isKindOfClass:NSString.class] && version.length > 0) return version;
    return CodaShelfReadVersion(@"CodaLyricsEnhance.dylib", @"v");
}
'''

OLD_LYRICS = '''static NSString *CodaShelfLyricsVersion(void) {
    NSData *data = CodaShelfBinaryData(@"CodaLyrics.dylib");
    if (data.length == 0) data = CodaShelfBinaryData(@"CodaLyricsEnhance.dylib");
    return CodaShelfVVersion(data);
}
'''

DECL_OLD = "static BOOL CodaShelfVersionIsUnknown(NSString *version);\n"
DECL_NEW = DECL_OLD + "static NSString *CodaShelfBinaryPath(NSString *fileName);\n"

INSTALLED_OLD = '''static BOOL CodaShelfDylibInstalled(NSString *fileName) {
    if (fileName.length == 0) return NO;
    NSString *root = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:fileName];
    if ([NSFileManager.defaultManager fileExistsAtPath:root]) return YES;
    NSString *frameworks = [[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks"]
                            stringByAppendingPathComponent:fileName];
    return [NSFileManager.defaultManager fileExistsAtPath:frameworks];
}
'''

INSTALLED_NEW = '''static BOOL CodaShelfDylibInstalled(NSString *fileName) {
    // 签名工具注入的插件常常带版本号（CodaAudioFX-1.0.dylib），只认固定名就会当成没装。
    return CodaShelfBinaryPath(fileName).length > 0;
}
'''

RETURN_ANCHOR = "    return list;\n}\n"
RETURN_INSERT = """    // 清单里没写的 dylib 也列出来：有元数据用元数据，没有就用文件名。
    for (CodaShelfPluginMeta *extra in CodaShelfExtraPluginMetas(list)) {
        [list addObject:extra];
    }
    return list;
}
"""

CALL = re.compile(r'CodaShelfVersionAfterToken\(CodaShelfBinaryData\((@"[^"]+")\), (@"[^"]+")\)')

src = PATH.read_text()
if "CodaShelfBinaryPath" in src:
    print("已经打过补丁，跳过")
    sys.exit(0)
if ANCHOR not in src:
    raise SystemExit("找不到歌词函数前的注释，源码结构变了")

src = src.replace(ANCHOR, BLOCK + ANCHOR, 1)

if DECL_OLD in src:
    src = src.replace(DECL_OLD, DECL_NEW, 1)
else:
    print("顶部声明区锚点没找到，跳过前向声明")

if INSTALLED_OLD in src:
    src = src.replace(INSTALLED_OLD, INSTALLED_NEW, 1)
    print("安装判断支持带版本号的文件名")
else:
    print("安装判断结构不匹配，保留原样")

if OLD_LYRICS in src:
    src = src.replace(OLD_LYRICS, NEW_LYRICS, 1)
    print("歌词版本改为带文件名兜底")
else:
    print("歌词函数结构不匹配，保留原样")

src, count = CALL.subn(r'CodaShelfReadVersion(\1, \2)', src)
print("版本读取调用点替换 %d 处" % count)
if count == 0:
    raise SystemExit("一处都没替换到，先检查源码")

if src.count(RETURN_ANCHOR) != 1:
    raise SystemExit("pluginMetas 的 return list 锚点不唯一（%d 处）" % src.count(RETURN_ANCHOR))
src = src.replace(RETURN_ANCHOR, RETURN_INSERT, 1)
print("接入未收录插件扫描")

PATH.write_text(src)
print("完成：%s" % PATH)
