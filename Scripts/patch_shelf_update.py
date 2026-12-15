#!/usr/bin/env python3
"""修「检测更新」页：自带插件每个各占一行，联网比最新版本。

以前同一个仓库（lanrenwanji/coda-plugins）的插件按仓库去重合并成「插件收纳」
一行，车机播放、灵动岛实时活动、底栏圆形封面都被吞掉了；而且构建时还在
cellForRow 里硬塞了「随整包发布」文案，不走联网比对。现在：
  1. pluginMetas 里每个插件各占一行（按名字判重），底栏圆形封面也在其中；
  2. 「插件收纳」单独一行，版本取自身版本；
  3. 自带插件的「最新」取仓库 release，但仓库还没发新版时（release 比包里旧）
     以包里自带版本为准，避免显示成「最新 v2.46」这种倒挂；
  4. 不再插入「随整包发布」分支，所有行都正常显示「当前 · 最新 · 已最新/可更新」。

构建时在编译 CodaPluginShelf.dylib 之前跑一次，只改 runner 上的工作区文件。
"""
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m"

OLD_TARGETS = '''    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (CodaShelfPluginMeta *meta in [CodaShelf sharedShelf].pluginMetas) {
        if (meta.repo.length == 0 || [seen containsObject:meta.repo]) continue;
        [seen addObject:meta.repo];
        NSString *label = meta.name;
        NSString *currentVersion = meta.version;
        if ([meta.repo isEqualToString:@"lanrenwanji/coda-plugins"]) {
            // 车机播放、灵动岛实时活动都在同一个仓库，原来这条行的版本会取自它们（v1.0）。
            label = @"插件收纳";
            currentVersion = CodaShelfSelfVersion();
        }
        [targets addObject:@{@"name": label, @"version": currentVersion, @"repo": meta.repo}];
    }
    if (![seen containsObject:@"lanrenwanji/coda-plugins"]) {
        [targets addObject:@{@"name": @"插件收纳", @"version": CodaShelfSelfVersion(),
                             @"repo": @"lanrenwanji/coda-plugins"}];
    }
'''

NEW_TARGETS = '''    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    // 每个插件各占一行（按名字判重）：同一个仓库里的车机播放、灵动岛实时活动、
    // 底栏圆形封面版本各不相同，不能按仓库合并成一行。
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (CodaShelfPluginMeta *meta in [CodaShelf sharedShelf].pluginMetas) {
        NSString *label = meta.name;
        if (meta.repo.length == 0 || label.length == 0 || [seen containsObject:label]) continue;
        [seen addObject:label];
        [targets addObject:@{@"name": label, @"version": meta.version ?: @"未知", @"repo": meta.repo}];
    }
    // 插件收纳自己固定排在最前面（Coda 下一行）。
    [targets insertObject:@{@"name": @"插件收纳", @"version": CodaShelfSelfVersion(),
                            @"repo": @"lanrenwanji/coda-plugins"} atIndex:0];
'''

OLD_APPLY = '''    item.loading = NO;
    item.latest = clean;
    item.newer = clean.length > 0 && CodaShelfVersionNewer(clean, item.current);
'''

NEW_APPLY = '''    // 自带插件跟着整包走：仓库里的 release 可能还停在旧版本号，比包里自带的还低，
    // 这时把包里这个版本当作「最新」，免得显示成「当前 v2.53 · 最新 v2.46」。
    if ([item.repo isEqualToString:@"lanrenwanji/coda-plugins"] &&
        (clean.length == 0 || !CodaShelfVersionNewer(clean, item.current))) {
        clean = item.current;
    }
    item.loading = NO;
    item.latest = clean;
    item.newer = clean.length > 0 && CodaShelfVersionNewer(clean, item.current);
'''

src = open(PATH, encoding="utf-8").read()
if "随整包发布" in src:
    raise SystemExit("源码里还残留「随整包发布」分支，请先清理")
if "插件收纳自己固定排在最前面" in src:
    print("已经打过补丁，跳过")
else:
    if src.count(OLD_TARGETS) != 1:
        raise SystemExit("checkUpdates 锚点数量异常：%d（期望 1）" % src.count(OLD_TARGETS))
    src = src.replace(OLD_TARGETS, NEW_TARGETS, 1)
    if src.count(OLD_APPLY) != 1:
        raise SystemExit("applyLatest 锚点数量异常：%d（期望 1）" % src.count(OLD_APPLY))
    src = src.replace(OLD_APPLY, NEW_APPLY, 1)
    with open(PATH, "w", encoding="utf-8") as handle:
        handle.write(src)
    print("已修检测更新列表：每个插件一行 + 自带插件版本取高者")
