//
//  CodaPluginHub.m
//  Coda 插件合集 · 插件中心
//
//  几个踩过的坑，写在这里免得再犯：
//    1. Coda 的设置页是 SwiftUI NavigationStack，宿主 _UIHostingController 的
//       navigationController 是 nil，必须直接在窗口层级里找 UINavigationBar；
//    2. CodaTweak / 歌词增强 的入口按钮外面还套了一层「胶囊」容器视图，
//       只把里面的 UIButton 拿掉，胶囊背景还在，所以必须连容器一起移除；
//    3. 我们的按钮不能塞进它们的容器里（坐标空间是容器的，位置会跑到标题下面），
//       要挂在导航栏的父视图上，并用导航栏坐标换算；
//    4. 点列表里的第三方插件，直接实例化它们自己的设置页类最稳
//       （歌词增强 LRCPluginSettingsVC、CodaTweak CodaPluginSettingsViewController），
//       sendActions 对用 gesture 的按钮无效。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const CodaHubConfigFile = @"CodaPlugins.plist";
static const NSInteger CodaHubButtonTag = 0x434F4448; // 'CODH'
static NSString *const CodaHubVersion = @"1.2";
static char CodaHubKeyAssociation;

#pragma mark - 配置

static NSString *CodaHubConfigPath(void) {
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (documents.length == 0) return nil;
    return [documents stringByAppendingPathComponent:CodaHubConfigFile];
}

static NSMutableDictionary *CodaHubConfig(void) {
    NSString *path = CodaHubConfigPath();
    NSDictionary *loaded = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    return [loaded isKindOfClass:NSDictionary.class] ? [loaded mutableCopy] : [NSMutableDictionary dictionary];
}

static BOOL CodaHubBool(NSString *key, BOOL fallback) {
    id value = CodaHubConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value boolValue];
    return fallback;
}

static void CodaHubSetBool(NSString *key, BOOL value) {
    NSString *path = CodaHubConfigPath();
    if (path.length == 0) return;
    NSMutableDictionary *config = CodaHubConfig();
    config[key] = @(value);
    [config writeToFile:path atomically:YES];
}

#pragma mark - 窗口层级

static UIWindow *CodaHubKeyWindow(void) {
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

static void CodaHubCollectNavBars(UIView *view, NSMutableArray<UINavigationBar *> *result, NSInteger depth) {
    if (!view || depth > 20) return;
    if ([view isKindOfClass:UINavigationBar.class] && !view.hidden) {
        [result addObject:(UINavigationBar *)view];
    }
    for (UIView *subview in view.subviews) {
        CodaHubCollectNavBars(subview, result, depth + 1);
    }
}

static UINavigationBar *CodaHubFindNavBar(void) {
    NSMutableArray<UINavigationBar *> *bars = [NSMutableArray array];
    CodaHubCollectNavBars(CodaHubKeyWindow(), bars, 0);
    UINavigationBar *any = nil;
    for (UINavigationBar *bar in bars) {
        if (bar.bounds.size.height < 20) continue;
        if (!any) any = bar;
        NSString *title = bar.topItem.title ?: @"";
        if ([title containsString:@"设置"]) return bar;
    }
    return any;
}

static void CodaHubCollectButtons(UIView *view, NSMutableArray<UIButton *> *result, NSInteger depth) {
    if (!view || depth > 20) return;
    if ([view isKindOfClass:UIButton.class]) {
        [result addObject:(UIButton *)view];
    }
    for (UIView *subview in view.subviews) {
        CodaHubCollectButtons(subview, result, depth + 1);
    }
}

static NSString *CodaHubButtonTitle(UIButton *button) {
    NSString *text = [button titleForState:UIControlStateNormal];
    if (text.length == 0) text = [button titleForState:UIControlStateSelected];
    if (text.length == 0) text = button.currentTitle;
    if (text.length == 0) text = button.titleLabel.text;
    return text ?: @"";
}

#pragma mark - 列表行

@interface CodaHubRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, strong) NSString *foreignKey;
+ (instancetype)switchRow:(NSString *)title detail:(NSString *)detail key:(NSString *)key;
+ (instancetype)linkRow:(NSString *)title detail:(NSString *)detail;
@end

