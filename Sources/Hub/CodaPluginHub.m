//
//  CodaPluginHub.m
//  Coda 插件合集 · 插件中心
//
//  为什么这么写：
//    Coda 的设置页是 SwiftUI 的 NavigationStack，宿主是 _UIHostingController，
//    它的 navigationController 是 nil，所以不能从 VC 反查 navigationBar，
//    必须直接在窗口层级里找 UINavigationBar。
//    CodaTweak 与歌词增强会把各自的入口按钮塞进导航栏的 host view，
//    所以隐藏也要在整个窗口里扫，扫到就当是我们自己的按钮一样对待。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const CodaHubConfigFile = @"CodaPlugins.plist";
static const NSInteger CodaHubButtonTag = 0x434F4448; // 'CODH'
static NSString *const CodaHubVersion = @"1.1";
static char CodaHubKeyAssociation;

#pragma mark - 配置（与 AutoPlay / LiveActivity 共用 Documents/CodaPlugins.plist）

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

/// 在整棵视图树里收集 UINavigationBar。Coda 设置页是 SwiftUI NavigationStack，
/// 直接拿不到 navigationController，只能这样找。
static void CodaHubCollectNavBars(UIView *view, NSMutableArray<UINavigationBar *> *result, NSInteger depth) {
    if (!view || depth > 20) return;
    if ([view isKindOfClass:UINavigationBar.class] && !view.hidden) {
        [result addObject:(UINavigationBar *)view];
    }
    for (UIView *subview in view.subviews) {
        CodaHubCollectNavBars(subview, result, depth + 1);
    }
}

