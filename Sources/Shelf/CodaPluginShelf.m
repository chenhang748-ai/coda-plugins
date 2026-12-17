//
//  CodaPluginShelf.m
//  Coda 插件合集 · 插件收纳
//
//  设计目标：
//    1. 设置页顶部只留一个「插件」按钮（液态玻璃样式），点开是统一的插件收纳列表；
//    2. 第三方插件自己往设置页塞的按钮（CodaTweak 的「插件」、歌词增强的「歌词显示」）
//       连同外面的胶囊容器一起删掉，页面上不再出现第二个入口、也不再留空壳；
//    3. 收纳列表里每一项直接实例化插件自己的设置页类，不依赖它们那颗按钮，
//       所以按钮被删掉也不影响进入各自的设置页。
//
//  踩过的坑：
//    · Coda 设置页是 SwiftUI NavigationStack，宿主 _UIHostingController 的
//      navigationController 是 nil，只能在窗口层级里找 UINavigationBar；
//    · 插件的入口按钮外面还有一层胶囊容器，只删按钮会留下白色空壳；
//      SwiftUI 重排后容器位置会漂，必须每帧按「文本 + 外形」重新识别；
//    · 不能把按钮塞进它们的容器里（坐标空间是容器的，位置会跑到标题下面），
//      我们的按钮挂在导航栏的父视图上，用导航栏坐标换算。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

static NSString *const CodaShelfConfigFile = @"CodaPlugins.plist";
static const NSInteger CodaShelfButtonTag = 0x53484631; // 'SHF1'
static NSString *const CodaShelfVersion = @"2.47";
/// 自身版本也写进二进制，运行时优先读它，改版本时只改上面那一行即可。
static NSString *const CodaShelfVersionMark = @"CodaVer|Shelf|2.47";
static BOOL CodaShelfVersionIsUnknown(NSString *version);
static NSString *CodaShelfSelfVersion(void);
static char CodaShelfKeyAssociation;

#pragma mark - 配置

static NSString *CodaShelfConfigPath(void) {
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (documents.length == 0) return nil;
    return [documents stringByAppendingPathComponent:CodaShelfConfigFile];
}

static NSMutableDictionary *CodaShelfConfig(void) {
    NSString *path = CodaShelfConfigPath();
    NSDictionary *loaded = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    return [loaded isKindOfClass:NSDictionary.class] ? [loaded mutableCopy] : [NSMutableDictionary dictionary];
}

static BOOL CodaShelfBool(NSString *key, BOOL fallback) {
    id value = CodaShelfConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value boolValue];
    return fallback;
}

static void CodaShelfSetBool(NSString *key, BOOL value) {
    NSString *path = CodaShelfConfigPath();
    if (path.length == 0) return;
    NSMutableDictionary *config = CodaShelfConfig();
    config[key] = @(value);
    [config writeToFile:path atomically:YES];
}

/// 数值型配置（秒数、次数）。文件里可能是 NSNumber，也可能是手填的字符串。
static double CodaShelfDouble(NSString *key, double fallback) {
    id value = CodaShelfConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue];
    if ([value isKindOfClass:NSString.class]) {
        NSScanner *scanner = [NSScanner scannerWithString:(NSString *)value];
        double parsed = 0;
        if ([scanner scanDouble:&parsed] && parsed > 0) return parsed;
    }
    return fallback;
}

static void CodaShelfSetDouble(NSString *key, double value) {
    NSString *path = CodaShelfConfigPath();
    if (path.length == 0) return;
    NSMutableDictionary *config = CodaShelfConfig();
    config[key] = @(value);
    [config writeToFile:path atomically:YES];
}

#pragma mark - 类名查找

/// 按类名后缀找类：Swift 类在 ObjC 运行时里带模块前缀（Module.Class），
/// 纯 ObjC 类就是裸类名，两种都兼容。
static Class CodaShelfClassWithSuffix(NSString *suffix) {
    Class direct = NSClassFromString(suffix);
    if (direct) return direct;

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    Class found = Nil;
    for (unsigned int index = 0; index < count && !found; index++) {
        NSString *name = NSStringFromClass(classes[index]);
        if ([name hasSuffix:suffix]) found = classes[index];
    }
    free(classes);
    return found;
}

#pragma mark - 窗口层级

static UIWindow *CodaShelfKeyWindow(void) {
    UIApplication *app = UIApplication.sharedApplication;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window.isKeyWindow) return window;
            }
        }
    }
    for (UIWindow *window in app.windows) {
        if (window.isKeyWindow) return window;
    }
    return app.windows.firstObject;
}

static void CodaShelfCollectNavBars(UIView *view, NSMutableArray<UINavigationBar *> *result, NSInteger depth) {
    if (!view || depth > 20) return;
    if ([view isKindOfClass:UINavigationBar.class] && !view.hidden) {
        [result addObject:(UINavigationBar *)view];
    }
    for (UIView *subview in view.subviews) {
        CodaShelfCollectNavBars(subview, result, depth + 1);
    }
}

static void CodaShelfCollectWindows(NSMutableArray<UIWindow *> *result);

static UINavigationBar *CodaShelfFindSettingsBar(void) {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    CodaShelfCollectWindows(windows);
    UINavigationBar *fallback = nil;
    for (UIWindow *window in windows) {
        NSMutableArray<UINavigationBar *> *bars = [NSMutableArray array];
        CodaShelfCollectNavBars(window, bars, 0);
        for (UINavigationBar *bar in bars) {
            if (bar.bounds.size.height < 20) continue;
            NSString *title = bar.topItem.title ?: @"";
            if ([title containsString:@"设置"]) return bar;
            if (!fallback) fallback = bar;
        }
    }
    return fallback;
}

#pragma mark - 视图识别

static NSString *CodaShelfTitleOf(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) {
        UIButton *button = (UIButton *)view;
        NSString *text = [button titleForState:UIControlStateNormal];
        if (text.length == 0) text = button.currentTitle;
        if (text.length == 0) text = button.titleLabel.text;
        return text ?: @"";
    }
    if ([view isKindOfClass:UILabel.class]) {
        return ((UILabel *)view).text ?: @"";
    }
    return @"";
}

/// 收集子树里现成的文本视图（按钮 / 标签）。
static void CodaShelfCollectTextViews(UIView *view, NSMutableArray<UIView *> *result, NSInteger depth) {
    if (!view || depth > 6) return;
    NSString *text = CodaShelfTitleOf(view);
    if (text.length > 0) {
        [result addObject:view];
        return;
    }
    for (UIView *subview in view.subviews) {
        CodaShelfCollectTextViews(subview, result, depth + 1);
    }
}

/// 整棵子树里是否出现了任意一个关键字（用来判断「这一页是不是设置页」）。
static BOOL CodaShelfTreeHasText(UIView *view, NSArray<NSString *> *needles, NSInteger depth) {
    if (!view || depth > 10) return NO;
    NSString *text = CodaShelfTitleOf(view);
    if (text.length > 0) {
        for (NSString *needle in needles) {
            if ([text containsString:needle]) return YES;
        }
        return NO;
    }
    for (UIView *subview in view.subviews) {
        if (CodaShelfTreeHasText(subview, needles, depth + 1)) return YES;
    }
    return NO;
}

static void CodaShelfCollectWindows(NSMutableArray<UIWindow *> *result) {
    UIApplication *app = UIApplication.sharedApplication;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window && !window.hidden) [result addObject:window];
            }
        }
    }
    for (UIWindow *window in app.windows) {
        if (window && !window.hidden && ![result containsObject:window]) [result addObject:window];
    }
}

static NSString *CodaShelfTextIn(UIView *view) {
    NSMutableArray<UIView *> *texts = [NSMutableArray array];
    CodaShelfCollectTextViews(view, texts, 0);
    NSMutableString *joined = [NSMutableString string];
    for (UIView *textView in texts) {
        NSString *text = CodaShelfTitleOf(textView);
        if (text.length > 0) [joined appendString:text];
    }
    return joined;
}

/// 胶囊外形：高度、宽度在合理区间，并且有圆角、有可见底色或是毛玻璃。
static BOOL CodaShelfLooksLikeCapsule(UIView *view) {
    if (!view) return NO;
    CGRect bounds = view.bounds;
    if (bounds.size.height < 22 || bounds.size.height > 76) return NO;
    if (bounds.size.width < 40 || bounds.size.width > 320) return NO;
    if (view.layer.cornerRadius > 0) return YES;
    if ([view isKindOfClass:UIVisualEffectView.class]) return YES;
    UIColor *background = view.backgroundColor;
    if (background && CGColorGetAlpha(background.CGColor) > 0.05) return YES;
    return NO;
}

/// 是不是我们自己那个「插件」按钮及其内部视图。
static BOOL CodaShelfIsOurs(UIView *view) {
    UIView *cursor = view;
    for (NSInteger level = 0; level < 4 && cursor; level++) {
        if (cursor.tag == CodaShelfButtonTag || cursor.tag == 0x53484632 || cursor.tag == 0x53484633) return YES;
        cursor = cursor.superview;
    }
    return NO;
}

/// 收集子树里所有像胶囊的视图。
static void CodaShelfCollectCapsules(UIView *view, NSMutableArray<UIView *> *result, NSInteger depth) {
    if (!view || depth > 10) return;
    if (CodaShelfLooksLikeCapsule(view) && !CodaShelfIsOurs(view)) {
        [result addObject:view];
    }
    for (UIView *subview in view.subviews) {
        CodaShelfCollectCapsules(subview, result, depth + 1);
    }
}

#pragma mark - 入口拦截（在视图入树的瞬间就隐掉）

static BOOL CodaShelfIsForeignTag(NSInteger tag);

/// 第三方入口的识别：固定 tag 或左上角带「插件 / 歌词」字样的小控件。
static BOOL CodaShelfViewIsForeignEntry(UIView *view) {
    if (!view) return NO;
    if (view.tag == CodaShelfButtonTag || view.tag == 0x53484632 || view.tag == 0x53484633) return NO;
    if (CodaShelfIsForeignTag(view.tag)) return YES;
    NSString *text = CodaShelfTitleOf(view);
    if (text.length == 0) return NO;
    if ([text containsString:@"完成"] || [text containsString:@"取消"] ||
        [text containsString:@"返回"] || [text containsString:@"关闭"]) return NO;
    return [text isEqualToString:@"歌词显示"] || [text isEqualToString:@"x插件"];
}

static IMP CodaShelfOriginalAddSubview = NULL;

/// 只对导航栏那一层（导航栏本身或它的直接容器）做文字识别，
/// 免得把收纳列表里的「第三方插件」标题也一起隐掉。
static BOOL CodaShelfSuperviewIsBarChrome(UIView *view) {
    UIView *cursor = view;
    for (NSInteger level = 0; level < 2 && cursor; level++) {
        if ([cursor isKindOfClass:UINavigationBar.class]) return YES;
        if ([NSStringFromClass(cursor.class) containsString:@"NavigationBar"]) return YES;
        cursor = cursor.superview;
    }
    return NO;
}

static void CodaShelfAddSubviewHook(UIView *self, SEL _cmd, UIView *view) {
    ((void (*)(id, SEL, UIView *))CodaShelfOriginalAddSubview)(self, _cmd, view);
    @try {
        BOOL foreignTag = view && view.tag != CodaShelfButtonTag &&
            view.tag != 0x53484632 && view.tag != 0x53484633 && CodaShelfIsForeignTag(view.tag);
        BOOL foreignText = CodaShelfViewIsForeignEntry(view) && CodaShelfSuperviewIsBarChrome(self);
        if (foreignTag || foreignText) {
            view.hidden = YES;
            view.alpha = 0.0;
            view.userInteractionEnabled = NO;
        }
    } @catch (__unused NSException *exception) {
    }
}

