//
//  CodaPluginHub.m
//  Coda 插件合集 · 插件中心
//
//  作用：
//    1. 在 Coda「设置」页顶部左侧只放一个「插件」按钮；
//    2. 其它插件（CodaTweak、歌词增强）自己塞进导航栏的入口按钮会被隐藏，
//       统一收进插件列表里；
//    3. 插件列表里提供插件合集自己的开关（上车自动播放 / 灵动岛实时活动），
//       开关直接写 Documents/CodaPlugins.plist，和另外几个 dylib 读的是同一份配置。
//
//  为什么用定时器轮询而不是 hook：
//    那两个第三方插件都有各自的 installRetryTimer / settingsEntryTimer，
//    会反复重装自己的按钮。这里同样用轻量轮询（0.6s，只在设置页命中时干活），
//    它们重装一次我们就隐藏一次，比 hook 一堆私有方法稳。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const CodaHubConfigFile = @"CodaPlugins.plist";
static const NSInteger CodaHubButtonTag = 0x434F4448; // 'CODH'
static NSString *const CodaHubVersion = @"1.0";

#pragma mark - 配置读写（与 CodaAutoPlay / CodaLiveActivity 共用同一份 plist）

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

#pragma mark - 视图查找

static UIWindow *CodaHubKeyWindow(void) {
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.isKeyWindow) return window;
    }
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window.isKeyWindow) return window;
            }
        }
    }
    return UIApplication.sharedApplication.windows.firstObject;
}

static UIViewController *CodaHubTopViewController(void) {
    UIViewController *controller = CodaHubKeyWindow().rootViewController;
    while (controller.presentedViewController) {
        controller = controller.presentedViewController;
    }
    if ([controller isKindOfClass:UINavigationController.class]) {
        controller = ((UINavigationController *)controller).topViewController;
    }
    if ([controller isKindOfClass:UITabBarController.class]) {
        controller = ((UITabBarController *)controller).selectedViewController;
    }
    return controller;
}

static UINavigationBar *CodaHubNavigationBarOf(UIViewController *controller) {
    if (!controller) return nil;
    if ([controller isKindOfClass:UINavigationController.class]) {
        return ((UINavigationController *)controller).navigationBar;
    }
    if (controller.navigationController) return controller.navigationController.navigationBar;
    return nil;
}

#pragma mark - 插件行模型

@interface CodaHubRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, weak) UIButton *foreignButton;
@property (nonatomic, copy) NSString *fallbackClassName;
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

#pragma mark - 插件中心（入口按钮 + 隐藏第三方入口）

@interface CodaPluginHub : NSObject
@property (nonatomic, strong) UIButton *entryButton;
@property (nonatomic, strong) NSLayoutConstraint *leadingConstraint;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIButton *> *foreignEntries;
+ (instancetype)sharedHub;
- (NSArray<NSString *> *)foreignEntryNames;
- (void)start;
@end

#pragma mark - 插件列表

@interface CodaPluginHubListVC : UITableViewController
@property (nonatomic, strong) NSArray<NSArray<CodaHubRow *> *> *sections;
@end

@implementation CodaPluginHubListVC

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        self.title = @"插件";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    [self rebuildSections];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuildSections];
    [self.tableView reloadData];
}

- (void)rebuildSections {
    NSMutableArray *built = [NSMutableArray array];

    NSMutableArray *own = [NSMutableArray array];
    [own addObject:[CodaHubRow switchRow:@"上车自动播放"
                                  detail:@"检测到车机音频输出后自动续播，重启 App 生效"
                                     key:@"AutoplayEnabled"]];
    [own addObject:[CodaHubRow switchRow:@"灵动岛实时活动"
                                  detail:@"锁屏与灵动岛显示当前播放，点击回到 Coda"
                                     key:@"LiveActivityEnabled"]];
    CodaHubRow *intentRow = [CodaHubRow linkRow:@"快捷指令" detail:@"播放 / 暂停 / 播放暂停，可在快捷指令 App 中直接调用"];
    intentRow.showsDisclosure = NO;
    [own addObject:intentRow];
    [built addObject:own];

    NSMutableArray *thirdParty = [NSMutableArray array];
    for (NSString *name in [CodaPluginHub sharedHub].foreignEntryNames) {
        UIButton *button = [CodaPluginHub sharedHub].foreignEntries[name];
        CodaHubRow *row = [CodaHubRow linkRow:name detail:@"点按进入该插件的设置"];
        row.foreignButton = button;
        [thirdParty addObject:row];
    }
    if (thirdParty.count > 0) {
        [built addObject:thirdParty];
    }

    CodaHubRow *about = [CodaHubRow linkRow:@"关于插件合集"
                                     detail:[NSString stringWithFormat:@"版本 %@ · 上车自动播放 / 实时活动 / 快捷指令", CodaHubVersion]];
    about.showsDisclosure = NO;
    [built addObject:@[about]];

    self.sections = built;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"插件合集";
    if (section == 1 && self.sections.count > 2) return @"第三方插件";
    return @"";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开关写入 Coda 的 Documents/CodaPlugins.plist，与插件本体共用同一份配置。";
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
        objc_setAssociatedObject(toggle, @selector(key), row.prefKey, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (row.foreignButton || row.fallbackClassName.length > 0) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    NSString *key = objc_getAssociatedObject(sender, @selector(key));
    if (![key isKindOfClass:NSString.class] || key.length == 0) return;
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
                                                                       message:@"已注册三个动作：\n· Coda 播放\n· Coda 暂停\n· Coda 播放/暂停\n\n在快捷指令 App 里搜索「Coda」即可添加，配合「连接车载蓝牙」自动化实现上车自动播放。"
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

    if (row.foreignButton) {
        // 直接触发第三方插件自己按钮的 action，等价于点它原来的入口，
        // 不依赖它们的 VC 初始化方法，版本变化也不容易挂。
        [row.foreignButton sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }

    Class cls = row.fallbackClassName.length > 0 ? NSClassFromString(row.fallbackClassName) : Nil;
    if (cls) {
        @try {
            UIViewController *controller = [[cls alloc] init];
            if (controller) {
                controller.title = row.title;
                [self.navigationController pushViewController:controller animated:YES];
                return;
            }
        } @catch (__unused NSException *exception) {
        }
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
        hub.foreignEntries = [NSMutableDictionary dictionary];
    });
    return hub;
}

- (NSArray<NSString *> *)foreignEntryNames {
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *key in self.foreignEntries.allKeys) {
        if (self.foreignEntries[key]) [names addObject:key];
    }
    [names sortUsingSelector:@selector(localizedCompare:)];
    return names;
}

