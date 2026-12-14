//
//  CodaAutoNext.m
//  Coda 插件合集 · 自动切歌
//
//  两件事：
//    1. 列表里一首歌放完，自动跳下一首（Coda 自己偶尔不跳，尤其是手动选单曲，
//       或队列被插件源重建时）；
//    2. 某首歌加载太久（默认 10 秒）或者根本拿不到音源，自动跳过，不让它把整个列表卡死。
//
//  做法和 AutoPlay 一样，不去 hook Coda 的 Swift 内部：
//    - 每秒读一次 MPNowPlayingInfoCenter，拿到 歌名 / 时长 / 已播秒数 / 播放速率；
//    - 判定「放完了」或「卡住了」，就用 MediaRemote 发一次 NextTrack，等价于线控下一首，
//      Coda 会按它自己的队列往下走；
//    - 发完 2 秒仍没动，补发一次 Play，防止 Coda 停在暂停态。
//
//  开关和阈值都读 Documents/CodaPlugins.plist：
//    AutoNextEnabled        默认 YES
//    AutoNextStallSeconds   加载多久算卡死，默认 10
//    AutoNextMaxSkips       连续自动跳过几次后停手，默认 5
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <dlfcn.h>
#import <math.h>

// 插件自己的版本标识，收纳页按 "CodaVer|AutoNext|" 前缀从这里读，改了功能才动它。
static NSString *const CodaAutoNextVersionMark = @"CodaVer|AutoNext|1.0";

#pragma mark - 配置

/// 每次都重新读：收纳页里的插件开关要在运行期立刻生效，不能缓存。
static NSDictionary *CodaAutoNextConfig(void) {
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

static BOOL CodaAutoNextBool(NSString *key, BOOL fallback) {
    id value = CodaAutoNextConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)value lowercaseString];
        if ([s isEqualToString:@"1"] || [s isEqualToString:@"yes"] || [s isEqualToString:@"true"]) return YES;
        if ([s isEqualToString:@"0"] || [s isEqualToString:@"no"] || [s isEqualToString:@"false"]) return NO;
    }
    return fallback;
}

static double CodaAutoNextDouble(NSString *key, double fallback) {
    id value = CodaAutoNextConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value doubleValue];
    return fallback;
}

static BOOL CodaAutoNextEnabled(void) {
    return CodaAutoNextBool(@"AutoNextEnabled", YES);
}

static NSTimeInterval CodaAutoNextStallSeconds(void) {
    double value = CodaAutoNextDouble(@"AutoNextStallSeconds", 10);
    return value < 3 ? 3 : value;
}

static int CodaAutoNextMaxSkips(void) {
    double value = CodaAutoNextDouble(@"AutoNextMaxSkips", 5);
    if (value < 1) return 1;
    return (int)value;
}

#pragma mark - MediaRemote

typedef BOOL (*CodaAutoNextSendCommand)(int command, NSDictionary *options);

static const int CodaAutoNextPlay = 0;
static const int CodaAutoNextNextTrack = 4;

static CodaAutoNextSendCommand gAutoNextSendCommand = NULL;

static void CodaAutoNextSend(int command) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            gAutoNextSendCommand = (CodaAutoNextSendCommand)dlsym(handle, "MRMediaRemoteSendCommand");
        }
        if (!gAutoNextSendCommand) {
            NSLog(@"[CodaPlugins/AutoNext] MediaRemote 不可用，自动切歌退化为无操作");
        }
    });
    if (gAutoNextSendCommand) {
        gAutoNextSendCommand(command, nil);
    }
}

#pragma mark - 状态

static NSString *gTrackKey = nil;       // 歌名|歌手，用来识别换曲
static NSTimeInterval gTrackSince = 0;  // 当前这首是什么时候出现的
static NSTimeInterval gLastPlayingAt = 0;
static NSTimeInterval gLastElapsedMovedAt = 0;
static double gLastElapsed = -1;
static BOOL gPlayIntent = NO;           // 这一首有没有真的开始播过（用户手动暂停时不干预）
static int gEndTicks = 0;               // 停在结尾的连续秒数
static int gSkipStreak = 0;             // 连续自动跳过次数
static NSTimeInterval gLastSkipAt = 0;

static NSTimeInterval CodaAutoNextNow(void) {
    return [NSDate date].timeIntervalSince1970;
}

#pragma mark - 判定与执行