static void CodaShelfInstallAddSubviewHook(void) {
    if (CodaShelfOriginalAddSubview) return;
    Method method = class_getInstanceMethod(UIView.class, @selector(addSubview:));
    if (!method) return;
    CodaShelfOriginalAddSubview = method_getImplementation(method);
    method_setImplementation(method, (IMP)CodaShelfAddSubviewHook);
}

#pragma mark - 左导航栏按钮拦截（歌词增强走的是系统 UIBarButtonItem 这条路）

static BOOL CodaShelfItemIsForeign(UIBarButtonItem *item) {
    if (!item) return NO;
    NSString *title = item.title ?: @"";
    if ([title isEqualToString:@"歌词显示"] || [title isEqualToString:@"x插件"]) return YES;
    UIView *custom = item.customView;
    if (custom) {
        if (CodaShelfIsForeignTag(custom.tag)) return YES;
        if (CodaShelfViewIsForeignEntry(custom)) return YES;
    }
    return NO;
}

static IMP CodaShelfOriginalSetLeftItem = NULL;
static IMP CodaShelfOriginalSetLeftItems = NULL;

static void CodaShelfSetLeftItemHook(UINavigationItem *self, SEL _cmd, UIBarButtonItem *item) {
    if (CodaShelfItemIsForeign(item)) item = nil;
    ((void (*)(id, SEL, UIBarButtonItem *))CodaShelfOriginalSetLeftItem)(self, _cmd, item);
}

static void CodaShelfSetLeftItemsHook(UINavigationItem *self, SEL _cmd, NSArray<UIBarButtonItem *> *items) {
    NSMutableArray<UIBarButtonItem *> *kept = [NSMutableArray array];
    for (UIBarButtonItem *item in items) {
        if (!CodaShelfItemIsForeign(item)) [kept addObject:item];
    }
    ((void (*)(id, SEL, NSArray *))CodaShelfOriginalSetLeftItems)(self, _cmd, kept.count > 0 ? kept : nil);
}

static void CodaShelfInstallLeftItemHook(void) {
    if (CodaShelfOriginalSetLeftItem && CodaShelfOriginalSetLeftItems) return;
    Class cls = UINavigationItem.class;
    if (!CodaShelfOriginalSetLeftItem) {
        Method m = class_getInstanceMethod(cls, @selector(setLeftBarButtonItem:));
        if (m) {
            CodaShelfOriginalSetLeftItem = method_getImplementation(m);
            method_setImplementation(m, (IMP)CodaShelfSetLeftItemHook);
        }
    }
    if (!CodaShelfOriginalSetLeftItems) {
        Method m = class_getInstanceMethod(cls, @selector(setLeftBarButtonItems:));
        if (m) {
            CodaShelfOriginalSetLeftItems = method_getImplementation(m);
            method_setImplementation(m, (IMP)CodaShelfSetLeftItemsHook);
        }
    }
}

static void CodaShelfScrubNavigationItem(UINavigationItem *item) {
    if (!item) return;
    NSArray<UIBarButtonItem *> *lefts = item.leftBarButtonItems;
    if (lefts.count > 0) {
        NSMutableArray<UIBarButtonItem *> *kept = [NSMutableArray array];
        for (UIBarButtonItem *one in lefts) {
            if (!CodaShelfItemIsForeign(one)) [kept addObject:one];
        }
        if (kept.count != lefts.count) {
            item.leftBarButtonItems = kept.count > 0 ? kept : nil;
        }
    } else if (CodaShelfItemIsForeign(item.leftBarButtonItem)) {
        item.leftBarButtonItem = nil;
    }
}

@interface CodaShelf : NSObject
@property (nonatomic, strong) UIBarButtonItem *entryItem;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) CGRect lastPillRectInBar;
@property (nonatomic, assign) BOOL hasPillRect;
@property (nonatomic, strong) NSHashTable *hiddenNativeViews;
@property (nonatomic, assign) BOOL fxButtonHidden;
@property (nonatomic, assign) BOOL nativeHidden;
@property (nonatomic, assign) BOOL preferencesLoaded;
@property (nonatomic, assign) BOOL audioGuardInstalled;
+ (instancetype)sharedShelf;
- (void)start;
- (void)applyVisualPreferences;
- (void)activatePlaybackSession;
- (void)installAudioGuard;
- (NSArray<NSString *> *)installedPlugins;
- (NSArray *)pluginMetas;
- (UIViewController *)settingsControllerForPlugin:(NSString *)key;
@end

#pragma mark - 列表行

@interface CodaShelfRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, copy) NSString *pluginKey;
@property (nonatomic, copy) NSString *repoKey;
/// 开关直接写这个键（语义是「启用」，用插件自己读的那个键），
/// 不像 pluginKey 那样绕一层 xxxDisabled。
@property (nonatomic, copy) NSString *enableKey;
+ (instancetype)switchRow:(NSString *)title detail:(NSString *)detail key:(NSString *)key;
+ (instancetype)linkRow:(NSString *)title detail:(NSString *)detail;
+ (instancetype)pluginRow:(NSString *)title;
@end

@implementation CodaShelfRow
+ (instancetype)switchRow:(NSString *)title detail:(NSString *)detail key:(NSString *)key {
    CodaShelfRow *row = [CodaShelfRow new];
    row.title = title;
    row.detail = detail;
    row.prefKey = key;
    return row;
}
+ (instancetype)linkRow:(NSString *)title detail:(NSString *)detail {
    CodaShelfRow *row = [CodaShelfRow new];
    row.title = title;
    row.detail = detail;
    return row;
}
+ (instancetype)pluginRow:(NSString *)title {
    CodaShelfRow *row = [CodaShelfRow new];
    row.title = title;
    row.detail = @"点按进入该插件自己的设置页";
    row.pluginKey = title;
    return row;
}
@end

#pragma mark - 内置插件页面（上车自动播放 / 灵动岛实时活动）

@interface CodaShelfBuiltinVC : UITableViewController
@property (nonatomic, copy) NSString *pluginName;
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, copy) NSString *explain;
@end

@implementation CodaShelfBuiltinVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.pluginName;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, CGFLOAT_MIN)];
    self.tableView.sectionHeaderHeight = CGFLOAT_MIN;

    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(goBack)];
    self.navigationItem.leftBarButtonItem = back;
}

- (void)goBack {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 1; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return @"这个页面由插件收纳提供，与插件收纳共用同一份配置。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *reuse = @"CodaShelfBuiltinCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];

    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.detailTextLabel.numberOfLines = 0;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (indexPath.section == 0) {
        cell.textLabel.text = @"功能开关";
        cell.detailTextLabel.text = self.explain;
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = CodaShelfBool(self.prefKey, YES);
        objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, self.prefKey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else {
        cell.textLabel.text = @"说明";
        cell.detailTextLabel.text = @"开关写入 Documents/CodaPlugins.plist，重启 App 后完全生效。";
    }
    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    id key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if ([key isKindOfClass:NSString.class] && [key length] > 0) {
        CodaShelfSetBool(key, sender.isOn);
    }
}

@end

#pragma mark - 自动切歌页面（CodaAutoNext）

@interface CodaShelfAutoNextVC : UITableViewController
@end

@implementation CodaShelfAutoNextVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自动切歌";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, CGFLOAT_MIN)];
    self.tableView.sectionHeaderHeight = CGFLOAT_MIN;

    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(goBack)];
    self.navigationItem.leftBarButtonItem = back;
}

- (void)goBack {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return 2;
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"总开关";
    if (section == 1) return @"参数";
    return @"说明";
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 上层 push 时会把标题改成「自动切歌  v1.0」，这里压回干净的名字。
    self.title = @"自动切歌";
    [self.tableView reloadData];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"关掉之后插件完全不碰播放器，卡住也不跳。这一项和收纳列表那一行的开关是同一个键，两边同步。";
    if (section == 1) return @"点一行改数值，改完下一轮检测就生效，不用重启 App。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 2) {
        // 说明两行用副标题样式，正文能换行，别被 Value1 挤成一行。
        static NSString *noteReuse = @"CodaShelfAutoNextNoteCell";
        UITableViewCell *note = [tableView dequeueReusableCellWithIdentifier:noteReuse];
        if (!note) note = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:noteReuse];
        note.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        note.detailTextLabel.numberOfLines = 0;
        note.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        note.accessoryView = nil;
        note.accessoryType = UITableViewCellAccessoryNone;
        note.selectionStyle = UITableViewCellSelectionStyleNone;
        if (indexPath.row == 0) {
            note.textLabel.text = @"怎么判断卡住";
            note.detailTextLabel.text = @"播放器显示在播、进度却连续几十秒没往前走，就当成卡住，发一次「下一首」。";
        } else {
            note.textLabel.text = @"为什么还要限次数";
            note.detailTextLabel.text = @"整个队列都放不出来时，不限制会一路跳到底。连跳够次数后插件停手，等你自己处理。";
        }
        return note;
    }

    static NSString *reuse = @"CodaShelfAutoNextCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:reuse];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (indexPath.section == 0) {
        cell.textLabel.text = @"卡住就自动下一首";
        cell.detailTextLabel.text = nil;
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = CodaShelfBool(@"AutoNextEnabled", YES);
        objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, @"AutoNextEnabled",
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        return cell;
    }

    double seconds = CodaShelfDouble(@"AutoNextStallSeconds", 10);
    double skips = CodaShelfDouble(@"AutoNextMaxSkips", 5);
    if (indexPath.row == 0) {
        cell.textLabel.text = @"卡住多少秒算卡住";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%g 秒", seconds];
    } else {
        cell.textLabel.text = @"最多连跳几首";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%g 次", skips];
    }
    cell.detailTextLabel.textColor = UIColor.systemBlueColor;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    NSString *key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if (![key isKindOfClass:NSString.class] || key.length == 0) return;
    CodaShelfSetBool(key, sender.isOn);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 1) return;

    if (indexPath.row == 0) {
        [self askForNumberWithTitle:@"卡住多少秒算卡住"
                             detail:@"播放进度连续这么久没动才跳，太短容易把正常缓冲切掉。建议 8 ~ 15 秒。"
                                key:@"AutoNextStallSeconds"
                           fallback:10
                            minimum:3
                            maximum:120
                          isInteger:NO];
    } else {
        [self askForNumberWithTitle:@"最多连跳几首"
                             detail:@"连续跳这么多次后插件停手，避免整个队列都放不出来时一路跳空。建议 3 ~ 10 次。"
                                key:@"AutoNextMaxSkips"
                           fallback:5
                            minimum:1
                            maximum:50
                          isInteger:YES];
    }
}

- (void)askForNumberWithTitle:(NSString *)title
                       detail:(NSString *)detail
                          key:(NSString *)key
                     fallback:(double)fallback
                      minimum:(double)minimum
                      maximum:(double)maximum
                    isInteger:(BOOL)isInteger {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:detail
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = isInteger ? UIKeyboardTypeNumberPad : UIKeyboardTypeDecimalPad;
        field.text = [NSString stringWithFormat:@"%g", CodaShelfDouble(key, fallback)];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = alert.textFields.firstObject.text ?: @"";
        double value = text.doubleValue;
        if (value < minimum) value = minimum;
        if (value > maximum) value = maximum;
        if (isInteger) value = (double)((NSInteger)value);
        CodaShelfSetDouble(key, value);
        [weakSelf.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - 车机播放页面（自动播放 + 快捷指令 合并）

@interface CodaShelfCarPlayVC : UITableViewController
@end

@implementation CodaShelfCarPlayVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"车机播放";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, CGFLOAT_MIN)];
    self.tableView.sectionHeaderHeight = CGFLOAT_MIN;

    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(goBack)];
    self.navigationItem.leftBarButtonItem = back;
}

