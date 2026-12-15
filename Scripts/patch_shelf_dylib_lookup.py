#!/usr/bin/env python3
"""构建期补丁：按插件自报的 id 认身份，文件名只当最后兜底。

身份判定顺序：
1. 元数据 CodaPluginInfo|id=...（插件自己写的，改名也不影响）
2. 二进制里的 CodaVer|段名| 标记（老插件都写了这个）
3. 各家自己的字符串特征（CodaTweak v、LRCPlugin）
4. 文件名去版本尾巴

只列 Coda 插件：签名工具塞进来的 libsubstrate、LoadControl 这类直接跳过。

元数据完整格式（除 id 外都可省）：
    CodaPluginInfo|id=codatweak|name=CodaTweak|version=1.33|repo=meizijiu-18/CodaTweak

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
/// 名字不能叫 CodaShelfVersion：文件顶部那个是 NSString 常量。
static NSString *CodaShelfReadVersion(NSString *fileName, NSString *token) {
    NSString *path = CodaShelfBinaryPath(fileName);
    if (path.length == 0) return nil;
    NSString *version = CodaShelfVersionAfterToken([NSData dataWithContentsOfFile:path], token);
    if (version.length > 0) return version;
    return CodaShelfVersionFromName(path);
}

/// 读 CodaPluginInfo|id=..|name=..|version=..|repo=.. 里的某个键。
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

/// 读二进制里自带的「CodaVer|插件名|1.0」标记，返回中间那段的名字。
static NSString *CodaShelfMarkSegment(NSData *data) {
    if (data.length == 0) return nil;
    const char *bytes = data.bytes;
    NSUInteger n = data.length;
    const char *needle = "CodaVer|";
    NSUInteger needleLen = 8;
    for (NSUInteger i = 0; i + needleLen < n; i++) {
        if (memcmp(bytes + i, needle, needleLen) != 0) continue;
        NSUInteger start = i + needleLen, cursor = start;
        while (cursor < n && bytes[cursor] != '|' && bytes[cursor] != 0) cursor++;
        if (cursor <= start) continue;
        return [[NSString alloc] initWithBytes:bytes + start
                                        length:cursor - start
                                      encoding:NSUTF8StringEncoding];
    }
    return nil;
}

/// 读二进制里自带的「CodaVer|插件名|1.0」标记，返回版本号。
static NSString *CodaShelfVersionFromMark(NSData *data) {
    if (data.length == 0) return nil;
    const char *bytes = data.bytes;
    NSUInteger n = data.length;
    const char *needle = "CodaVer|";
    NSUInteger needleLen = 8;
    for (NSUInteger i = 0; i + needleLen < n; i++) {
        if (memcmp(bytes + i, needle, needleLen) != 0) continue;
        NSUInteger cursor = i + needleLen;
        while (cursor < n && bytes[cursor] != '|' && bytes[cursor] != 0) cursor++;
        if (cursor < n && bytes[cursor] == '|') cursor++;
        NSMutableString *version = [NSMutableString string];
        while (cursor < n) {
            char ch = bytes[cursor];
            if ((ch >= '0' && ch <= '9') || ch == '.') {
                [version appendFormat:@"%c", ch];
                cursor++;
            } else {
                break;
            }
        }
        if (version.length > 0) return version;
    }
    return nil;
}

/// 插件身份：先看它自己报的 id，再看二进制标记，最后才看文件名。
static NSString *CodaShelfPluginIDFromData(NSData *data) {
    NSString *declared = CodaShelfMetaValue(data, @"id");
    if (declared.length > 0) return declared.lowercaseString;

    NSString *segment = CodaShelfMarkSegment(data);
    if (segment.length > 0) return segment.lowercaseString;

    if (data.length > 0) {
        NSRange range = NSMakeRange(0, data.length);
        if ([data rangeOfData:[@"CodaTweak v" dataUsingEncoding:NSUTF8StringEncoding]
                      options:0 range:range].location != NSNotFound) {
            return @"codatweak";
        }
        if ([data rangeOfData:[@"LRCPlugin" dataUsingEncoding:NSUTF8StringEncoding]
                      options:0 range:range].location != NSNotFound) {
            return @"lyrics";
        }
    }
    return nil;
}

/// 只认 Coda 插件：要么自己写了 id/版本标记，要么二进制里找得到 Coda。
/// 签名工具塞进来的 libsubstrate、LoadControl 这类两样都没有。
static BOOL CodaShelfLooksLikeCodaPlugin(NSData *data, NSString *file) {
    NSString *lower = file.lowercaseString;
    for (NSString *bad in @[@"libsubstrate", @"loadcontrol", @"libhooker", @"ellekit",
                            @"substitute", @"tweakinjector", @"libblackjack", @"preferenceloader"]) {
        if ([lower containsString:bad]) return NO;
    }
    if (CodaShelfMetaValue(data, @"id").length > 0) return YES;
    if (CodaShelfMarkSegment(data).length > 0) return YES;
    if (data.length > 0) {
        NSRange range = NSMakeRange(0, data.length);
        if ([data rangeOfData:[@"Coda" dataUsingEncoding:NSUTF8StringEncoding]
                      options:0 range:range].location != NSNotFound) return YES;
    }
    return NO;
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

/// 扫 Frameworks 与 App 根目录：包里的 dylib 都列出来，清单外的补一行。
/// 同一个插件只出现一次，判重看 id，不看文件名和显示名。
static NSArray *CodaShelfExtraPluginMetas(NSArray *listed) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundle = [[NSBundle mainBundle] bundlePath];

    // id → 给人看的中文名（内置插件自己那一行也用这些名字）
    NSDictionary<NSString *, NSString *> *knownIDs = @{
        @"autoplay": @"车机播放",
        @"liveactivity": @"灵动岛实时活动",
        @"codatweak": @"CodaTweak",
        @"lyrics": @"歌词增强",
        @"audiofx": @"音效增强",
        @"autonext": @"自动切歌",
        @"dynamiccover": @"动态封面",
        @"artround": @"圆形封面",
        @"shelf": @"插件收纳"
    };
    NSMutableSet<NSString *> *listedNames = [NSMutableSet set];
    for (CodaShelfPluginMeta *meta in listed) {
        if (meta.name.length > 0) [listedNames addObject:meta.name];
    }

    NSMutableArray *extra = [NSMutableArray array];
    NSMutableSet<NSString *> *presentIDs = [NSMutableSet set];
    NSMutableSet<NSString *> *seenFiles = [NSMutableSet set];
    for (NSString *dir in @[[bundle stringByAppendingPathComponent:@"Frameworks"], bundle]) {
        for (NSString *file in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
            if (![[file pathExtension].lowercaseString isEqualToString:@"dylib"]) continue;
            if ([seenFiles containsObject:file]) continue;
            [seenFiles addObject:file];

            NSString *path = [dir stringByAppendingPathComponent:file];
            NSData *data = [NSData dataWithContentsOfFile:path];
            // 签名工具的注入框架/加载器不是 Coda 插件，不列。
            if (!CodaShelfLooksLikeCodaPlugin(data, file)) continue;
            NSString *pluginID = CodaShelfPluginIDFromData(data) ?: CodaShelfNameFromFile(file).lowercaseString;
            [presentIDs addObject:pluginID];

            // 收纳自己不当插件列。
            if ([pluginID isEqualToString:@"shelf"]) continue;
            // 内置插件已经有自己那行，按 id 判重，跟文件叫什么无关。
            NSString *knownName = knownIDs[pluginID];
            if (knownName.length > 0 && [listedNames containsObject:knownName]) continue;

            NSString *display = CodaShelfMetaValue(data, @"name") ?: knownName ?: CodaShelfNameFromFile(file);
            CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
            meta.name = display;
            meta.key = display;
            meta.version = CodaShelfMetaValue(data, @"version")
                        ?: CodaShelfVersionFromMark(data)
                        ?: CodaShelfVersionFromName(path)
                        ?: @"未知";
            meta.repo = CodaShelfMetaValue(data, @"repo");
            meta.browseOnly = YES;
            meta.summary = meta.repo.length > 0
                ? [NSString stringWithFormat:@"包里的插件（%@），点一下去作者仓库", file]
                : [NSString stringWithFormat:@"包里的插件（%@），收纳里没有它的设置页", file];
            [extra addObject:meta];
        }
    }
    [extra sortUsingComparator:^NSComparisonResult(CodaShelfPluginMeta *a, CodaShelfPluginMeta *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];

    // 清单里没写、包里也没有的已知插件，也占一行标「未安装」。
    NSArray<NSArray<NSString *> *> *candidates = @[
        @[@"dynamiccover", @"动态封面", @"kang12138250-byte/coda-dynamic-cover",
          @"锁屏播放网易云的动态封面，需要 iOS 26 以上（还没装，点一下去作者仓库）"],
        @[@"audiofx", @"音效增强", @"kang12138250-byte/CodaAudioFX",
          @"十段均衡、七组预设与悬浮 FX 面板（还没装，点一下去作者仓库）"],
        @[@"autonext", @"自动切歌", @"lanrenwanji/coda-plugins",
          @"播放卡住超过 10 秒就跳下一首（还没装）"]
    ];
    for (NSArray<NSString *> *row in candidates) {
        NSString *pluginID = row[0];
        NSString *name = row[1];
        if ([presentIDs containsObject:pluginID]) continue;
        if ([listedNames containsObject:name]) continue;
        CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
        meta.key = name;
        meta.name = name;
        meta.version = @"未安装";
        meta.repo = row[2];
        meta.browseOnly = YES;
        meta.summary = row[3];
        [extra addObject:meta];
    }
    return extra;
}

'''

NEW_LYRICS = '''static NSString *CodaShelfLyricsVersion(void) {
    // 文件名带版本号就用文件名（CodaLyrics_1.76.dylib），否则读二进制里最大的 v1.xx。
    NSString *path = CodaShelfBinaryPath(@"CodaLyrics.dylib");
    if (path.length == 0) path = CodaShelfBinaryPath(@"CodaLyricsEnhance.dylib");
    if (path.length == 0) return nil;
    NSString *fromName = CodaShelfVersionFromName(path);
    if (fromName.length > 0) return fromName;
    return CodaShelfVVersion([NSData dataWithContentsOfFile:path]);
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
RETURN_INSERT = """    // 清单里没写的 dylib 也列出来：按插件自报的 id 判重，没装的标「未安装」。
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
    print("歌词版本改为文件名优先 + 二进制兜底")
else:
    print("歌词函数结构不匹配，保留原样")

src, count = CALL.subn(r'CodaShelfReadVersion(\1, \2)', src)
print("版本读取调用点替换 %d 处" % count)
if count == 0:
    raise SystemExit("一处都没替换到，先检查源码")

if src.count(RETURN_ANCHOR) != 1:
    raise SystemExit("pluginMetas 的 return list 锚点不唯一（%d 处）" % src.count(RETURN_ANCHOR))
src = src.replace(RETURN_ANCHOR, RETURN_INSERT, 1)
print("接入按 id 判重的插件扫描")

PATH.write_text(src)
print("完成：%s" % PATH)