static void CodaAutoNextSkipTrack(NSString *reason) {
    NSTimeInterval now = CodaAutoNextNow();
    if (now - gLastSkipAt < 2.0) return;
    int limit = CodaAutoNextMaxSkips();
    if (gSkipStreak >= limit) {
        NSLog(@"[CodaPlugins/AutoNext] %@：已连续跳过 %d 首，先停手，避免把列表扫空", reason, gSkipStreak);
        return;
    }
    gSkipStreak++;
    gLastSkipAt = now;
    gEndTicks = 0;
    NSLog(@"[CodaPlugins/AutoNext] %@，跳到下一首（本次连续第 %d 首）", reason, gSkipStreak);
    CodaAutoNextSend(CodaAutoNextNextTrack);

    // 有的场景下一首会以暂停态成立（比如队列刚重建），2 秒后补一次播放。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
        NSNumber *rate = info[MPNowPlayingInfoPropertyPlaybackRate];
        if (rate.doubleValue <= 0.01) {
            CodaAutoNextSend(CodaAutoNextPlay);
        }
    });
}

static void CodaAutoNextTick(void) {
    @autoreleasepool {
        if (!CodaAutoNextEnabled()) return;

        NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
        if (![info isKindOfClass:NSDictionary.class] || info.count == 0) return;

        NSString *title = info[MPMediaItemPropertyTitle];
        if (![title isKindOfClass:NSString.class] || title.length == 0) {
            gTrackKey = nil;
            gPlayIntent = NO;
            return;
        }
        NSString *artist = info[MPMediaItemPropertyArtist];
        if (![artist isKindOfClass:NSString.class]) artist = @"";

        NSNumber *durationValue = info[MPMediaItemPropertyPlaybackDuration];
        NSNumber *elapsedValue = info[MPNowPlayingInfoPropertyElapsedPlaybackTime];
        NSNumber *rateValue = info[MPNowPlayingInfoPropertyPlaybackRate];
        double duration = durationValue.doubleValue;
        double elapsed = elapsedValue.doubleValue;
        double rate = rateValue.doubleValue;

        NSTimeInterval now = CodaAutoNextNow();
        NSString *key = [NSString stringWithFormat:@"%@|%@", title, artist];

        if (!gTrackKey || ![gTrackKey isEqualToString:key]) {
            BOOL carriedIntent = gPlayIntent;
            gTrackKey = key;
            gTrackSince = now;
            gEndTicks = 0;
            gLastElapsed = elapsed;
            gLastElapsedMovedAt = now;
            // 换曲前是在播的，说明新这首也“要播”，允许对它做卡死判定。
            gPlayIntent = carriedIntent;
        }

        if (rate > 0.01) {
            gPlayIntent = YES;
            gSkipStreak = 0;
            gEndTicks = 0;
            gLastPlayingAt = now;
        }

        if (fabs(elapsed - gLastElapsed) > 0.2) {
            gLastElapsed = elapsed;
            gLastElapsedMovedAt = now;
        }

        // 从没开始播过（用户点了暂停 / 打开但没按播放），不插手。
        if (!gPlayIntent) return;

        NSTimeInterval stall = CodaAutoNextStallSeconds();

        // 1) 正常放完：停在结尾 2 秒没动静，且 8 秒内还在播。
        if (duration > 5 && rate <= 0.01 && elapsed >= duration - 1.5 && now - gLastPlayingAt < 8) {
            gEndTicks++;
            if (gEndTicks >= 2) {
                CodaAutoNextSkipTrack(@"列表播完");
            }
            return;
        }

        // 2) 加载超时 / 没音源：开头 90 秒内才判，避免把“用户暂停”误判成卡死。
        if (now - gTrackSince < 90) {
            BOOL silentTooLong = rate <= 0.01 && elapsed < 1.0 && now - gTrackSince > stall;
            BOOL frozenTooLong = rate > 0.01 && elapsed < 1.0 && now - gLastElapsedMovedAt > stall;
            if (silentTooLong || frozenTooLong) {
                CodaAutoNextSkipTrack(frozenTooLong ? @"加载卡住（进度不走）" : @"加载超时 / 无音源");
            }
        }
    }
}

#pragma mark - 生命周期

__attribute__((constructor))
static void CodaAutoNextInitialize(void) {
    @autoreleasepool {
        static dispatch_source_t timer = nil;
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        if (timer) {
            dispatch_source_set_timer(timer,
                                      dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                                      (uint64_t)(1.0 * NSEC_PER_SEC),
                                      (uint64_t)(0.2 * NSEC_PER_SEC));
            dispatch_source_set_event_handler(timer, ^{
                CodaAutoNextTick();
            });
            dispatch_resume(timer);
        }
        NSLog(@"[CodaPlugins/AutoNext] 已加载 (%@)", CodaAutoNextVersionMark);
    }
}
