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

static NSString *const CodaShelfConfigFile = @"CodaPlugins.plist";
static const NSInteger CodaShelfButtonTag = 0x53484631; // 'SHF1'
static NSString *const CodaShelfVersion = @"2.0";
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

static UINavigationBar *CodaShelfFindSettingsBar(void) {
    NSMutableArray<UINavigationBar *> *bars = [NSMutableArray array];
    CodaShelfCollectNavBars(CodaShelfKeyWindow(), bars, 0);
    UINavigationBar *fallback = nil;
    for (UINavigationBar *bar in bars) {
        if (bar.bounds.size.height < 20) continue;
        NSString *title = bar.topItem.title ?: @"";
        if ([title containsString:@"设置"]) return bar;
        if (!fallback) fallback = bar;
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

#pragma mark - 插件收纳本体声明

@interface CodaShelf : NSObject
@property (nonatomic, strong) UIButton *entryButton;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) CGRect lastPillRectInBar;
@property (nonatomic, assign) BOOL hasPillRect;
+ (instancetype)sharedShelf;
- (void)start;
- (NSArray<NSString *> *)installedPlugins;
- (UIViewController *)settingsControllerForPlugin:(NSString *)key;
@end

#pragma mark - 列表行

@interface CodaShelfRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, copy) NSString *pluginKey;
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

#pragma mark - 插件收纳列表

@interface CodaShelfListVC : UITableViewController
@property (nonatomic, strong) NSArray<NSArray<CodaShelfRow *> *> *sections;
@end

@implementation CodaShelfListVC

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) { self.title = @"插件"; }
    return self;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
    [self.tableView reloadData];
}

