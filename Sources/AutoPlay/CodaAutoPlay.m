//
//  CodaAutoPlay.m
//  Coda 插件合集 · 上车自动播放
//
//  思路：Coda 本身已经在 Info.plist 里声明 UIBackgroundModes=audio，
//  播放页也会持续向 MPNowPlayingInfoCenter 写 now-playing 信息。
//  所以插件只需要做三件事：
//    1. 判断当前音频输出是不是车机（蓝牙 A2DP/HFP/LE、CarAudio、可选 USB）；
//    2. 在「冷启动 / 长时间回前台 / 音频路由新设备接入」时判断是否处于暂停；
//    3. 通过 MediaRemote 发送一次 play 命令，让 Coda 继续播上次那首。
//
//  这样不需要 App Intents：快捷指令自动化只要「连接车载蓝牙 → 打开 Coda」，
//  剩下的交给插件。冷启动时 PlayerService 会自己 restoreState() 恢复队列，
//  插件等 now-playing 元数据出现后再发 play，避免抢跑。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>

#pragma mark - 配置

static BOOL CodaBoolValue(id value, BOOL fallback) {
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)value lowercaseString];
        if ([s isEqualToString:@"1"] || [s isEqualToString:@"yes"] || [s isEqualToString:@"true"]) return YES;
        if ([s isEqualToString:@"0"] || [s isEqualToString:@"no"] || [s isEqualToString:@"false"]) return NO;
    }
    return fallback;
}

static double CodaDoubleValue(id value, double fallback) {
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value doubleValue];
    return fallback;
}

/// 读取 Documents/CodaPlugins.plist。Coda 打开了 UIFileSharingEnabled，
/// 可以直接在「文件」App 的「我的 iPhone › Coda」里放这个文件。
static NSDictionary *CodaPluginConfig(void) {
    // 每次都重新读：收纳页的插件开关要在运行期立刻生效，不能缓存。
    NSDictionary *loaded = nil;
    @try {
        NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        NSString *path = [documents stringByAppendingPathComponent:@"CodaPlugins.plist"];
        loaded = [NSDictionary dictionaryWithContentsOfFile:path];
    } @catch (__unused NSException *exception) {
        loaded = nil;
    }
    return [loaded isKindOfClass:NSDictionary.class] ? loaded : @{};
}

static BOOL CodaCarPlayDisabled(void) {
    return CodaBoolValue(CodaPluginConfig()[@"CarPlayDisabled"], NO);
}

static BOOL CodaAutoplayEnabled(void) {
    return CodaBoolValue(CodaPluginConfig()[@"AutoplayEnabled"], YES);
}

static BOOL CodaTreatUSBAudioAsCar(void) {
    return CodaBoolValue(CodaPluginConfig()[@"USBAudioAsCar"], NO);
}

static BOOL CodaBackgroundAfterPlay(void) {
    return CodaBoolValue(CodaPluginConfig()[@"BackgroundAfterPlay"], NO);
}

static NSTimeInterval CodaLaunchDelay(void) {
    return CodaDoubleValue(CodaPluginConfig()[@"LaunchDelay"], 1.2);
}

static NSTimeInterval CodaCooldown(void) {
    return CodaDoubleValue(CodaPluginConfig()[@"Cooldown"], 45.0);
}

static NSTimeInterval CodaLongBackground(void) {
    return CodaDoubleValue(CodaPluginConfig()[@"LongBackground"], 600.0);
}

#pragma mark - MediaRemote

typedef BOOL (*CodaMRMediaRemoteSendCommand)(int command, NSDictionary *options);

static const int CodaMRPlay = 0;

static CodaMRMediaRemoteSendCommand gSendCommand = NULL;

static void CodaSendMediaCommand(int command) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            gSendCommand = (CodaMRMediaRemoteSendCommand)dlsym(handle, "MRMediaRemoteSendCommand");
        }
        if (!gSendCommand) {
            NSLog(@"[CodaPlugins/AutoPlay] MediaRemote 不可用，自动播放将退化为无操作");
        }
    });
    if (gSendCommand) {
        gSendCommand(command, nil);
    }
}

#pragma mark - 车机 / 播放状态判断