- (void)goBack {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return 3;
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"播放行为";
    if (section == 1) return @"快捷指令动作";
    return @"怎么用";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"息屏守护在插件层完成：锁屏那一下拦下暂停，并把音频会话重新激活；不动 Coda 的音频类别，车载与灵动岛显示照旧。";
    if (section == 2) return @"自动播放与快捷指令来自 xxbcf/Coda 的 official-live 分支，本包做成了注入版。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *reuse = @"CodaShelfCarPlayCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"检测到车机就续播";
            cell.detailTextLabel.text = @"蓝牙 / CarPlay 接入且播放器处于暂停时，自动续播上次那首。开关重启 App 后完全生效。";
            cell.accessoryView = [self switchForPref:@"AutoplayEnabled"];
        } else {
            cell.textLabel.text = @"息屏继续播放";
            cell.detailTextLabel.text = @"锁屏、息屏后不打断播放，Coda 默认会在这里停一下。";
            cell.accessoryView = [self switchForPref:@"KeepPlayingWhenLocked"];
        }
        return cell;
    }

    if (indexPath.section == 1) {
        NSArray<NSString *> *actions = @[@"Coda 播放", @"Coda 暂停", @"Coda 播放/暂停"];
        cell.textLabel.text = actions[indexPath.row];
        cell.detailTextLabel.text = @"后台执行，不亮屏；在快捷指令 App 里搜索这个名字添加";
        return cell;
    }

    if (indexPath.row == 0) {
        cell.textLabel.text = @"蓝牙 / CarPlay 自动化";
        cell.detailTextLabel.text = @"触发条件选车机蓝牙接入，动作选「Coda 播放」，关掉「运行前询问」，上车即续播。";
    } else {
        cell.textLabel.text = @"灵动岛 / 锁屏实时活动";
        cell.detailTextLabel.text = @"播放时灵动岛和锁屏显示当前歌曲，点一下跳回 Coda。锁屏能继续放说明这一项正常。";
    }
    return cell;
}

- (UISwitch *)switchForPref:(NSString *)key {
    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.on = CodaShelfBool(key, YES);
    objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    return toggle;
}

- (void)toggleChanged:(UISwitch *)sender {
    id key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if ([key isKindOfClass:NSString.class] && [key length] > 0) {
        CodaShelfSetBool(key, sender.isOn);
    }
}

@end

#pragma mark - 音效增强页面

@interface CodaShelfAudioFXVC : UITableViewController
@end

@implementation CodaShelfAudioFXVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"音效增强";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, CGFLOAT_MIN)];
    self.tableView.sectionHeaderHeight = CGFLOAT_MIN;

    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(goBack)];
    self.navigationItem.leftBarButtonItem = back;
}

- (void)goBack {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)toggleFXButton:(UISwitch *)sender {
    CodaShelf *shelf = [CodaShelf sharedShelf];
    shelf.preferencesLoaded = YES;
    shelf.fxButtonHidden = !sender.isOn;
    CodaShelfSetBool(@"CodaFXButtonHidden", shelf.fxButtonHidden);
    [shelf applyVisualPreferences];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 3;
    if (section == 1) return 2;
    return 1;
}

/// 开关行右侧的白胶囊开关，和 Coda 设置页里的开关长得一样。
static UISwitch *CodaShelfFXSwitch(BOOL on, id target, SEL action) {
    UISwitch *toggle = [UISwitch new];
    toggle.on = on;
    toggle.onTintColor = UIColor.systemRedColor;
    [toggle addTarget:target action:action forControlEvents:UIControlEventValueChanged];
    return toggle;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"实时处理";
    if (section == 1) return @"怎么打开面板";
    return @"来源";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"参数在面板里调，改完自动保存，下次进 App 仍是这套。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *reuse = @"CodaShelfFXCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;

    if (indexPath.section == 0) {
        NSArray<NSString *> *titles = @[@"十段均衡器", @"七组预设", @"增益与声场"];
        NSArray<NSString *> *details = @[
            @"31 Hz ~ 16 kHz，每段 -12 dB ~ +12 dB",
            @"原声、流行、摇滚、低音、人声、电音、古典",
            @"前级增益、低音增强、声场宽度，外加防爆音软限幅",
        ];
        cell.textLabel.text = titles[indexPath.row];
        cell.detailTextLabel.text = details[indexPath.row];
        return cell;
    }

    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"界面上的 FX 按钮";
            cell.detailTextLabel.text = @"装好后所有页面都会浮一个 FX 圆钮，点开就是调音面板，可拖动。";
            cell.accessoryView = CodaShelfFXSwitch(!CodaShelfBool(@"CodaFXButtonHidden", NO),
                                                   self, @selector(toggleFXButton:));
        } else {
            cell.textLabel.text = @"三指轻点屏幕";
            cell.detailTextLabel.text = @"不想看见按钮时，三指轻点任意位置也能呼出面板。";
        }
        return cell;
    }

    cell.textLabel.text = @"kang12138250-byte/CodaAudioFX";
    cell.detailTextLabel.text = @"第三方插件，通过 fishhook 拦 AudioUnit 渲染回调做实时 DSP。";
    return cell;
}

@end

#pragma mark - 插件信息

/// 每个插件在收纳列表里的开关，落到配置里就是 <Key> 是否被禁用。
static NSString *CodaShelfPluginDisabledKey(NSString *pluginKey) {
    if (pluginKey.length == 0) return nil;
    if ([pluginKey containsString:@"车机"]) return @"CarPlayDisabled";
    if ([pluginKey containsString:@"灵动岛"]) return @"LiveActivityDisabled";
    if ([pluginKey containsString:@"音效"]) return @"AudioFXDisabled";
    if ([pluginKey containsString:@"歌词"]) return @"LyricsDisabled";
    if ([pluginKey containsString:@"Tweak"]) return @"TweakDisabled";
    return nil;
}

static BOOL CodaShelfPluginDisabled(NSString *pluginKey) {
    NSString *key = CodaShelfPluginDisabledKey(pluginKey);
    if (key.length == 0) return NO;
    // 音效增强默认关闭：它会把 EQ 节点插进 AVAudioEngine，装上就会让锁屏暂停。
    BOOL fallback = [pluginKey containsString:@"音效"] ? YES : NO;
    return CodaShelfBool(key, fallback);
}

/// 音效增强按需加载：dylib 在包里但不随启动加载，只有用户打开它的开关才 dlopen。
static BOOL CodaShelfLoadAudioFX(void) {
    void *handle = dlopen("@executable_path/Frameworks/CodaAudioFX.dylib", RTLD_NOW | RTLD_GLOBAL);
    if (!handle) handle = dlopen("Frameworks/CodaAudioFX.dylib", RTLD_NOW | RTLD_GLOBAL);
    NSLog(@"[CodaShelf] 按需加载 CodaAudioFX：%@", handle ? @"成功" : @"失败");
    return handle != NULL;
}

@interface CodaShelfPluginMeta : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *repo;
@property (nonatomic, copy) NSString *summary;
/// 列表行右侧开关写哪个键（语义是「启用」，直接用插件自己读的键）。
@property (nonatomic, copy) NSString *enableKey;
/// 没有自己的设置页、点一下只能跳作者仓库的插件（比如动态封面）。
@property (nonatomic, assign) BOOL browseOnly;
@end

/// 从插件自己的二进制里读它写死的仓库地址（形如 github.com/owner/repo），
/// 这样「检测更新」用的是插件作者自己声明的地址，而不是我们猜的。
static NSString *CodaShelfRepoFromBinary(NSString *fileName) {
    static NSMutableDictionary<NSString *, NSString *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    if (fileName.length == 0) return nil;
    @synchronized (cache) {
        NSString *cached = cache[fileName];
        if (cached.length > 0) return [cached isEqualToString:@"-"] ? nil : cached;
    }

    NSString *path = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:fileName];
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSString *found = nil;

    if (data.length > 0) {
        const char *bytes = data.bytes;
        NSUInteger length = data.length;
        const char *needle = "github.com/";
        const NSUInteger needleLen = 11;
        for (NSUInteger index = 0; index + needleLen < length; index++) {
            if (memcmp(bytes + index, needle, needleLen) != 0) continue;
            NSUInteger cursor = index + needleLen;
            NSUInteger start = cursor;
            while (cursor < length) {
                char ch = bytes[cursor];
                BOOL allowed = (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
                               (ch >= '0' && ch <= '9') || ch == '-' || ch == '_' || ch == '.' || ch == '/';
                if (!allowed) break;
                cursor++;
            }
            if (cursor <= start) continue;
            NSString *raw = [[NSString alloc] initWithBytes:bytes + start length:cursor - start encoding:NSUTF8StringEncoding];
            if (raw.length == 0) continue;
            NSArray<NSString *> *pieces = [raw componentsSeparatedByString:@"/"];
            if (pieces.count < 2) continue;
            NSString *owner = pieces[0];
            NSString *repo = [pieces[1] stringByReplacingOccurrencesOfString:@".git" withString:@""];
            if (owner.length < 2 || repo.length < 2) continue;
            found = [NSString stringWithFormat:@"%@/%@", owner, repo];
            break;
        }
    }

    @synchronized (cache) {
        cache[fileName] = found.length > 0 ? found : @"-";
    }
    return found;
}

static BOOL CodaShelfDylibInstalled(NSString *fileName) {
    if (fileName.length == 0) return NO;
    NSString *root = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:fileName];
    if ([NSFileManager.defaultManager fileExistsAtPath:root]) return YES;
    NSString *frameworks = [[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks"]
                            stringByAppendingPathComponent:fileName];
    return [NSFileManager.defaultManager fileExistsAtPath:frameworks];
}

@implementation CodaShelfPluginMeta
@end

#pragma mark - 检测更新结果页

@interface CodaShelfUpdateItem : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *current;
@property (nonatomic, copy) NSString *latest;
@property (nonatomic, copy) NSString *repo;
@property (nonatomic, assign) BOOL newer;
@property (nonatomic, assign) BOOL loading;
@end

@implementation CodaShelfUpdateItem
@end

static NSArray<NSNumber *> *CodaShelfVersionParts(NSString *version) {
    NSString *clean = [version ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length > 0 && ([clean hasPrefix:@"v"] || [clean hasPrefix:@"V"])) {
        clean = [clean substringFromIndex:1];
    }
    NSMutableArray<NSNumber *> *parts = [NSMutableArray array];
    for (NSString *piece in [clean componentsSeparatedByString:@"."]) {
        [parts addObject:@(piece.integerValue)];
    }
    return parts;
}

static BOOL CodaShelfVersionNewer(NSString *candidate, NSString *baseline) {
    NSArray<NSNumber *> *a = CodaShelfVersionParts(candidate);
    NSArray<NSNumber *> *b = CodaShelfVersionParts(baseline);
    NSUInteger count = MAX(a.count, b.count);
    for (NSUInteger index = 0; index < count; index++) {
        NSInteger left = index < a.count ? a[index].integerValue : 0;
        NSInteger right = index < b.count ? b[index].integerValue : 0;
        if (left != right) return left > right;
    }
    return NO;
}

@interface CodaShelfUpdateVC : UITableViewController
@property (nonatomic, strong) NSMutableArray<CodaShelfUpdateItem *> *items;
- (void)applyLatest:(NSString *)latest atIndex:(NSInteger)index;
@end

@implementation CodaShelfUpdateVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"检测更新";
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, CGFLOAT_MIN)];

    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(closePage)];
    close.tintColor = UIColor.systemRedColor;
    self.navigationItem.rightBarButtonItem = close;
}