@implementation CodaHubRow
+ (instancetype)switchRow:(NSString *)title detail:(NSString *)detail key:(NSString *)key {
    CodaHubRow *row = [CodaHubRow new];
    row.title = title;
    row.detail = detail;
    row.prefKey = key;
    return row;
}
+ (instancetype)linkRow:(NSString *)title detail:(NSString *)detail {
    CodaHubRow *row = [CodaHubRow new];
    row.title = title;
    row.detail = detail;
    return row;
}
@end

#pragma mark - 插件中心

@interface CodaPluginHub : NSObject
@property (nonatomic, strong) UIButton *entryButton;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIButton *> *foreignButtons;
@property (nonatomic, assign) BOOL lastWasSettings;
@property (nonatomic, assign) NSTimeInterval lastSettingsAt;
@property (nonatomic, assign) CGRect lastPillRectInBar;
@property (nonatomic, assign) BOOL hasPillRect;
+ (instancetype)sharedHub;
- (void)start;
- (NSArray<NSString *> *)foreignKeys;
- (UIViewController *)settingsControllerForForeign:(NSString *)key;
- (BOOL)fireForeignButton:(NSString *)key;
@end

#pragma mark - 插件列表

@interface CodaPluginHubListVC : UITableViewController
@property (nonatomic, strong) NSArray<NSArray<CodaHubRow *> *> *sections;
@end

@implementation CodaPluginHubListVC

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
        [CodaHubRow switchRow:@"上车自动播放"
                        detail:@"检测到车机音频输出后自动续播，重启 App 生效"
                           key:@"AutoplayEnabled"],
        [CodaHubRow switchRow:@"灵动岛实时活动"
                        detail:@"锁屏与灵动岛显示当前播放，点击回到 Coda"
                           key:@"LiveActivityEnabled"],
    ]];

    NSMutableArray *notes = [NSMutableArray array];
    CodaHubRow *shortcut = [CodaHubRow linkRow:@"快捷指令" detail:@"播放 / 暂停 / 播放暂停，可在快捷指令 App 里搜索 Coda 添加"];
    [notes addObject:shortcut];
    [built addObject:notes];

    NSArray<NSString *> *keys = [[CodaPluginHub sharedHub] foreignKeys];
    if (keys.count > 0) {
        NSMutableArray *third = [NSMutableArray array];
        for (NSString *key in keys) {
            CodaHubRow *row = [CodaHubRow linkRow:key detail:@"点按进入该插件自己的设置页"];
            row.foreignKey = key;
            [third addObject:row];
        }
        [built addObject:third];
    }

    CodaHubRow *about = [CodaHubRow linkRow:@"关于插件合集"
                                     detail:[NSString stringWithFormat:@"版本 %@", CodaHubVersion]];
    [built addObject:@[about]];

    self.sections = built;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.sections[section].count; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"插件合集";
    if (self.sections.count > 3 && section == 2) return @"第三方插件";
    return @"";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开关写入 Documents/CodaPlugins.plist，与插件本体共用同一份配置。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CodaHubRow *row = self.sections[indexPath.section][indexPath.row];
    static NSString *reuse = @"CodaHubCell";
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
        toggle.on = CodaHubBool(row.prefKey, YES);
        objc_setAssociatedObject(toggle, &CodaHubKeyAssociation, row.prefKey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (row.foreignKey.length > 0) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    id key = objc_getAssociatedObject(sender, &CodaHubKeyAssociation);
    if (![key isKindOfClass:NSString.class] || [key length] == 0) return;
    CodaHubSetBool(key, sender.isOn);
    if ([key isEqualToString:@"AutoplayEnabled"]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已保存"
                                                                       message:@"上车自动播放的开关在 App 重启后生效。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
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
    CodaHubRow *row = self.sections[indexPath.section][indexPath.row];
    if (row.prefKey.length > 0) return;

    if ([row.title isEqualToString:@"快捷指令"]) {
        [self presentAlertTitle:@"快捷指令"
                         message:@"已注册三个动作：\n· Coda 播放\n· Coda 暂停\n· Coda 播放/暂停\n\n在快捷指令 App 里搜索「Coda」即可添加。"];
        return;
    }

    if ([row.title isEqualToString:@"关于插件合集"]) {
        [self presentAlertTitle:@"Coda 插件合集"
                         message:[NSString stringWithFormat:@"版本 %@\ngithub.com/lanrenwanji/coda-plugins", CodaHubVersion]];
        return;
    }

    if (row.foreignKey.length > 0) {
        CodaPluginHub *hub = [CodaPluginHub sharedHub];
        UIViewController *controller = [hub settingsControllerForForeign:row.foreignKey];
        if (controller) {
            controller.title = row.title;
            [self pushController:controller];
            return;
        }
        if ([hub fireForeignButton:row.foreignKey]) return;
        [self presentAlertTitle:row.title message:@"没找到这个插件的设置页，可能是插件版本不匹配。"];
    }
}

@end

#pragma mark - 插件中心实现

@implementation CodaPluginHub

+ (instancetype)sharedHub {
    static CodaPluginHub *hub;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        hub = [CodaPluginHub new];
        hub.foreignButtons = [NSMutableDictionary dictionary];
    });
    return hub;
}