static UINavigationBar *CodaHubFindSettingsBar(void) {
    NSMutableArray<UINavigationBar *> *bars = [NSMutableArray array];
    CodaHubCollectNavBars(CodaHubKeyWindow(), bars, 0);

    UINavigationBar *fallback = nil;
    for (UINavigationBar *bar in bars) {
        if (bar.bounds.size.height < 20) continue;
        if (!fallback) fallback = bar;
        NSString *title = bar.topItem.title ?: @"";
        if ([title containsString:@"设置"]) return bar;
    }
    return fallback;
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
@property (nonatomic, assign) BOOL showsDisclosure;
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
    row.showsDisclosure = YES;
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
+ (instancetype)sharedHub;
- (void)start;
- (NSArray<NSString *> *)foreignKeys;
- (void)activateForeign:(NSString *)key from:(UIViewController *)presenter;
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

    NSDictionary *info = @{
        @"快捷指令": @"播放 / 暂停 / 播放暂停，可在快捷指令 App 里搜索 Coda 添加",
    };
    NSMutableArray *notes = [NSMutableArray array];
    for (NSString *title in info) {
        CodaHubRow *row = [CodaHubRow linkRow:title detail:info[title]];
        row.showsDisclosure = NO;
        [notes addObject:row];
    }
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
    about.showsDisclosure = NO;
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

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    CodaHubRow *row = self.sections[indexPath.section][indexPath.row];
    if (row.prefKey.length > 0) return;

    if ([row.title isEqualToString:@"快捷指令"]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"快捷指令"
                                                                       message:@"已注册三个动作：\n· Coda 播放\n· Coda 暂停\n· Coda 播放/暂停\n\n在快捷指令 App 里搜索「Coda」即可添加。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    if ([row.title isEqualToString:@"关于插件合集"]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Coda 插件合集"
                                                                       message:[NSString stringWithFormat:@"版本 %@\ngithub.com/lanrenwanji/coda-plugins", CodaHubVersion]
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    if (row.foreignKey.length > 0) {
        [[CodaPluginHub sharedHub] activateForeign:row.foreignKey from:self];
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

- (void)activateForeign:(NSString *)key from:(UIViewController *)presenter {
    UIButton *button = self.foreignButtons[key];
    if (!button) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:key
                                                                       message:@"这个插件的入口按钮当前不在界面上，先回到设置页再试一次。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [presenter presentViewController:alert animated:YES completion:nil];
        return;
    }
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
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

    UINavigationBar *bar = CodaHubFindSettingsBar();
    // 只认标题里带「设置」的导航栏，避免把别的页面当成设置页。
    UINavigationBar *settingsBar = nil;
    if (bar) {
        NSMutableArray<UINavigationBar *> *bars = [NSMutableArray array];
        CodaHubCollectNavBars(window, bars, 0);
        for (UINavigationBar *candidate in bars) {
            NSString *title = candidate.topItem.title ?: @"";
            if ([title containsString:@"设置"]) { settingsBar = candidate; break; }
        }
    }
    NSString *currentTitle = bar ? (bar.topItem.title ?: @"") : @"";
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

    // 先把第三方插件塞进来的入口按钮收起来，无论当前是不是设置页都收，
    // 免得它们在别的页面残留。
    NSMutableArray<UIButton *> *all = [NSMutableArray array];
    CodaHubCollectButtons(window, all, 0);
    BOOL sawForeign = NO;
    CGFloat mountX = -1;
    CGFloat mountY = 0;
    CGFloat mountW = 84;
    CGFloat mountH = 34;
    UIView *mountView = nil;

    for (UIButton *button in all) {
        if (button.tag == CodaHubButtonTag) continue;
        NSString *text = CodaHubButtonTitle(button);
        if (text.length == 0) continue;
        BOOL isPlugin = [text containsString:@"插件"];
        BOOL isLyrics = [text containsString:@"歌词"];
        if (!isPlugin && !isLyrics) continue;

        sawForeign = YES;
        self.foreignButtons[isLyrics ? @"歌词增强" : @"CodaTweak"] = button;

        // 记录左上方第一个入口按钮的位置，作为我们自己按钮的落点。
        UIView *container = button.superview;
        if (container && mountView == nil) {
            CGRect frame = [container convertRect:button.frame fromView:button.superview];
            mountView = container;
            mountX = frame.origin.x;
            mountY = frame.origin.y;
            mountW = MAX(frame.size.width, 64);
            mountH = frame.size.height > 0 ? frame.size.height : 34;
        }
        [button removeFromSuperview];
    }

    // 三个判据一起用：
    //   1. 有导航栏标题写着「设置」；
    //   2. 刚才扫到了第三方插件的入口按钮（它们只在设置页出现）；
    //   3. 上一轮判定是设置页，且这轮标题仍然是空的（页面切换时标题会变成别的）。
    BOOL settings = (settingsBar != nil) || sawForeign;
    if (!settings && currentTitle.length == 0 && self.lastWasSettings && now - self.lastSettingsAt < 6.0) {
        settings = YES;
    }
    if (currentTitle.length > 0 && ![currentTitle containsString:@"设置"] && !sawForeign) {
        settings = NO;
    }
    if (settings) {
        self.lastWasSettings = YES;
        self.lastSettingsAt = now;
    } else {
        self.lastWasSettings = NO;
    }

    if (!settings) {
        self.entryButton.hidden = YES;
        return;
    }
    // 挂载优先级：第三方按钮原来的宿主容器（位置最贴合原样式）> 设置页导航栏 > 窗口。
    UIView *host = mountView ?: ((settingsBar ?: bar) ? (UIView *)(settingsBar ?: bar) : window);
    UINavigationBar *hostBar = nil;
    if ([host isKindOfClass:UINavigationBar.class]) hostBar = (UINavigationBar *)host;
    [self installEntryInHost:host bar:hostBar preferredX:mountX preferredY:mountY width:mountW height:mountH];
}

- (void)installEntryInHost:(UIView *)host
                       bar:(UINavigationBar *)bar
              preferredX:(CGFloat)x
              preferredY:(CGFloat)y
                   width:(CGFloat)width
                  height:(CGFloat)height {
    if (!self.entryButton) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = CodaHubButtonTag;
        [button setTitle:@"插件" forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.95];
        button.layer.cornerRadius = 17;
        button.layer.borderWidth = 0.5;
        button.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.14].CGColor;
        [button addTarget:self action:@selector(openPluginList:) forControlEvents:UIControlEventTouchUpInside];
        self.entryButton = button;
    }

    UIButton *button = self.entryButton;
    button.hidden = NO;
    if (button.superview != host) {
        [button removeFromSuperview];
        [host addSubview:button];
    }

    CGRect frame;
    if (x >= 0 && button.superview == host) {
        frame = CGRectMake(x, y, MAX(width, 64), height);
    } else {
        CGFloat barHeight = bar ? bar.bounds.size.height : 44;
        frame = CGRectMake(16, (barHeight - 34) / 2.0, 64, 34);
        // 有返回按钮时往右让一点，别压住返回键。
        if (bar && (bar.topItem.leftBarButtonItem || bar.backItem)) {
            frame.origin.x = 56;
        }
    }
    button.frame = frame;
    button.layer.cornerRadius = frame.size.height / 2.0;
    [host bringSubviewToFront:button];
}

- (void)openPluginList:(__unused UIButton *)sender {
    // 找一个能 push 的导航控制器，找不到就模态呈现。
    UIViewController *presenter = nil;
    UINavigationController *nav = nil;
    UIWindow *window = CodaHubKeyWindow();
    UIViewController *root = window.rootViewController;
    while (root.presentedViewController) root = root.presentedViewController;
    if ([root isKindOfClass:UINavigationController.class]) {
        nav = (UINavigationController *)root;
        presenter = nav.topViewController;
    } else {
        presenter = root;
        while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    }

    CodaPluginHubListVC *list = [CodaPluginHubListVC new];
    if (nav) {
        [nav pushViewController:list animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:list];
    [presenter presentViewController:wrapper animated:YES completion:nil];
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