- (void)closePage {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)applyLatest:(NSString *)latest atIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.items.count) return;
    CodaShelfUpdateItem *item = self.items[index];
    NSString *clean = [latest ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length > 0 && ([clean hasPrefix:@"v"] || [clean hasPrefix:@"V"])) {
        clean = [clean substringFromIndex:1];
    }
    item.loading = NO;
    item.latest = clean;
    item.newer = clean.length > 0 && CodaShelfVersionNewer(clean, item.current);
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:index inSection:0]]
                          withRowAnimation:UITableViewRowAnimationNone];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"每行结果回来就填一行；点按标有「可更新」的一项，会跳到该插件的发布页。";
}

/// 检测更新页里的版本串。没装的插件不该拼成「当前 v未安装」。
static NSString *CodaShelfUpdateText(NSString *version, NSString *prefix) {
    NSString *text = version.length ? version : @"未知";
    if ([text isEqualToString:@"未安装"] || [text isEqualToString:@"未知"]) {
        return [prefix stringByAppendingString:text];
    }
    return [NSString stringWithFormat:@"%@v%@", prefix, text];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *reuse = @"CodaShelfUpdateCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];

    CodaShelfUpdateItem *item = self.items[indexPath.row];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.textLabel.text = item.name;
    cell.detailTextLabel.numberOfLines = 2;
    cell.accessoryView = nil;

    if (item.loading) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · 正在检测…",
                                     CodaShelfUpdateText(item.current, @"当前 ")];
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        cell.accessoryView = spinner;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    if (item.latest.length == 0) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · 联网获取失败",
                                     CodaShelfUpdateText(item.current, @"当前 ")];
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSString *state = item.newer ? @"可更新" : @"已最新";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@",
                                     CodaShelfUpdateText(item.current, @"当前 "),
                                     CodaShelfUpdateText(item.latest, @"最新 "),
                                     state];
        cell.detailTextLabel.textColor = item.newer ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
        cell.accessoryType = item.newer ? UITableViewCellAccessoryDisclosureIndicator
                                        : UITableViewCellAccessoryNone;
        cell.selectionStyle = item.newer ? UITableViewCellSelectionStyleDefault
                                         : UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    CodaShelfUpdateItem *item = self.items[indexPath.row];
    if (!item.newer || item.repo.length == 0) return;
    NSString *address = [NSString stringWithFormat:@"https://github.com/%@/releases/latest", item.repo];
    NSURL *url = [NSURL URLWithString:address];
    if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

@end

#pragma mark - 插件收纳列表

@interface CodaShelfListVC : UITableViewController
@property (nonatomic, strong) NSArray<NSArray<CodaShelfRow *> *> *sections;
@end

@implementation CodaShelfListVC

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        self.title = @"插件收纳";
        self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
    // 顶部留白压到最小，别让列表从半屏才开始。
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, CGFLOAT_MIN)];
    self.tableView.sectionHeaderHeight = CGFLOAT_MIN;

    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(goBack)];
    self.navigationItem.leftBarButtonItem = back;
}

- (void)goBack {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
    [self.tableView reloadData];
}

- (void)rebuild {
    NSMutableArray *built = [NSMutableArray array];

    // 本包自带的三个功能也作为入口列出来（不带开关，点一下切换状态）。
    NSMutableArray *plugins = [NSMutableArray array];
    for (CodaShelfPluginMeta *meta in [CodaShelf sharedShelf].pluginMetas) {
        CodaShelfRow *row = [CodaShelfRow pluginRow:meta.key];
        row.title = CodaShelfVersionIsUnknown(meta.version)
        ? [NSString stringWithFormat:@"%@  %@", meta.name, meta.version]
        : [NSString stringWithFormat:@"%@  v%@", meta.name, meta.version];
        row.detail = meta.summary;
        row.enableKey = meta.enableKey;
        if (meta.browseOnly) {
            // 没有自己的设置页：点一下开作者仓库，别弹「没找到设置页」。
            row.pluginKey = nil;
            row.repoKey = meta.repo;
        }
        [plugins addObject:row];
    }
    if (plugins.count > 0) [built addObject:plugins];

    [built addObject:@[
        [CodaShelfRow linkRow:@"检测插件更新" detail:@"联网对比各插件仓库的最新版本，有新版可直接跳转下载页"],
    ]];

    self.sections = built;
    [self installFooterView];
}

- (void)installFooterView {
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 64)];
    footer.backgroundColor = UIColor.clearColor;

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 2;
    label.userInteractionEnabled = YES;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    label.textColor = UIColor.secondaryLabelColor;

    NSString *versionLine = [NSString stringWithFormat:@"插件收纳  v%@", CodaShelfSelfVersion()];
    NSString *repoLine = @"github.com/lanrenwanji/coda-plugins";
    NSMutableParagraphStyle *centered = [[NSMutableParagraphStyle alloc] init];
    centered.alignment = NSTextAlignmentCenter;
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:
        [NSString stringWithFormat:@"%@\n%@", versionLine, repoLine]];
    [text addAttribute:NSParagraphStyleAttributeName value:centered
                 range:NSMakeRange(0, text.length)];
    [text addAttribute:NSForegroundColorAttributeName value:UIColor.secondaryLabelColor
                 range:NSMakeRange(0, text.length)];
    [text addAttribute:NSForegroundColorAttributeName value:UIColor.systemBlueColor
                 range:[text.string rangeOfString:repoLine]];
    label.attributedText = text;
    label.frame = CGRectMake(0, 8, footer.bounds.size.width, 48);
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    [label addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openRepoPage)]];
    [footer addSubview:label];
    self.tableView.tableFooterView = footer;
}

- (void)openRepoPage {
    NSURL *url = [NSURL URLWithString:@"https://github.com/lanrenwanji/coda-plugins"];
    if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.sections[section].count; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CodaShelfRow *row = self.sections[indexPath.section][indexPath.row];
    static NSString *reuse = @"CodaShelfCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
        cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.detailTextLabel.numberOfLines = 2;
    }
    cell.textLabel.text = row.title;
    cell.detailTextLabel.text = row.detail;
    // 复用前先把颜色恢复，否则被关掉的插件行会把灰字带到别的行。
    cell.textLabel.textColor = UIColor.labelColor;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;

    if (row.prefKey.length > 0) {
        // 只显示状态，不放开关按钮；点一下整行切换。
        cell.accessoryType = CodaShelfBool(row.prefKey, YES)
            ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.accessoryView = nil;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (row.enableKey.length > 0) {
        // 开关直接对应插件自己读的「启用」键，不经过 xxxDisabled 的取反。
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = CodaShelfBool(row.enableKey, YES);
        toggle.onTintColor = UIColor.systemRedColor;
        objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, row.enableKey,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(enableToggleChanged:) forControlEvents:UIControlEventValueChanged];
        if (row.pluginKey.length > 0) {
            // 这个插件还有设置页：开关右边挂一个箭头，点行进去，开关本身照旧可点。
            UIImageView *chevron = [[UIImageView alloc] initWithImage:
                [UIImage systemImageNamed:@"chevron.right"]];
            chevron.tintColor = UIColor.tertiaryLabelColor;
            chevron.contentMode = UIViewContentModeScaleAspectFit;
            chevron.frame = CGRectMake(0, 9, 9, 14);
            toggle.frame = CGRectMake(22, 0, 51, 31);
            UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 73, 31)];
            [holder addSubview:chevron];
            [holder addSubview:toggle];
            cell.accessoryView = holder;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.textLabel.textColor = toggle.isOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
    } else if (row.pluginKey.length > 0) {
        NSString *disabledKey = CodaShelfPluginDisabledKey(row.pluginKey);
        if (disabledKey.length > 0) {
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.on = !CodaShelfPluginDisabled(row.pluginKey);
            toggle.onTintColor = UIColor.systemRedColor;
            objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, row.pluginKey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [toggle addTarget:self action:@selector(pluginToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.accessoryType = UITableViewCellAccessoryNone;
            BOOL disabled = !toggle.isOn;
            cell.textLabel.textColor = disabled ? UIColor.secondaryLabelColor : UIColor.labelColor;
            cell.detailTextLabel.text = disabled
                ? [row.detail stringByAppendingString:@"  （已关闭）"]
                : row.detail;
        } else {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    } else if (row.repoKey.length > 0) {
        // 只做展示的插件（比如动态封面）：箭头提示能点，点开跳作者仓库。
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}

- (void)enableToggleChanged:(UISwitch *)sender {
    NSString *key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if (![key isKindOfClass:NSString.class] || key.length == 0) return;
    CodaShelfSetBool(key, sender.isOn);

    // 只刷这一行，顺手把灰/黑的文字状态也跟着变。
    NSIndexPath *target = nil;
    for (NSInteger section = 0; section < (NSInteger)self.sections.count && !target; section++) {
        NSArray *rows = self.sections[section];
        for (NSInteger index = 0; index < (NSInteger)rows.count; index++) {
            CodaShelfRow *row = rows[index];
            if ([row.enableKey isEqualToString:key]) {
                target = [NSIndexPath indexPathForRow:index inSection:section];
                break;
            }
        }
    }
    if (target) {
        [self.tableView reloadRowsAtIndexPaths:@[target] withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (void)pluginToggleChanged:(UISwitch *)sender {
    NSString *pluginKey = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    NSString *disabledKey = CodaShelfPluginDisabledKey(pluginKey);
    if (disabledKey.length == 0) return;
    CodaShelfSetBool(disabledKey, !sender.isOn);

    if (!sender.isOn) {
        [self.tableView reloadData];
        [self presentAlertTitle:[NSString stringWithFormat:@"%@ 已关闭", pluginKey]
                         message:@"关闭后该插件立即停止工作：入口会提示已关闭，悬浮按钮与实时活动也会收起。重新打开即可恢复。"];
        return;
    }

    if ([pluginKey containsString:@"音效"]) {
        BOOL loaded = CodaShelfLoadAudioFX();
        [self.tableView reloadData];
        [self presentAlertTitle:loaded ? @"音效增强已开启" : @"音效增强加载失败"
                         message:loaded
            ? @"EQ 节点已接入音频引擎，FX 悬浮球已出现。已知副作用：开启后锁屏可能暂停播放，介意就关掉并重启 App。"
            : @"包里没找到 CodaAudioFX.dylib，检查安装是否完整。"];
        return;
    }
    [self.tableView reloadData];
}

- (void)toggleChanged:(UISwitch *)sender {
    id key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if (![key isKindOfClass:NSString.class] || [key length] == 0) return;
    CodaShelfSetBool(key, sender.isOn);
    if ([key isEqualToString:@"AutoplayEnabled"]) {
        [self presentAlertTitle:@"已保存" message:@"上车自动播放的开关在 App 重启后生效。"];
    }
}

#pragma mark 检测更新

- (NSArray<NSNumber *> *)versionParts:(NSString *)text {
    NSString *clean = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length > 0 && ([clean hasPrefix:@"v"] || [clean hasPrefix:@"V"])) {
        clean = [clean substringFromIndex:1];
    }
    NSMutableArray<NSNumber *> *parts = [NSMutableArray array];
    for (NSString *piece in [clean componentsSeparatedByString:@"."]) {
        [parts addObject:@(piece.integerValue)];
    }
    return parts;
}

- (BOOL)isVersion:(NSString *)candidate newerThan:(NSString *)baseline {
    NSArray<NSNumber *> *a = [self versionParts:candidate];
    NSArray<NSNumber *> *b = [self versionParts:baseline];
    NSUInteger count = MAX(a.count, b.count);
    for (NSUInteger index = 0; index < count; index++) {
        NSInteger left = index < a.count ? a[index].integerValue : 0;
        NSInteger right = index < b.count ? b[index].integerValue : 0;
        if (left != right) return left > right;
    }
    return NO;
}

- (void)checkUpdates {
    if (self.presentedViewController) return;

    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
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

    // Coda 本体也放进列表：拿 App 自己的版本号去比官方仓库的最新 release。
    NSString *codaVersion = [[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] description];
    if (codaVersion.length == 0) codaVersion = @"0.1.6";
    [targets insertObject:@{@"name": @"Coda", @"version": codaVersion,
                            @"repo": @"Wow-CaiCai/Coda"} atIndex:0];

    // 先把页面立起来，每行带转圈；结果回来一行就填一行，不让人对着空屏等。
    NSMutableArray<CodaShelfUpdateItem *> *items = [NSMutableArray array];
    for (NSDictionary *target in targets) {
        CodaShelfUpdateItem *item = [CodaShelfUpdateItem new];
        item.name = target[@"name"];
        item.current = target[@"version"];
        item.repo = target[@"repo"];
        item.loading = YES;
        [items addObject:item];
    }

    CodaShelfUpdateVC *page = [CodaShelfUpdateVC new];
    page.items = items;
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:page];
    [self presentViewController:wrapper animated:YES completion:nil];

    __weak CodaShelfUpdateVC *weakPage = page;
    for (NSInteger index = 0; index < (NSInteger)targets.count; index++) {
        NSString *repo = targets[index][@"repo"];
        [self fetchLatestVersionForRepo:repo completion:^(NSString *latest) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakPage applyLatest:latest atIndex:index];
            });
        }];
    }
}