- (NSArray<NSString *> *)foreignKeys {
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *key in self.foreignButtons.allKeys) {
        if (self.foreignButtons[key]) [keys addObject:key];
    }
    [keys sortUsingSelector:@selector(localizedCompare:)];
    return keys;
}

- (UIViewController *)settingsControllerForForeign:(NSString *)key {
    NSString *className = [key containsString:@"歌词"] ? @"LRCPluginSettingsVC" : @"CodaPluginSettingsViewController";
    Class cls = NSClassFromString(className);
    if (!cls) {
        NSLog(@"[CodaPlugins/Hub] 找不到类 %@", className);
        return nil;
    }
    @try {
        UIViewController *controller = [[cls alloc] init];
        if (!controller) return nil;
        // 有些实现把界面放在 nib 里，view 为 nil 时提前加载一次，能崩就退回别的路径。
        [controller loadViewIfNeeded];
        if (!controller.view) return nil;
        return controller;
    } @catch (NSException *exception) {
        NSLog(@"[CodaPlugins/Hub] 实例化 %@ 失败：%@", className, exception.reason);
        return nil;
    }
}

- (BOOL)fireForeignButton:(NSString *)key {
    UIButton *button = self.foreignButtons[key];
    if (!button) return NO;
    @try {
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

- (void)start {
    if (self.timer) return;
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.4 repeats:YES block:^(__unused NSTimer *note) {
        [weakSelf tick];
    }];
    self.timer = timer;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    NSLog(@"[CodaPlugins/Hub] 已加载");
}

- (void)tick {
    UIWindow *window = CodaHubKeyWindow();
    if (!window) return;

    UINavigationBar *bar = CodaHubFindNavBar();
    NSString *currentTitle = bar ? (bar.topItem.title ?: @"") : @"";
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

    // 收集并移除第三方插件塞进来的入口：连外层胶囊容器一起移除，
    // 只 remove 按钮的话白色胶囊底还留在那里，截图里就是两个空壳。
    NSMutableArray<UIButton *> *all = [NSMutableArray array];
    CodaHubCollectButtons(window, all, 0);

    BOOL sawForeign = NO;
    CGRect pillRectInBar = CGRectMake(0, 0, 0, 0);
    BOOL hasPillRect = NO;

    for (UIButton *button in all) {
        if (button.tag == CodaHubButtonTag) continue;
        NSString *text = CodaHubButtonTitle(button);
        if (text.length == 0) continue;
        BOOL isPlugin = [text containsString:@"插件"];
        BOOL isLyrics = [text containsString:@"歌词"];
        if (!isPlugin && !isLyrics) continue;

        sawForeign = YES;
        self.foreignButtons[isLyrics ? @"歌词增强" : @"CodaTweak"] = button;

        UIView *pill = button.superview;
        BOOL pillLooksLikeCapsule = pill && pill != window &&
            pill.bounds.size.height <= 80 && pill.bounds.size.width <= 260;
        if (pillLooksLikeCapsule) {
            if (!hasPillRect && bar) {
                CGRect rect = [bar convertRect:pill.bounds fromView:pill];
                if (rect.size.width > 0) {
                    pillRectInBar = rect;
                    hasPillRect = YES;
                }
            }
            [pill removeFromSuperview];
        } else {
            [button removeFromSuperview];
        }
    }

    if (hasPillRect) {
        self.lastPillRectInBar = pillRectInBar;
        self.hasPillRect = YES;
    }

    BOOL settings = (bar != nil && [currentTitle containsString:@"设置"]) || sawForeign;
    if (!settings && currentTitle.length == 0 && self.lastWasSettings && now - self.lastSettingsAt < 6.0) {
        settings = YES;
    }
    if (currentTitle.length > 0 && ![currentTitle containsString:@"设置"] && !sawForeign) {
        settings = NO;
    }
    self.lastWasSettings = settings;
    if (settings) self.lastSettingsAt = now;

    if (!settings) {
        self.entryButton.hidden = YES;
        return;
    }

    [self mountEntryOnBar:bar];
}

/// 把我们的「插件」按钮放在导航栏父视图上，坐标按导航栏换算，
/// 位置对齐被移除的第一个胶囊。
- (void)mountEntryOnBar:(UINavigationBar *)bar {
    if (!bar) return;

    if (!self.entryButton) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = CodaHubButtonTag;
        [button setTitle:@"插件" forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.95];
        button.layer.borderWidth = 0.5;
        button.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.14].CGColor;
        button.layer.masksToBounds = YES;
        [button addTarget:self action:@selector(openPluginList:) forControlEvents:UIControlEventTouchUpInside];
        self.entryButton = button;
    }

    UIView *host = bar.superview ?: bar;
    UIButton *button = self.entryButton;
    button.hidden = NO;

    CGRect barFrame = [host convertRect:bar.bounds fromView:bar];

    CGRect frame;
    if (self.hasPillRect && self.lastPillRectInBar.size.height > 0) {
        CGRect pill = self.lastPillRectInBar;
        frame = CGRectMake(barFrame.origin.x + pill.origin.x,
                           barFrame.origin.y + pill.origin.y,
                           MAX(pill.size.width, 64),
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
    button.layer.cornerRadius = frame.size.height / 2.0;
    [host bringSubviewToFront:button];
}

- (void)openPluginList:(__unused UIButton *)sender {
    UIWindow *window = CodaHubKeyWindow();
    UIViewController *root = window.rootViewController;
    while (root.presentedViewController) root = root.presentedViewController;

    CodaPluginHubListVC *list = [CodaPluginHubListVC new];

    UINavigationController *nav = nil;
    if ([root isKindOfClass:UINavigationController.class]) {
        nav = (UINavigationController *)root;
    }
    if (nav) {
        [nav pushViewController:list animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:list];
    [root presentViewController:wrapper animated:YES completion:nil];
}

@end

__attribute__((constructor))
static void CodaPluginHubInitialize(void) {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[CodaPluginHub sharedHub] start];
        });
    }
}