static BOOL CodaHasCarAudioRoute(void) {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    for (AVAudioSessionPortDescription *port in session.currentRoute.outputs) {
        NSString *type = port.portType;
        if ([type isEqualToString:AVAudioSessionPortCarAudio]) return YES;
        if ([type isEqualToString:AVAudioSessionPortBluetoothA2DP]) return YES;
        if ([type isEqualToString:AVAudioSessionPortBluetoothHFP]) return YES;
        if ([type isEqualToString:AVAudioSessionPortBluetoothLE]) return YES;
        if (CodaTreatUSBAudioAsCar() && [type isEqualToString:AVAudioSessionPortUSBAudio]) return YES;
    }
    return NO;
}

static BOOL CodaIsPlaying(void) {
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    NSNumber *rate = info[MPNowPlayingInfoPropertyPlaybackRate];
    return rate.doubleValue > 0.01;
}

static BOOL CodaHasNowPlayingItem(void) {
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    id title = info[MPMediaItemPropertyTitle];
    return [title isKindOfClass:NSString.class] && [(NSString *)title length] > 0;
}

#pragma mark - 自动播放

static NSTimeInterval gLastAttempt = 0;
static BOOL gDidLaunch = NO;
static NSDate *gEnteredBackgroundAt = nil;

/// 把 App 送回后台，让「打开 Coda」看起来只是闪一下。
/// 走的是 UIApplication 的私有 suspend，默认关闭（BackgroundAfterPlay=false）。
static void CodaSuspendApp(void) {
    UIApplication *app = UIApplication.sharedApplication;
    SEL selector = NSSelectorFromString(@"suspend");
    if (![app respondsToSelector:selector]) return;
    IMP implementation = [app methodForSelector:selector];
    if (!implementation) return;
    ((void (*)(id, SEL))implementation)(app, selector);
}

static void CodaAttemptAutoplay(NSString *reason, NSTimeInterval delay) {
    if (CodaCarPlayDisabled()) return;
    if (!CodaAutoplayEnabled()) return;
    if (!CodaHasCarAudioRoute()) return;
    if (CodaIsPlaying()) return;

    NSTimeInterval now = CACurrentMediaTime();
    if (now - gLastAttempt < CodaCooldown()) return;
    gLastAttempt = now;

    NSLog(@"[CodaPlugins/AutoPlay] 触发自动播放：%@", reason);

    // Coda 冷启动时先 restoreState()，now-playing 元数据会晚一点才出现。
    // 这里连发几次 play：没恢复好时命令是空转，恢复好后立刻生效。
    for (int attempt = 0; attempt < 6; attempt++) {
        NSTimeInterval when = delay + attempt * 0.6;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(when * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!CodaAutoplayEnabled()) return;
            if (!CodaHasCarAudioRoute()) return;
            if (CodaIsPlaying()) return;
            // 元数据还没出现说明播放器还没 restore 完，再等下一轮。
            if (!CodaHasNowPlayingItem()) return;
            CodaSendMediaCommand(CodaMRPlay);
        });
    }

    if (CodaBackgroundAfterPlay()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (CodaIsPlaying()) CodaSuspendApp();
        });
    }
}

#pragma mark - 生命周期

__attribute__((constructor))
static void CodaAutoPlayInitialize(void) {
    @autoreleasepool {
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;

        [center addObserverForName:UIApplicationDidFinishLaunchingNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) {
            gDidLaunch = YES;
            CodaAttemptAutoplay(@"冷启动", CodaLaunchDelay());
        }];

        [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) {
            gEnteredBackgroundAt = [NSDate date];
        }];

        [center addObserverForName:UIApplicationDidBecomeActiveNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) {
            BOOL longBackground = gEnteredBackgroundAt &&
                [[NSDate date] timeIntervalSinceDate:gEnteredBackgroundAt] >= CodaLongBackground();
            gEnteredBackgroundAt = nil;
            if (!gDidLaunch || longBackground) {
                CodaAttemptAutoplay(longBackground ? @"长时间回前台" : @"前台", 0.8);
            }
        }];

        [center addObserverForName:AVAudioSessionRouteChangeNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) {
            AVAudioSessionRouteChangeReason reason =
                (AVAudioSessionRouteChangeReason)[note.userInfo[AVAudioSessionRouteChangeReasonKey] integerValue];
            if (reason == AVAudioSessionRouteChangeReasonNewDeviceAvailable ||
                reason == AVAudioSessionRouteChangeReasonRouteConfigurationChange) {
                CodaAttemptAutoplay(@"音频路由变化", 0.8);
            }
        }];

        NSLog(@"[CodaPlugins/AutoPlay] 已加载");
    }
}