- (NSURLSession *)updateSession {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForRequest = 20;
        config.timeoutIntervalForResource = 30;
        config.HTTPMaximumConnectionsPerHost = 3;
        config.waitsForConnectivity = YES;
        config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        session = [NSURLSession sessionWithConfiguration:config];
    });
    return session;
}

/// 从 "/releases/tag/v1.29" 这类尾巴里取出 tag，遇到分隔符就停。
static NSString *CodaShelfTagFromTail(NSString *tail) {
    if (tail.length == 0) return nil;
    NSCharacterSet *stops = [NSCharacterSet characterSetWithCharactersInString:@"/?\"'<> \n\r"];
    NSRange stop = [tail rangeOfCharacterFromSet:stops];
    NSString *tag = stop.location == NSNotFound ? tail : [tail substringToIndex:stop.location];
    if (tag.length == 0) return nil;
    return tag;
}

/// tag 得像个版本号：至少带一个数字。
/// 上游有人把 tag 命名成「CodaDynamicCover」这种纯字母，直接拿去显示就会变成
/// 「最新 vCodaDynamicCover」，所以这种 tag 一律不认，退回去读 release 标题。
static BOOL CodaShelfLooksLikeVersion(NSString *text) {
    if (text.length == 0) return NO;
    return [text rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound;
}

/// 从「CodaDynamicCover v1.0.1」这种标题里抽出 1.0.1。
static NSString *CodaShelfVersionInText(NSString *text) {
    if (text.length == 0) return nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"\\d+(\\.\\d+)+"
                                                                          options:0
                                                                            error:NULL];
    NSTextCheckingResult *match = [regex firstMatchInString:text
                                                   options:0
                                                     range:NSMakeRange(0, text.length)];
    if (!match) return nil;
    return [text substringWithRange:match.range];
}

/// 先在网页端拿：`github.com/<repo>/releases/latest` 会 302 到 `/releases/tag/vX.Y`，
/// 读最终 URL 就是最新版本号，不占 API 配额。失败再退到 api.github.com。
- (void)fetchLatestVersionForRepo:(NSString *)repo completion:(void (^)(NSString *latest))completion {
    if (repo.length == 0) {
        completion(nil);
        return;
    }
    NSString *page = [NSString stringWithFormat:@"https://github.com/%@/releases/latest", repo];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:page]];
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
     forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"text/html" forHTTPHeaderField:@"Accept"];
    request.timeoutInterval = 20;

    __weak typeof(self) weakSelf = self;
    [[self updateSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, __unused NSError *error) {
        NSString *tag = nil;
        NSString *path = response.URL.path ?: @"";
        NSRange marker = [path rangeOfString:@"/releases/tag/"];
        if (marker.location != NSNotFound) {
            tag = CodaShelfTagFromTail([path substringFromIndex:NSMaxRange(marker)]);
        }
        if (tag.length == 0 && data.length > 0) {
            NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSRange inHTML = [html rangeOfString:@"/releases/tag/"];
            if (inHTML.location != NSNotFound) {
                tag = CodaShelfTagFromTail([html substringFromIndex:NSMaxRange(inHTML)]);
            }
        }
        if (CodaShelfLooksLikeVersion(tag)) {
            completion(tag);
            return;
        }
        [weakSelf fetchLatestViaAPIForRepo:repo completion:completion];
    }].resume;
}

- (void)fetchLatestViaAPIForRepo:(NSString *)repo completion:(void (^)(NSString *latest))completion {
    NSString *address = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", repo];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:address]];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"CodaPlugins" forHTTPHeaderField:@"User-Agent"];
    request.timeoutInterval = 20;

    [[self updateSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *tag = nil;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error == nil && status < 400 && data.length > 0) {
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if ([json isKindOfClass:NSDictionary.class]) {
                NSDictionary *payload = (NSDictionary *)json;
                id value = payload[@"tag_name"];
                if ([value isKindOfClass:NSString.class] && CodaShelfLooksLikeVersion(value)) {
                    tag = value;
                }
                if (tag.length == 0) {
                    // tag 是纯字母（比如 CodaDynamicCover），版本号其实在标题里：
                    // 「CodaDynamicCover v1.0.1」。
                    id title = payload[@"name"];
                    if ([title isKindOfClass:NSString.class]) tag = CodaShelfVersionInText(title);
                }
            }
        }
        completion(tag);
    }].resume;
}

- (void)presentAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)installTextBackOn:(UIViewController *)controller {
    if (!controller) return;
    __weak UIViewController *weakController = controller;
    controller.navigationItem.hidesBackButton = YES;
    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                            style:UIBarButtonItemStylePlain
                                                           target:nil
                                                           action:nil];
    back.primaryAction = [UIAction actionWithHandler:^(__unused UIAction *action) {
        UIViewController *strongController = weakController;
        UINavigationController *nav = strongController.navigationController;
        if (nav && nav.viewControllers.count > 1) {
            [nav popViewControllerAnimated:YES];
        } else {
            [strongController dismissViewControllerAnimated:YES completion:nil];
        }
    }];
    controller.navigationItem.leftBarButtonItem = back;
}

- (void)pushController:(UIViewController *)controller {
    [self installTextBackOn:controller];
    if (self.navigationController) {
        [self.navigationController pushViewController:controller animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:controller];
    [self presentViewController:wrapper animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    CodaShelfRow *row = self.sections[indexPath.section][indexPath.row];

    if (row.prefKey.length > 0) {
        BOOL on = CodaShelfBool(row.prefKey, YES);
        CodaShelfSetBool(row.prefKey, !on);
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        if ([row.prefKey isEqualToString:@"AutoplayEnabled"]) {
            [self presentAlertTitle:@"已保存" message:@"上车自动播放的开关在 App 重启后生效。"];
        }
        return;
    }

    if (row.repoKey.length > 0) {
        NSString *address = [NSString stringWithFormat:@"https://github.com/%@", row.repoKey];
        NSURL *url = [NSURL URLWithString:address];
        if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        return;
    }

    if ([row.title isEqualToString:@"检测插件更新"]) {
        [self checkUpdates];
        return;
    }

    if ([row.title isEqualToString:@"快捷指令"]) {
        [self presentAlertTitle:@"快捷指令"
                         message:@"已注册三个动作：\n· Coda 播放\n· Coda 暂停\n· Coda 播放/暂停\n\n在快捷指令 App 里搜索「Coda」即可添加。"];
        return;
    }

    if ([row.title isEqualToString:@"关于插件收纳"]) {
        [self presentAlertTitle:@"Coda 插件收纳"
                         message:[NSString stringWithFormat:@"版本 %@\ngithub.com/lanrenwanji/coda-plugins", CodaShelfSelfVersion()]];
        return;
    }

    if (row.pluginKey.length > 0) {
        if (CodaShelfPluginDisabled(row.pluginKey)) {
            [self presentAlertTitle:[NSString stringWithFormat:@"%@ 已关闭", row.pluginKey]
                             message:@"先在插件收纳列表里把它的开关打开，再进设置页。"];
            return;
        }
        UIViewController *controller = [[CodaShelf sharedShelf] settingsControllerForPlugin:row.pluginKey];
        if (controller) {
            controller.title = row.title;
            [self pushController:controller];
            return;
        }
        [self presentAlertTitle:row.title message:@"没找到这个插件的设置页，可能是插件版本不匹配。"];
    }
}

@end

#pragma mark - 插件收纳本体实现

@implementation CodaShelf

+ (instancetype)sharedShelf {
    static CodaShelf *shelf;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shelf = [CodaShelf new];
    });
    return shelf;
}

- (NSArray<NSString *> *)installedPlugins {
    NSMutableArray<NSString *> *plugins = [NSMutableArray array];
    if (CodaShelfClassWithSuffix(@"CodaPluginSettingsViewController")) [plugins addObject:@"CodaTweak"];
    if (CodaShelfClassWithSuffix(@"LRCPluginSettingsVC")) [plugins addObject:@"歌词增强"];
    return plugins;
}

#pragma mark - 插件版本一律从它自己的二进制里读

/// 包里各 dylib 的实际位置：优先 Frameworks/，其次 app 根（歌词增强按上游口径放在根目录）。
static NSData *CodaShelfBinaryData(NSString *fileName) {
    if (fileName.length == 0) return nil;
    NSString *bundle = [NSBundle mainBundle].bundlePath;
    NSString *path = [[bundle stringByAppendingPathComponent:@"Frameworks"] stringByAppendingPathComponent:fileName];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        path = [bundle stringByAppendingPathComponent:fileName];
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;
    return [NSData dataWithContentsOfFile:path];
}

/// 取 token 之后紧跟的「数字.数字[.数字]」。CodaTweak 的二进制里就是 "CodaTweak v1.29"。
static NSString *CodaShelfVersionAfterToken(NSData *data, NSString *token) {
    if (data.length == 0 || token.length == 0) return nil;
    NSRange range = [data rangeOfData:[token dataUsingEncoding:NSUTF8StringEncoding]
                               options:0 range:NSMakeRange(0, data.length)];
    if (range.location == NSNotFound) return nil;
    const uint8_t *bytes = data.bytes;
    NSUInteger n = data.length, i = range.location + range.length;
    NSMutableString *ver = [NSMutableString string];
    while (i < n) {
        uint8_t c = bytes[i];
        if ((c >= '0' && c <= '9') || c == '.') { [ver appendFormat:@"%c", c]; i++; } else break;
    }
    return ver.length ? ver : nil;
}

/// 歌词增强把版本写死成 "v1.76"，没有 key，只能在二进制里挑最大的 v<数字>.<数字>。
static NSString *CodaShelfVVersion(NSData *data) {
    if (data.length == 0) return nil;
    const uint8_t *bytes = data.bytes;
    NSUInteger n = data.length, bestA = 0, bestB = 0;
    BOOL found = NO;
    for (NSUInteger i = 0; i + 4 < n; i++) {
        if (bytes[i] != 'v') continue;
        if (bytes[i + 1] < '0' || bytes[i + 1] > '9') continue;
        if (bytes[i + 2] != '.') continue;
        if (bytes[i + 3] < '0' || bytes[i + 3] > '9') continue;
        if (i > 0) {
            uint8_t prev = bytes[i - 1];
            if ((prev >= '0' && prev <= '9') || (prev >= 'a' && prev <= 'z') || (prev >= 'A' && prev <= 'Z')) continue;
        }
        NSUInteger a = 0, b = 0, j = i + 1;
        while (j < n && bytes[j] >= '0' && bytes[j] <= '9') { a = a * 10 + (bytes[j] - '0'); j++; }
        j++;
        while (j < n && bytes[j] >= '0' && bytes[j] <= '9') { b = b * 10 + (bytes[j] - '0'); j++; }
        if (j < n) {
            uint8_t nx = bytes[j];
            if ((nx >= '0' && nx <= '9') || nx == '.') continue;
        }
        if (!found || a > bestA || (a == bestA && b > bestB)) { bestA = a; bestB = b; found = YES; }
    }
    return found ? [NSString stringWithFormat:@"%lu.%lu", (unsigned long)bestA, (unsigned long)bestB] : nil;
}