- (void)rebuild {
    NSMutableArray *built = [NSMutableArray array];

    [built addObject:@[
        [CodaShelfRow switchRow:@"上车自动播放"
                         detail:@"检测到车机音频输出后自动续播，重启 App 生效"
                            key:@"AutoplayEnabled"],
        [CodaShelfRow switchRow:@"灵动岛实时活动"
                         detail:@"锁屏与灵动岛显示当前播放，点击回到 Coda"
                            key:@"LiveActivityEnabled"],
        [CodaShelfRow switchRow:@"歌词增强"
                         detail:@"锁屏歌词与样式，点按进入它自己的设置页"
                            key:@"LyricsEnabled"],
    ]];

    NSMutableArray *notes = [NSMutableArray array];
    [notes addObject:[CodaShelfRow linkRow:@"快捷指令" detail:@"播放 / 暂停 / 播放暂停，可在快捷指令 App 里搜索 Coda 添加"]];
    [built addObject:notes];

    NSMutableArray *plugins = [NSMutableArray array];
    for (NSString *key in [CodaShelf sharedShelf].installedPlugins) {
        [plugins addObject:[CodaShelfRow pluginRow:key]];
    }
    if (plugins.count > 0) [built addObject:plugins];

    [built addObject:@[[CodaShelfRow linkRow:@"关于插件收纳"
                                      detail:[NSString stringWithFormat:@"版本 %@", CodaShelfVersion]]]];

    self.sections = built;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.sections[section].count; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"插件合集";
    if (self.sections.count >= 4 && section == 2) return @"第三方插件";
    return @"";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开关写入 Documents/CodaPlugins.plist，与插件本体共用同一份配置。";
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
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;

    if (row.prefKey.length > 0) {
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = CodaShelfBool(row.prefKey, YES);
        objc_setAssociatedObject(toggle, &CodaShelfKeyAssociation, row.prefKey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (row.pluginKey.length > 0) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    id key = objc_getAssociatedObject(sender, &CodaShelfKeyAssociation);
    if (![key isKindOfClass:NSString.class] || [key length] == 0) return;
    CodaShelfSetBool(key, sender.isOn);
    if ([key isEqualToString:@"AutoplayEnabled"]) {
        [self presentAlertTitle:@"已保存" message:@"上车自动播放的开关在 App 重启后生效。"];
    }
}

- (void)presentAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pushController:(UIViewController *)controller {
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
    if (row.prefKey.length > 0) return;

    if ([row.title isEqualToString:@"快捷指令"]) {
        [self presentAlertTitle:@"快捷指令"
                         message:@"已注册三个动作：\n· Coda 播放\n· Coda 暂停\n· Coda 播放/暂停\n\n在快捷指令 App 里搜索「Coda」即可添加。"];
        return;
    }

    if ([row.title isEqualToString:@"关于插件收纳"]) {
        [self presentAlertTitle:@"Coda 插件收纳"
                         message:[NSString stringWithFormat:@"版本 %@\ngithub.com/lanrenwanji/coda-plugins", CodaShelfVersion]];
        return;
    }

    if (row.pluginKey.length > 0) {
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

- (UIViewController *)settingsControllerForPlugin:(NSString *)key {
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

/// 扫整个窗口里、贴着导航栏那一带的胶囊，把第三方插件塞进来的入口连同容器一起删掉。
/// 有些插件不是把按钮加进导航栏，而是加在宿主控制器的视图上浮在标题旁边，
/// 所以这里从 window 扫，只按「竖向落在导航栏高度范围内 + 左侧」来限定范围。
- (void)stripForeignEntriesFromBar:(UINavigationBar *)bar {
    if (!bar) return;
    CGSize barSize = bar.bounds.size;
    CGFloat leftLimit = barSize.width * 0.55;
    CGFloat bandTop = -30.0;
    CGFloat bandBottom = barSize.height + 30.0;

    UIView *scope = CodaShelfKeyWindow() ?: (bar.superview ?: bar);
    NSMutableArray<UIView *> *capsules = [NSMutableArray array];
    CodaShelfCollectCapsules(scope, capsules, 0);

    NSMutableArray<UIView *> *victims = [NSMutableArray array];
    for (UIView *capsule in capsules) {
        if ([bar isDescendantOfView:capsule] && capsule != bar) continue;

        CGRect rectInBar = [bar convertRect:capsule.bounds fromView:capsule];
        if (rectInBar.size.width <= 0) continue;
        if (CGRectGetMinX(rectInBar) >= leftLimit) continue;
        CGFloat midY = CGRectGetMidY(rectInBar);
        if (midY < bandTop || midY > bandBottom) continue;

        NSString *text = CodaShelfTextIn(capsule);
        if ([text containsString:@"完成"] || [text containsString:@"取消"] ||
            [text containsString:@"返回"] || [text containsString:@"关闭"]) continue;
        if (text.length > 0 && ![text containsString:@"插件"] && ![text containsString:@"歌词"]) {
            continue; // 左上角其它正常按钮不动
        }

        if (text.length > 0 && !self.hasPillRect) {
            self.lastPillRectInBar = rectInBar;
            self.hasPillRect = YES;
        }
        [victims addObject:capsule];
    }

    // 有些插件把文字放在胶囊的兄弟视图里，容器本身是空的，单独再扫一遍文字。
    NSMutableArray<UIView *> *texts = [NSMutableArray array];
    CodaShelfCollectTextViews(scope, texts, 0);
    for (UIView *textView in texts) {
        if (CodaShelfIsOurs(textView)) continue;
        NSString *text = CodaShelfTitleOf(textView);
        if (text.length == 0) continue;
        if (![text containsString:@"插件"] && ![text containsString:@"歌词"]) continue;
        CGRect rectInBar = [bar convertRect:textView.bounds fromView:textView];
        if (CGRectGetMinX(rectInBar) >= leftLimit) continue;
        CGFloat midY = CGRectGetMidY(rectInBar);
        if (midY < bandTop || midY > bandBottom) continue;
        if (!self.hasPillRect) {
            self.lastPillRectInBar = rectInBar;
            self.hasPillRect = YES;
        }
        UIView *parent = textView.superview;
        [victims addObject:(parent ?: textView)];
    }

    for (UIView *victim in victims) {
        [victim removeFromSuperview];
    }
    if (victims.count > 0) {
        NSLog(@"[CodaShelf] 清掉 %lu 个插件入口", (unsigned long)victims.count);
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

- (UIButton *)makeEntryButton {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = CodaShelfButtonTag;
    [button setTitle:@"插件" forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    button.clipsToBounds = NO;

    UIVisualEffect *effect = [self glassEffect];
    if (effect) {
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        glass.userInteractionEnabled = NO;
        glass.tag = 0x53484632; // 'SHF2'
        glass.layer.cornerRadius = 17;
        glass.layer.masksToBounds = YES;
        [button insertSubview:glass atIndex:0];

        CAGradientLayer *sheen = [CAGradientLayer layer];
        sheen.colors = @[(id)[UIColor colorWithWhite:1.0 alpha:0.55].CGColor,
                         (id)[UIColor colorWithWhite:1.0 alpha:0.12].CGColor,
                         (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor];
        sheen.locations = @[@0.0, @0.45, @1.0];
        sheen.startPoint = CGPointMake(0.0, 0.0);
        sheen.endPoint = CGPointMake(0.6, 1.0);
        [glass.contentView.layer addSublayer:sheen];
        glass.contentView.tag = 0x53484633; // 'SHF3'
    } else {
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.86];
    }

    button.layer.borderWidth = 1.0;
    button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.85].CGColor;
    button.layer.cornerRadius = 17;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.14;
    button.layer.shadowRadius = 6.0;
    button.layer.shadowOffset = CGSizeMake(0, 2);

    [button addTarget:self action:@selector(openShelf:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)layoutGlassInButton:(UIButton *)button {
    for (UIView *subview in button.subviews) {
        if (subview.tag == 0x53484632) {
            subview.frame = button.bounds;
            subview.layer.cornerRadius = CGRectGetHeight(button.bounds) / 2.0;
        }
        for (CALayer *layer in subview.layer.sublayers) {
            if ([layer isKindOfClass:CAGradientLayer.class]) layer.frame = subview.bounds;
        }
        for (UIView *inner in subview.subviews) {
            if (inner.tag == 0x53484633) {
                for (CALayer *layer in inner.layer.sublayers) {
                    if ([layer isKindOfClass:CAGradientLayer.class]) layer.frame = inner.bounds;
                }
            }
        }
    }
}

- (void)mountEntryOnBar:(UINavigationBar *)bar {
    if (!bar) return;

    if (!self.entryButton) self.entryButton = [self makeEntryButton];

    UIView *host = bar.superview ?: bar;
    UIButton *button = self.entryButton;
    button.hidden = NO;

    CGRect barFrame = [host convertRect:bar.bounds fromView:bar];

    CGRect frame;
    if (self.hasPillRect && self.lastPillRectInBar.size.height > 0) {
        CGRect pill = self.lastPillRectInBar;
        frame = CGRectMake(barFrame.origin.x + pill.origin.x,
                           barFrame.origin.y + pill.origin.y,
                           MIN(MAX(pill.size.width, 72), 92),
                           pill.size.height);
    } else {
        frame = CGRectMake(barFrame.origin.x + 16,
                           barFrame.origin.y + 4,
                           84, 34);
    }

    if (button.superview != host) {
        [button removeFromSuperview];
        [host addSubview:button];
    }
    button.frame = frame;
    button.layer.cornerRadius = CGRectGetHeight(frame) / 2.0;
    [host bringSubviewToFront:button];
    [self layoutGlassInButton:button];
}

#pragma mark 打开收纳

- (void)openShelf:(__unused UIButton *)sender {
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
    NSLog(@"[CodaShelf] 已加载 v%@", CodaShelfVersion);
}

- (void)tick {
    UIWindow *window = CodaShelfKeyWindow();
    if (!window) return;

    [self silenceTweakEntry];

    UINavigationBar *bar = CodaShelfFindSettingsBar();
    NSString *title = bar ? (bar.topItem.title ?: @"") : @"";
    BOOL settings = (bar != nil && [title containsString:@"设置"]);

    if (!settings) {
        self.entryButton.hidden = YES;
        return;
    }

    [self stripForeignEntriesFromBar:bar];
    [self mountEntryOnBar:bar];
}

@end

__attribute__((constructor))
static void CodaShelfInitialize(void) {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[CodaShelf sharedShelf] start];
        });
    }
}