- (void)start {
    if (self.timer) return;
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.6 repeats:YES block:^(__unused NSTimer *note) {
        [weakSelf tick];
    }];
    self.timer = timer;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    NSLog(@"[CodaPlugins/Hub] 已加载");
}

- (void)tick {
    UIViewController *top = CodaHubTopViewController();
    if (!top) return;
    UINavigationBar *bar = CodaHubNavigationBarOf(top);
    if (!bar) return;

    NSString *title = bar.topItem.title ?: @"";
    BOOL onSettings = [title containsString:@"设置"];
    if (!onSettings) {
        self.entryButton.hidden = YES;
        return;
    }
    [self installEntryOnBar:bar];
    [self hideForeignEntriesInBar:bar];
}

- (void)installEntryOnBar:(UINavigationBar *)bar {
    if (!self.entryButton) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = CodaHubButtonTag;
        [button setTitle:@"插件" forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.92];
        button.layer.cornerRadius = 17;
        button.layer.borderWidth = 0.5;
        button.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.12].CGColor;
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [button addTarget:self action:@selector(openPluginList:) forControlEvents:UIControlEventTouchUpInside];
        self.entryButton = button;
    }

    UIButton *button = self.entryButton;
    if (button.superview != bar) {
        [button removeFromSuperview];
        [bar addSubview:button];
        self.leadingConstraint = [button.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:16];
        [NSLayoutConstraint activateConstraints:@[
            self.leadingConstraint,
            [button.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
            [button.heightAnchor constraintEqualToConstant:34],
            [button.widthAnchor constraintGreaterThanOrEqualToConstant:64],
        ]];
    } else {
        BOOL hasBack = bar.topItem.leftBarButtonItem != nil || bar.backItem != nil;
        self.leadingConstraint.constant = hasBack ? 60 : 16;
    }

    button.hidden = NO;
    [bar bringSubviewToFront:button];
}

- (void)collectButtonsIn:(UIView *)view into:(NSMutableArray<UIButton *> *)result depth:(NSInteger)depth {
    if (depth > 6 || !view) return;
    for (UIView *subview in view.subviews) {
        if (subview.tag == CodaHubButtonTag) continue;
        if ([subview isKindOfClass:UIButton.class]) {
            [result addObject:(UIButton *)subview];
        }
        [self collectButtonsIn:subview into:result depth:depth + 1];
    }
}

- (void)hideForeignEntriesInBar:(UINavigationBar *)bar {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    [self collectButtonsIn:bar into:buttons depth:0];
    if (buttons.count == 0 && bar.superview) {
        [self collectButtonsIn:bar.superview into:buttons depth:0];
    }

    for (UIButton *button in buttons) {
        if (button.tag == CodaHubButtonTag) continue;
        NSString *text = [button titleForState:UIControlStateNormal];
        if (text.length == 0) text = button.titleLabel.text;
        if (text.length == 0) continue;
        BOOL isPluginEntry = [text containsString:@"插件"];
        BOOL isLyricsEntry = [text containsString:@"歌词"];
        if (!isPluginEntry && !isLyricsEntry) continue;

        NSString *name = isLyricsEntry ? @"歌词增强" : @"CodaTweak";
        self.foreignEntries[name] = button;

        button.hidden = YES;
        button.alpha = 0;
        button.userInteractionEnabled = NO;

        UIView *container = button.superview;
        if (container && container != bar && [NSStringFromClass(container.class) containsString:@"BarHostView"]) {
            container.hidden = YES;
            container.alpha = 0;
        }
    }
}

- (void)openPluginList:(__unused UIButton *)sender {
    UIViewController *top = CodaHubTopViewController();
    CodaPluginHubListVC *list = [CodaPluginHubListVC new];
    UINavigationController *nav = top.navigationController;
    if (nav) {
        [nav pushViewController:list animated:YES];
        return;
    }
    UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:list];
    [top presentViewController:wrapper animated:YES completion:nil];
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