/// 歌词增强在包里可能叫 CodaLyrics.dylib（新口径放根目录），也可能是旧的 CodaLyricsEnhance.dylib。
static NSString *CodaShelfLyricsVersion(void) {
    NSData *data = CodaShelfBinaryData(@"CodaLyrics.dylib");
    if (data.length == 0) data = CodaShelfBinaryData(@"CodaLyricsEnhance.dylib");
    return CodaShelfVVersion(data);
}

/// 读不到版本的插件统一按 v1.0 显示。
static NSString *CodaShelfVersionOrUnknown(NSString *version) {
    return version.length ? version : @"1.0";
}

static BOOL CodaShelfVersionIsUnknown(NSString *version) {
    // 「未安装」也不该加 v 前缀，标题直接写「动态封面  未安装」。
    return ![version isKindOfClass:NSString.class]
        || [version isEqualToString:@"未知"]
        || [version isEqualToString:@"未安装"];
}

/// 插件收纳自己的版本：优先读注入进包里的 dylib 二进制，读不到才用编译时常量。
static NSString *CodaShelfSelfVersion(void) {
    NSString *version = CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaPluginShelf.dylib"), @"CodaVer|Shelf|");
    if (version.length == 0) {
        NSLog(@"[CodaShelf] 未能读到自身版本 %@，回退 %@", CodaShelfVersionMark, CodaShelfVersion);
        version = CodaShelfVersion;
    }
    return version;
}
- (NSArray *)pluginMetas {
    NSMutableArray *list = [NSMutableArray array];

    CodaShelfPluginMeta *car = [CodaShelfPluginMeta new];
    car.key = @"车机播放";
    car.name = @"车机播放";
    car.version = CodaShelfVersionOrUnknown(CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaAutoPlay.dylib"), @"CodaVer|AutoPlay|"));
    car.repo = @"lanrenwanji/coda-plugins";
    car.summary = @"上车自动续播 + 播放/暂停/播放暂停三个快捷指令动作（源自 xxbcf/Coda）";
    [list addObject:car];

    CodaShelfPluginMeta *live = [CodaShelfPluginMeta new];
    live.key = @"灵动岛实时活动";
    live.name = @"灵动岛实时活动";
    live.version = CodaShelfVersionOrUnknown(CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaLiveActivity.dylib"), @"CodaVer|LiveActivity|"));
    live.repo = @"lanrenwanji/coda-plugins";
    live.summary = @"锁屏与灵动岛显示当前播放，点击回到 Coda（源自 xxbcf/Coda）";
    [list addObject:live];

    if (CodaShelfClassWithSuffix(@"CodaPluginSettingsViewController")) {
        CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
        meta.key = @"CodaTweak";
        meta.name = @"CodaTweak";
        meta.version = CodaShelfVersionOrUnknown(CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaTweak.dylib"), @"CodaTweak v"));
        meta.repo = CodaShelfRepoFromBinary(@"CodaTweak.dylib") ?: @"meizijiu-18/CodaTweak";
        meta.summary = @"网易云 / QQ / 酷狗 / 汽水 / 波点 多平台账号与播放增强";
        [list addObject:meta];
    }
    if (CodaShelfClassWithSuffix(@"LRCPluginSettingsVC")) {
        CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
        meta.key = @"歌词增强";
        meta.name = @"歌词增强";
        meta.version = CodaShelfVersionOrUnknown(CodaShelfLyricsVersion());
        meta.repo = CodaShelfRepoFromBinary(@"CodaLyricsEnhance.dylib") ?: @"GJY1026/coda-lyrics";
        meta.summary = @"锁屏与灵动岛歌词显示、样式自定义";
        [list addObject:meta];
    }
    if (CodaShelfDylibInstalled(@"CodaAudioFX.dylib")) {
        CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
        meta.key = @"音效增强";
        meta.name = @"音效增强";
        meta.version = CodaShelfVersionOrUnknown(CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaAudioFX.dylib"), @"CodaAudioFX v"));
        meta.repo = @"kang12138250-byte/CodaAudioFX";
        meta.summary = @"十段均衡、七组预设、低音增强与悬浮 FX 面板，实时处理音频";
        [list addObject:meta];
    }

    // 自动切歌：播放卡住超过 N 秒自动跳下一首（CodaAutoNext.dylib）。
    if (CodaShelfDylibInstalled(@"CodaAutoNext.dylib")) {
        CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
        meta.key = @"自动切歌";
        meta.name = @"自动切歌";
        meta.version = CodaShelfVersionOrUnknown(CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaAutoNext.dylib"), @"CodaVer|AutoNext|"));
        meta.repo = @"lanrenwanji/coda-plugins";
        meta.enableKey = @"AutoNextEnabled";
        meta.summary = @"播放卡住（缓冲、无声、进度不动）超过 10 秒就跳下一首，最多连跳 5 次";
        [list addObject:meta];
    }

    // 动态封面：收录进来（可发现 + 可检测），没装也列一行，点一下去作者仓库。
    // 它没有设置页，所以只挂仓库地址，不挂 pluginKey。
    {
        BOOL installed = CodaShelfDylibInstalled(@"CodaDynamicCover.dylib");
        CodaShelfPluginMeta *meta = [CodaShelfPluginMeta new];
        meta.key = @"动态封面";
        meta.name = @"动态封面";
        meta.version = installed
            ? CodaShelfVersionOrUnknown(CodaShelfVersionAfterToken(CodaShelfBinaryData(@"CodaDynamicCover.dylib"), @"CodaVer|DynamicCover|"))
            : @"未安装";
        meta.repo = @"kang12138250-byte/coda-dynamic-cover";
        meta.browseOnly = YES;
        meta.summary = installed
            ? @"锁屏播放网易云的动态封面，需要 iOS 26 以上（CodaDynamicCover.dylib 已装）"
            : @"锁屏播放网易云的动态封面，需要 iOS 26 以上（还没装，点一下去作者仓库）";
        [list addObject:meta];
    }
    return list;
}

- (UIViewController *)settingsControllerForPlugin:(NSString *)key {
    if ([key containsString:@"自动切歌"]) {
        return [CodaShelfAutoNextVC new];
    }
    if ([key containsString:@"音效增强"]) {
        return [CodaShelfAudioFXVC new];
    }
    if ([key containsString:@"车机播放"]) {
        return [CodaShelfCarPlayVC new];
    }
    if ([key containsString:@"灵动岛实时活动"]) {
        CodaShelfBuiltinVC *controller = [CodaShelfBuiltinVC new];
        controller.pluginName = @"灵动岛实时活动";
        controller.prefKey = @"LiveActivityEnabled";
        controller.explain = @"锁屏与灵动岛显示当前播放，点击回到 Coda。";
        return controller;
    }

    NSString *className = [key containsString:@"歌词"] ? @"LRCPluginSettingsVC" : @"CodaPluginSettingsViewController";
    Class cls = CodaShelfClassWithSuffix(className);
    if (!cls) {
        NSLog(@"[CodaShelf] 找不到类 %@", className);
        return nil;
    }
    @try {
        UIViewController *controller = [[cls alloc] init];
        if (!controller) return nil;
        [controller loadViewIfNeeded];
        if (!controller.view) return nil;
        return controller;
    } @catch (NSException *exception) {
        NSLog(@"[CodaShelf] 实例化 %@ 失败：%@", className, exception.reason);
        return nil;
    }
}

#pragma mark 第三方插件的入口按钮

/// CodaTweak 有个定时器会不停往导航栏补按钮，先把它加按钮的方法置空，
/// 页面上就不会再冒出来。
- (void)silenceTweakEntry {
    static BOOL silenced = NO;
    if (silenced) return;

    Class cls = CodaShelfClassWithSuffix(@"CodaTweakManager");
    if (!cls) return;

    IMP noop = imp_implementationWithBlock(^(__unused id target) {});
    IMP noopBar = imp_implementationWithBlock(^(__unused id target, __unused UIView *bar) {});
    BOOL patched = NO;
    for (NSString *name in @[@"addSettingsEntrySubviewButtonToNavBar:", @"refreshSettingsEntryButton", @"startSettingsEntryTimer"]) {
        SEL sel = NSSelectorFromString(name);
        Method method = class_getInstanceMethod(cls, sel);
        if (!method) continue;
        IMP replacement = [name hasSuffix:@":"] ? noopBar : noop;
        method_setImplementation(method, replacement);
        patched = YES;
    }
    if (!patched) return;
    silenced = YES;
    NSLog(@"[CodaShelf] 已停用 CodaTweak 自带入口按钮");
}

/// 第三方插件的入口在各自源码里是带固定 tag 的按钮：
///   歌词增强 = 0x2329（自绘 UIButton，直接挂在 UINavigationBar 上）
///   CodaTweak = 9001 / 9002 / 9003 / 9004（各版本「x插件」按钮）
/// 它们都有自己的守候定时器，发现按钮不在会立刻补一颗，所以不能删，只能就地隐藏，
/// 让它们以为按钮还在，就不会再补。
static BOOL CodaShelfIsForeignTag(NSInteger tag) {
    if (tag == 0x2329) return YES;
    if (tag >= 9001 && tag <= 9004) return YES;
    return NO;
}

static void CodaShelfCollectAllViews(UIView *view, NSMutableArray<UIView *> *result, NSInteger depth) {
    if (!view || depth > 14) return;
    [result addObject:view];
    for (UIView *subview in view.subviews) {
        CodaShelfCollectAllViews(subview, result, depth + 1);
    }
}

static void CodaShelfHideView(UIView *view) {
    if (!view) return;
    view.alpha = 0.0;
    view.userInteractionEnabled = NO;
}

/// 扫导航栏所在窗口里贴着导航栏那一带的入口，全部隐掉：
/// 第三方插件的按钮、它们的胶囊底、以及留下的空壳胶囊。
/// 绝不碰导航栏本身或它的祖先，避免把整条栏端掉。
- (void)stripForeignEntriesFromBar:(UINavigationBar *)bar {
    if (!bar) return;
    UIWindow *window = bar.window ?: CodaShelfKeyWindow();
    if (!window) return;

    CGFloat leftLimit = bar.bounds.size.width * 0.55;
    CGFloat bandTop = -30.0;
    CGFloat bandBottom = bar.bounds.size.height + 30.0;

    NSMutableArray<UIView *> *all = [NSMutableArray array];
    CodaShelfCollectAllViews(window, all, 0);

    NSUInteger hidden = 0;
    for (UIView *view in all) {
        if (CodaShelfIsOurs(view)) continue;
        if (view == bar || [bar isDescendantOfView:view]) continue; // 这是导航栏或它的祖先

        NSString *text = CodaShelfTitleOf(view);
        BOOL byTag = CodaShelfIsForeignTag(view.tag);
        BOOL byText = text.length > 0 &&
            ([text isEqualToString:@"歌词显示"] || [text isEqualToString:@"x插件"]);

        // 按 tag 的入口不论位置一律隐掉；按文字的只在导航栏那一带处理，避免误伤正文。
        if (!byTag) {
            if (!byText) continue;
            CGRect rectInBar = [bar convertRect:view.bounds fromView:view];
            if (rectInBar.size.width <= 0 || rectInBar.size.height <= 0) continue;
            CGFloat midY = CGRectGetMidY(rectInBar);
            if (midY < bandTop || midY > bandBottom) continue;
            if (CGRectGetMinX(rectInBar) >= leftLimit) continue;
        }

        UIView *pill = view.superview;
        BOOL pillOK = pill && pill != bar && !CodaShelfIsOurs(pill)
            && ![bar isDescendantOfView:pill] && CodaShelfLooksLikeCapsule(pill);

        UIView *slot = pillOK ? pill : view;
        CGRect slotRect = [bar convertRect:slot.bounds fromView:slot];
        CGFloat slotMidY = CGRectGetMidY(slotRect);
        if (!self.hasPillRect && slotRect.size.width > 0 &&
            slotMidY >= bandTop && slotMidY <= 44.0) {
            self.lastPillRectInBar = slotRect;
            self.hasPillRect = YES;
        }

        CodaShelfHideView(view);
        hidden++;
        if (pillOK) {
            CodaShelfHideView(pill);
            hidden++;
        }
    }

    // 最后再扫一遍空壳：左侧没有文字的胶囊也隐掉，避免留下白色空条。
    CGSize barSize = bar.bounds.size;
    for (UIView *view in all) {
        if (view == bar || [bar isDescendantOfView:view]) continue;
        if (CodaShelfIsOurs(view)) continue;
        if (!CodaShelfLooksLikeCapsule(view)) continue;
        CGRect rectInBar = [bar convertRect:view.bounds fromView:view];
        CGFloat midY = CGRectGetMidY(rectInBar);
        if (midY < bandTop || midY > barSize.height + 30.0) continue;
        if (CGRectGetMinX(rectInBar) >= leftLimit) continue;
        if (CodaShelfTextIn(view).length > 0) continue;
        CodaShelfHideView(view);
        hidden++;
    }

    if (hidden > 0) {
        NSLog(@"[CodaShelf] 隐掉 %lu 个第三方入口视图", (unsigned long)hidden);
    }
}

#pragma mark 入口按钮

- (UIVisualEffect *)glassEffect {
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (glassClass) {
        @try {
            id effect = [[glassClass alloc] init];
            if ([effect isKindOfClass:UIVisualEffect.class]) return (UIVisualEffect *)effect;
        } @catch (__unused NSException *exception) {
        }
    } @try {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

- (UIBarButtonItem *)makeEntryItem {
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithTitle:@"插件"
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(openShelfItem:)];
    item.tag = CodaShelfButtonTag;
    return item;
}

- (void)mountEntryOnBar:(UINavigationBar *)bar {
    UINavigationItem *top = bar.topItem;
    if (!top) return;
    if (!self.entryItem) self.entryItem = [self makeEntryItem];
    if (top.leftBarButtonItem == self.entryItem) return;
    // 交给系统画这颗胶囊：字号、内边距、玻璃底、基线全由系统按右侧「完成」同一套规则生成，
    // 不再自绘，尺寸天然一致。
    top.leftBarButtonItem = self.entryItem;
}

- (void)clearEntryOnBar:(UINavigationBar *)bar {
    UINavigationItem *top = bar.topItem;
    if (top && self.entryItem && top.leftBarButtonItem == self.entryItem) {
        top.leftBarButtonItem = nil;
    }
}

#pragma mark 音效增强：FX 悬浮球显隐

- (NSHashTable *)hiddenNativeViews {
    if (!_hiddenNativeViews) {
        _hiddenNativeViews = [NSHashTable weakObjectsHashTable];
    }
    return _hiddenNativeViews;
}

- (void)applyVisualPreferences {
    if (!self.preferencesLoaded) {
        self.fxButtonHidden = CodaShelfBool(@"CodaFXButtonHidden", NO);
        self.preferencesLoaded = YES;
    }
    if (self.fxButtonHidden || CodaShelfPluginDisabled(@"音效增强")) {

    UIWindow *window = CodaShelfKeyWindow();
    if (!window) return;
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    CodaShelfCollectAllViews(window, views, 0);
    BOOL hide = YES;
    for (UIView *view in views) {
        if (![NSStringFromClass(view.class) containsString:@"CodaFXFloatingButton"]) continue;
        if (view.hidden != hide) view.hidden = hide;
    }
    return;
    }

    // 开关重新打开后把悬浮球放出来。
    UIWindow *window = CodaShelfKeyWindow();
    if (!window) return;
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    CodaShelfCollectAllViews(window, views, 0);
    for (UIView *view in views) {
        if (![NSStringFromClass(view.class) containsString:@"CodaFXFloatingButton"]) continue;
        if (view.hidden) view.hidden = NO;
    }
}

- (void)attachFXButtonState {
    if (!self.fxButtonHidden) return;
    [self applyVisualPreferences];
}

#pragma mark 息屏播放守护

/// 息屏（App 进后台）那一刻，Coda 会自己 pause 一次，歌就停了。
/// 这里在「刚进后台的几秒内、且当时确实在放」这个窗口里把 pause 拦下来，
/// 同时保证 AVAudioSession 一直是 playback 且 active，锁屏后继续放。
static BOOL CodaShelfAppBackgrounded = NO;
static CFTimeInterval CodaShelfBackgroundedAt = 0;
static BOOL (*CodaShelfOriginalSetActive)(id, SEL, BOOL, NSError **) = NULL;
static BOOL (*CodaShelfOriginalSetCategory)(id, SEL, NSString *, NSString *, AVAudioSessionCategoryOptions, NSError **) = NULL;

static BOOL CodaShelfPlayingNow(void) {
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    NSNumber *rate = info[MPNowPlayingInfoPropertyPlaybackRate];
    if (rate) return rate.doubleValue > 0.01;
    NSNumber *duration = info[MPMediaItemPropertyPlaybackDuration];
    return duration.doubleValue > 0;
}

/// 锁屏暂停后，用 MediaRemote 给系统发一次 play，把歌接回来。
/// 这比在任意类上挂 pause 钩子安全得多，也是「熄屏守护」真正兜底的一步。
typedef BOOL (*CodaShelfMediaRemoteSend)(int, NSDictionary *);
static CodaShelfMediaRemoteSend CodaShelfSendCommand = NULL;

static void CodaShelfSendPlayCommand(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) CodaShelfSendCommand = (CodaShelfMediaRemoteSend)dlsym(handle, "MRMediaRemoteSendCommand");
        if (!CodaShelfSendCommand) NSLog(@"[CodaShelf] MediaRemote 不可用");
    });
    if (CodaShelfSendCommand) CodaShelfSendCommand(0, nil);
}

static BOOL CodaShelfShouldHoldPause(void) {
    if (!CodaShelfAppBackgrounded) return NO;
    if (CACurrentMediaTime() - CodaShelfBackgroundedAt > 6.0) return NO;
    return YES;
}

#pragma mark 音效 EQ 摘链

/// CodaAudioFX 会把 AVAudioUnitEQ 节点串进播放引擎（播放节点 → EQ → 输出）。
/// iOS 锁屏会回收音频资源，带效果节点的图重建失败，引擎直接停掉，表现就是「息屏暂停」。
/// 所以进后台那一刻把 EQ 从链路里摘掉、让播放节点直连 EQ 原来的下游，回前台再装回去。
static NSHashTable *CodaShelfAudioEngines = nil;
static NSMutableArray<NSMutableDictionary *> *CodaShelfEQLinks = nil;
static IMP CodaShelfOriginalEngineInit = NULL;
static IMP CodaShelfOriginalEngineStart = NULL;

static BOOL CodaShelfNodeIsEQ(AVAudioNode *node) {
    Class eqClass = NSClassFromString(@"AVAudioUnitEQ");
    return eqClass && [node isKindOfClass:eqClass];
}

static void CodaShelfRememberEngine(AVAudioEngine *engine) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CodaShelfAudioEngines = [NSHashTable weakObjectsHashTable];
        CodaShelfEQLinks = [NSMutableArray array];
    });
    @synchronized (CodaShelfAudioEngines) {
        if (![CodaShelfAudioEngines containsObject:engine]) [CodaShelfAudioEngines addObject:engine];
    }
}

static void CodaShelfBypassEQInEngine(AVAudioEngine *engine, BOOL bypass) {
    if (!engine || ![engine respondsToSelector:@selector(attachedNodes)]) return;
    if (![engine respondsToSelector:@selector(inputConnectionPointForNode:inputBus:)]) return;
    if (![engine respondsToSelector:@selector(outputConnectionPointsForNode:outputBus:)]) return;

    if (!bypass) {
        // 回前台：把摘掉的链路原样接回去
        @synchronized (CodaShelfAudioEngines) {
            for (NSMutableDictionary *link in [CodaShelfEQLinks copy]) {
                if (link[@"engine"] != engine) continue;
                AVAudioNode *eq = link[@"eq"];
                AVAudioNode *src = link[@"src"];
                AVAudioNodeBus srcBus = [link[@"srcBus"] unsignedIntegerValue];
                NSArray *dsts = link[@"dsts"];
                AVAudioNodeBus eqDstBus = [link[@"eqDstBus"] unsignedIntegerValue];
                if (engine.isRunning) continue;  // 播放中重连音频图会让引擎停转/无声，留待暂停后恢复
                @try {
                    [engine disconnectNodeOutput:src bus:srcBus];
                    [engine connect:src to:eq fromBus:srcBus toBus:0 format:nil];
                    for (AVAudioConnectionPoint *p in dsts) {
                        [engine connect:eq to:p.node fromBus:0 toBus:p.bus format:nil];
                    }
                } @catch (NSException *e) {
                    NSLog(@"[CodaShelf] 恢复 EQ 失败：%@ %u", e, (unsigned)eqDstBus);
                }
                [CodaShelfEQLinks removeObject:link];
            }
        }
        return;
    }

    for (AVAudioNode *node in engine.attachedNodes) {
        if (!CodaShelfNodeIsEQ(node)) continue;
        AVAudioConnectionPoint *in = [engine inputConnectionPointForNode:node inputBus:0];
        if (!in || !in.node) continue;              // 已经摘过了
        NSArray<AVAudioConnectionPoint *> *outs = [engine outputConnectionPointsForNode:node outputBus:0];
        if (outs.count == 0) continue;

        @synchronized (CodaShelfAudioEngines) {
            BOOL recorded = NO;
            for (NSDictionary *l in CodaShelfEQLinks) {
                if (l[@"eq"] == node) { recorded = YES; break; }
            }
            if (!recorded) {
                [CodaShelfEQLinks addObject:[@{
                    @"engine": engine,
                    @"eq": node,
                    @"src": in.node,
                    @"srcBus": @(in.bus),
                    @"dsts": outs,
                    @"eqDstBus": @(outs.firstObject.bus)
                } mutableCopy]];
            }
        }

        @try {
            [engine disconnectNodeInput:node bus:0];
            [engine disconnectNodeOutput:node bus:0];
            for (AVAudioConnectionPoint *p in outs) {
                [engine connect:in.node to:p.node fromBus:in.bus toBus:p.bus format:nil];
            }
            NSLog(@"[CodaShelf] 锁屏前已把 EQ 从引擎链路摘掉（输入 bus %u，下游 %lu 路）",
                  (unsigned)in.bus, (unsigned long)outs.count);
        } @catch (NSException *e) {
            NSLog(@"[CodaShelf] 摘 EQ 失败：%@", e);
        }
    }
}

static void CodaShelfSetEQBypass(BOOL bypass) {
    @synchronized (CodaShelfAudioEngines) {
        if (!CodaShelfAudioEngines) return;
        for (AVAudioEngine *engine in CodaShelfAudioEngines.allObjects) {
            CodaShelfBypassEQInEngine(engine, bypass);
        }
    }
}

/// 回前台时如果还在播，先把 EQ 留在摘掉状态，等播放停了再装回去。
/// 直接在播放中重连节点会让引擎停一次，表现就是「切回 App 歌就暂停」。
static NSTimer *CodaShelfEQRestoreTimer = nil;
static NSInteger CodaShelfEQRestoreTicks = 0;

static void CodaShelfWatchEQRestore(void) {
    if (CodaShelfEQRestoreTimer) return;
    CodaShelfEQRestoreTicks = 0;
    CodaShelfEQRestoreTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        CodaShelfEQRestoreTicks++;
        BOOL stillPlaying = CodaShelfPlayingNow() || CodaShelfAnyEngineRunning();
        if (stillPlaying) return;  // 只要还在播就绝不重连 EQ 图（旧逻辑 60 秒后强制重连=回前台无声）
        [timer invalidate];
        CodaShelfEQRestoreTimer = nil;
        if (!CodaShelfAppBackgrounded) {
            CodaShelfSetEQBypass(NO);
            NSLog(@"[CodaShelf] 播放已停，把 EQ 装回链路");
        }
    }];
}

static id CodaShelfEngineInitHook(id self, SEL _cmd) {
    id engine = ((id (*)(id, SEL))CodaShelfOriginalEngineInit)(self, _cmd);
    if (engine) CodaShelfRememberEngine(engine);
    return engine;
}

static BOOL CodaShelfEngineStartHook(id self, SEL _cmd, NSError **error) {
    BOOL ok = ((BOOL (*)(id, SEL, NSError **))CodaShelfOriginalEngineStart)(self, _cmd, error);
    if (ok && CodaShelfAppBackgrounded) {
        // 后台把引擎重启了，FX 会重新插 EQ，这里再摘一次
        AVAudioEngine *engine = (AVAudioEngine *)self;
        dispatch_async(dispatch_get_main_queue(), ^{
            CodaShelfBypassEQInEngine(engine, YES);
        });
    }
    return ok;
}

static BOOL CodaShelfSetActiveHook(id self, SEL _cmd, BOOL active, NSError **error) {
    if (!active && CodaShelfShouldHoldPause() && CodaShelfBool(@"KeepPlayingWhenLocked", YES)) {
        NSLog(@"[CodaShelf] 息屏时拦下一次 setActive:NO");
        active = YES;
    }
    if (CodaShelfOriginalSetActive) return CodaShelfOriginalSetActive(self, _cmd, active, error);
    return YES;
}

static BOOL CodaShelfSetCategoryHook(id self, SEL _cmd, NSString *category, NSString *mode,
                                     AVAudioSessionCategoryOptions options, NSError **error) {
    NSString *fixed = category;
    if ([category isEqualToString:AVAudioSessionCategoryAmbient] ||
        [category isEqualToString:AVAudioSessionCategorySoloAmbient]) {
        fixed = AVAudioSessionCategoryPlayback;
        NSLog(@"[CodaShelf] 音频类别 %@ -> playback", category);
    }
    if (CodaShelfOriginalSetCategory) {
        return CodaShelfOriginalSetCategory(self, _cmd, fixed, mode, options, error);
    }
    return NO;
}

- (void)activatePlaybackSession {
    static AVAudioSession *session = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ session = AVAudioSession.sharedInstance; });
    // 不改类别：Coda 自己设的就是 playback，改类别会把「正在播放」的灵动岛和车载显示顶掉。
    // 这里只负责把会话重新激活，别让锁屏那一下把它停掉。
    if (session.category == nil) return;
    [session setActive:YES error:nil];
}

#pragma mark 底栏防闪（Safari 风格 + 歌词增强同时开启时）

static IMP CodaShelfOriginalApplySafariStyle = NULL;

static void CodaShelfApplySafariStyleHook(id self, SEL _cmd) {
    IMP imp = CodaShelfOriginalApplySafariStyle;
    if (!imp) return;
    if (!CodaShelfBool(@"SafariFlashGuard", YES)) {
        ((void (*)(id, SEL))imp)(self, _cmd);
        return;
    }
    // CodaTweak 每次重组 Safari 底栏都会走这里。歌词换行时迷你播放条重排，
    // 重组自带的那层隐式动画叠在重排上，看上去就是「闪一下」。
    // 把这一轮重组放进无动画事务里，外观不变但不再闪。
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [UIView performWithoutAnimation:^{
        ((void (*)(id, SEL))imp)(self, _cmd);
    }];
    [CATransaction commit];
}

- (void)installSafariFlashGuard {
    if (CodaShelfOriginalApplySafariStyle) return;
    SEL applySel = NSSelectorFromString(@"applySafariStyle");
    SEL maintainSel = NSSelectorFromString(@"maintainSafariBar");
    if (!applySel || !maintainSel) return;
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    Class target = Nil;
    Method targetMethod = NULL;
    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        Method apply = class_getInstanceMethod(cls, applySel);
        if (!apply) continue;
        if (!class_getInstanceMethod(cls, maintainSel)) continue;
        target = cls;
        targetMethod = apply;
        break;
    }
    free(classes);
    if (!target || !targetMethod) return;
    CodaShelfOriginalApplySafariStyle = method_getImplementation(targetMethod);
    method_setImplementation(targetMethod, (IMP)CodaShelfApplySafariStyleHook);
    NSLog(@"[CodaShelf] 底栏防闪已挂到 %@", NSStringFromClass(target));
}

- (void)installAudioGuard {
    if (self.audioGuardInstalled) return;
    self.audioGuardInstalled = YES;

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __weak typeof(self) weakSelf = self;
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
        CodaShelfAppBackgrounded = YES;
        CodaShelfBackgroundedAt = CACurrentMediaTime();
        CodaShelfSetEQBypass(YES);
        // 引擎可能在后台被重启，FX 会重新插 EQ，多补几次
        for (NSNumber *delay in @[@0.3, @1.0, @2.5, @5.0]) {
            NSTimeInterval seconds = delay.doubleValue;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (CodaShelfAppBackgrounded) CodaShelfSetEQBypass(YES);
            });
        }
        [weakSelf activatePlaybackSession];
        if (!CodaShelfBool(@"KeepPlayingWhenLocked", YES)) return;
        if (!CodaShelfPlayingNow()) return;
        // 锁屏后连补几次 play：Coda 真暂停了也能被拉回来，多试几次覆盖播控延迟。
        for (int attempt = 0; attempt < 4; attempt++) {
            NSTimeInterval when = 0.6 + attempt * 1.2;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(when * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (CodaShelfBool(@"KeepPlayingWhenLocked", YES)) CodaShelfSendPlayCommand();
            });
        }
    }];
    [center addObserverForName:UIApplicationWillEnterForegroundNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
        CodaShelfAppBackgrounded = NO;
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说
            CodaShelfWatchEQRestore();
        } else {
            CodaShelfSetEQBypass(NO);
        }
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
        CodaShelfAppBackgrounded = NO;
        [weakSelf activatePlaybackSession];
    }];
    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
        [weakSelf activatePlaybackSession];
    }];

    // Coda 有可能是直接给音频会话 setActive:NO 停掉的。
    Class sessionClass = NSClassFromString(@"AVAudioSession");
    Method setActive = class_getInstanceMethod(sessionClass, @selector(setActive:error:));
    if (setActive && !CodaShelfOriginalSetActive) {
        CodaShelfOriginalSetActive = (BOOL (*)(id, SEL, BOOL, NSError **))method_getImplementation(setActive);
        method_setImplementation(setActive, (IMP)CodaShelfSetActiveHook);
    }

    // CodaAudioFX 会把音频类别设成 ambient / soloAmbient，这两种类别一锁屏就静音，
    // 表现就是「息屏歌曲暂停」。这里只把它改回 playback，别的类别一概不动。
    Method setCategory = class_getInstanceMethod(sessionClass, @selector(setCategory:mode:options:error:));
    if (setCategory && !CodaShelfOriginalSetCategory) {
        CodaShelfOriginalSetCategory =
            (BOOL (*)(id, SEL, NSString *, NSString *, AVAudioSessionCategoryOptions, NSError **))
            method_getImplementation(setCategory);
        method_setImplementation(setCategory, (IMP)CodaShelfSetCategoryHook);
    }

    // 记录所有 AVAudioEngine 实例，锁屏时才能把 FX 插进去的 EQ 节点摘掉
    Class engineClass = NSClassFromString(@"AVAudioEngine");
    Method engineInit = class_getInstanceMethod(engineClass, @selector(init));
    if (engineInit && !CodaShelfOriginalEngineInit) {
        CodaShelfOriginalEngineInit = (IMP)method_getImplementation(engineInit);
        method_setImplementation(engineInit, (IMP)CodaShelfEngineInitHook);
    }
    Method engineStart = class_getInstanceMethod(engineClass, @selector(startAndReturnError:));
    if (engineStart && !CodaShelfOriginalEngineStart) {
        CodaShelfOriginalEngineStart = (IMP)method_getImplementation(engineStart);
        method_setImplementation(engineStart, (IMP)CodaShelfEngineStartHook);
    }

    NSLog(@"[CodaShelf] 息屏播放守护已安装");
}

#pragma mark 打开收纳

- (void)openShelfItem:(__unused UIBarButtonItem *)sender {
    UIWindow *window = CodaShelfKeyWindow();
    UIViewController *root = window.rootViewController;
    while (root.presentedViewController) root = root.presentedViewController;

    CodaShelfListVC *list = [CodaShelfListVC new];

    if ([root isKindOfClass:UINavigationController.class]) {
        [((UINavigationController *)root) pushViewController:list animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:list];
    [root presentViewController:wrapper animated:YES completion:nil];
}

#pragma mark 主循环

- (void)start {
    if (self.timer) return;
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(__unused NSTimer *note) {
        [weakSelf tick];
    }];
    self.timer = timer;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    [self installAudioGuard];
    // CodaTweak 可能比本插件晚加载，多补几次
    [self installSafariFlashGuard];
    for (NSNumber *delay in @[@1.5, @4.0, @8.0]) {
        NSTimeInterval seconds = delay.doubleValue;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf installSafariFlashGuard];
        });
    }
    NSLog(@"[CodaShelf] 已加载 v%@", CodaShelfSelfVersion());
}

- (void)tick {
    [self silenceTweakEntry];
    [self applyVisualPreferences];

    UINavigationBar *bar = CodaShelfFindSettingsBar();
    if (!bar) {
        return;
    }

    UIWindow *page = bar.window ?: CodaShelfKeyWindow();
    NSString *title = bar.topItem.title ?: @"";
    BOOL settings = [title containsString:@"设置"];
    if (!settings && page) {
        // 有些设置页是 SwiftUI 自绘标题，导航栏标题为空，用页面里的固定条目认页。
        static NSArray<NSString *> *markers;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            markers = @[@"账号管理", @"诊断日志", @"导入登录数据"];
        });
        settings = CodaShelfTreeHasText(page, markers, 0);
    }

    if (!settings) {
        [self clearEntryOnBar:bar];
        return;
    }

    // 每次量入口都重新来，避免沿用上一页的旧位置把按钮越推越低。
    self.hasPillRect = NO;
    self.lastPillRectInBar = CGRectZero;
    CodaShelfScrubNavigationItem(bar.topItem);
    [self stripForeignEntriesFromBar:bar];
    [self mountEntryOnBar:bar];
}

@end

__attribute__((constructor))
static void CodaShelfInitialize(void) {
    @autoreleasepool {
        CodaShelfInstallAddSubviewHook();
        CodaShelfInstallLeftItemHook();
        dispatch_async(dispatch_get_main_queue(), ^{
            [[CodaShelf sharedShelf] start];
        });
    }
}
