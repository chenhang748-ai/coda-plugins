#!/usr/bin/env python3
# v95: 修复后台被其他应用打断后无法恢复当前歌曲播放
import pathlib


def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)


p = pathlib.Path("Sources/Shelf/CodaPluginShelf.m")
s = p.read_text(encoding="utf-8")

# 1) 增加打断恢复状态
old_glob = "static BOOL CodaShelfAudioInterrupted = NO;"
new_glob = """static BOOL CodaShelfAudioInterrupted = NO;
static BOOL CodaShelfInterruptedWasPlaying = NO;
static BOOL CodaShelfNeedsInterruptionResume = NO;
static NSInteger CodaShelfInterruptionGen = 0;"""
if "CodaShelfNeedsInterruptionResume" not in s:
    s = rep(s, old_glob, new_glob, "globals")

# 2) MediaRemote 原始发送与可恢复激活
old_send = """static void CodaShelfSendPlayCommand(void) {
    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) CodaShelfSendCommand = (CodaShelfMediaRemoteSend)dlsym(handle, "MRMediaRemoteSendCommand");
        if (!CodaShelfSendCommand) NSLog(@"[CodaShelf] MediaRemote 不可用");
    });
    if (CodaShelfSendCommand) CodaShelfSendCommand(0, nil);
}"""
new_send = """static void CodaShelfSendPlayCommandRaw(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) CodaShelfSendCommand = (CodaShelfMediaRemoteSend)dlsym(handle, "MRMediaRemoteSendCommand");
        if (!CodaShelfSendCommand) NSLog(@"[CodaShelf] MediaRemote 不可用");
    });
    if (CodaShelfSendCommand) CodaShelfSendCommand(0, nil);
}

static void CodaShelfSendPlayCommand(void) {
    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;
    CodaShelfSendPlayCommandRaw();
}
"""
if "CodaShelfSendPlayCommandRaw" not in s:
    s = rep(s, old_send, new_send, "send helper")

old_eq = """static NSHashTable *CodaShelfAudioEngines = nil;
static NSMutableArray<NSMutableDictionary *> *CodaShelfEQLinks = nil;"""
new_eq = """static NSHashTable *CodaShelfAudioEngines = nil;
static NSMutableArray<NSMutableDictionary *> *CodaShelfEQLinks = nil;

static BOOL CodaShelfAnyEngineRunning(void) {
    @synchronized (CodaShelfAudioEngines) {
        if (!CodaShelfAudioEngines) return NO;
        for (AVAudioEngine *engine in CodaShelfAudioEngines.allObjects) {
            if (engine.isRunning) return YES;
        }
    }
    return NO;
}"""
if "static BOOL CodaShelfAnyEngineRunning(void)" not in s:
    s = rep(s, old_eq, new_eq, "engine running helper")

# 3) 打断结束/回前台允许重新激活会话，并自动补发播放命令
old_activate = """    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!foreground && (CodaShelfAudioInterrupted || !CodaShelfPlayingNow())) return;
    [session setActive:YES error:nil];"""
new_activate = """    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!foreground && (CodaShelfAudioInterrupted || (!CodaShelfPlayingNow() && !CodaShelfNeedsInterruptionResume))) return;
    [session setActive:YES error:nil];"""
if "!CodaShelfPlayingNow() && !CodaShelfNeedsInterruptionResume" not in s:
    s = rep(s, old_activate, new_activate, "activate condition")

# 4) 引擎启动失败时重置后重试一次
old_engine = """static BOOL CodaShelfEngineStartHook(id self, SEL _cmd, NSError **error) {
    BOOL ok = ((BOOL (*)(id, SEL, NSError **))CodaShelfOriginalEngineStart)(self, _cmd, error);
    if (ok && CodaShelfAppBackgrounded) {"""
new_engine = """static BOOL CodaShelfEngineStartHook(id self, SEL _cmd, NSError **error) {
    BOOL ok = ((BOOL (*)(id, SEL, NSError **))CodaShelfOriginalEngineStart)(self, _cmd, error);
    if (!ok && !CodaShelfAppBackgrounded) {
        NSLog(@"[CodaShelf] 引擎启动失败，重置后重试：%@", (error && *error) ? *error : nil);
        AVAudioSession *session = AVAudioSession.sharedInstance;
        if (session.category != nil) [session setActive:YES error:nil];
        AVAudioEngine *engine = (AVAudioEngine *)self;
        @try {
            [engine stop];
            [engine prepare];
            ok = ((BOOL (*)(id, SEL, NSError **))CodaShelfOriginalEngineStart)(self, _cmd, error);
        } @catch (NSException *e) {
            NSLog(@"[CodaShelf] 引擎恢复异常：%@", e);
        }
        NSLog(@"[CodaShelf] 引擎重试结果=%d", ok);
    }
    if (ok && CodaShelfAppBackgrounded) {"""
if "引擎重试结果" not in s:
    s = rep(s, old_engine, new_engine, "engine retry")

# 5) 回前台先恢复被打断的播放，不急着把 EQ 接回暂停中的引擎
old_fg = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说
            CodaShelfWatchEQRestore();
        } else {
            CodaShelfSetEQBypass(NO);
        }
    }];"""
new_fg = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];
        if (CodaShelfNeedsInterruptionResume && !CodaShelfPlayingNow() && CodaShelfBool(@"KeepPlayingWhenLocked", YES)) {
            NSInteger gen = CodaShelfInterruptionGen;
            for (NSNumber *delay in @[@0.15, @0.6, @1.4]) {
                NSTimeInterval seconds = delay.doubleValue;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    if (gen != CodaShelfInterruptionGen) return;
                    if (CodaShelfPlayingNow()) { CodaShelfNeedsInterruptionResume = NO; return; }
                    if (!CodaShelfBool(@"KeepPlayingWhenLocked", YES)) { CodaShelfNeedsInterruptionResume = NO; return; }
                    [weakSelf activatePlaybackSession];
                    CodaShelfSendPlayCommandRaw();
                });
            }
        }
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说
            CodaShelfWatchEQRestore();
        } else if (!CodaShelfNeedsInterruptionResume) {
            CodaShelfSetEQBypass(NO);
        }
    }];"""
if "CodaShelfNeedsInterruptionResume && !CodaShelfPlayingNow()" not in s:
    s = rep(s, old_fg, new_fg, "foreground resume")

# 6) 打断通知完整处理：结束立即清标记并恢复；began 记录打断前是否在播
old_obs = """    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan) {
            CodaShelfAudioInterrupted = YES;
        }
    }];"""
new_obs = """    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        NSUInteger value = type.unsignedIntegerValue;
        if (value == AVAudioSessionInterruptionTypeBegan) {
            CodaShelfInterruptedWasPlaying = CodaShelfPlayingNow() || CodaShelfAnyEngineRunning();
            CodaShelfAudioInterrupted = YES;
            CodaShelfNeedsInterruptionResume = NO;
            CodaShelfInterruptionGen++;
            NSLog(@"[CodaShelf] 音频被打断 wasPlaying=%d", CodaShelfInterruptedWasPlaying);
            return;
        }
        if (value == AVAudioSessionInterruptionTypeEnded) {
            CodaShelfAudioInterrupted = NO;
            NSNumber *opt = note.userInfo[AVAudioSessionInterruptionOptionKey];
            BOOL shouldResume = CodaShelfInterruptedWasPlaying
                || ((opt.unsignedIntegerValue & AVAudioSessionInterruptionOptionShouldResume) != 0);
            CodaShelfInterruptedWasPlaying = NO;
            NSInteger gen = ++CodaShelfInterruptionGen;
            NSLog(@"[CodaShelf] 音频打断结束 shouldResume=%d", shouldResume);
            if (!shouldResume || !CodaShelfBool(@"KeepPlayingWhenLocked", YES)) return;
            CodaShelfNeedsInterruptionResume = YES;
            [weakSelf activatePlaybackSession];
            for (NSNumber *delay in @[@0.2, @0.7, @1.5, @2.8]) {
                NSTimeInterval seconds = delay.doubleValue;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    if (gen != CodaShelfInterruptionGen) return;
                    if (CodaShelfPlayingNow()) { CodaShelfNeedsInterruptionResume = NO; return; }
                    if (!CodaShelfBool(@"KeepPlayingWhenLocked", YES)) { CodaShelfNeedsInterruptionResume = NO; return; }
                    [weakSelf activatePlaybackSession];
                    CodaShelfSendPlayCommandRaw();
                });
            }
        }
    }];"""
if "音频打断结束 shouldResume" not in s:
    s = rep(s, old_obs, new_obs, "interruption observer")

# 7) 回前台（didBecomeActive）若仍未恢复也补一次，避免用户点播放卡死
old_active = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];
    }];"""
new_active = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];
        if (CodaShelfNeedsInterruptionResume && !CodaShelfPlayingNow() && CodaShelfBool(@"KeepPlayingWhenLocked", YES)) {
            NSInteger gen = CodaShelfInterruptionGen;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (gen != CodaShelfInterruptionGen || CodaShelfPlayingNow()) return;
                if (!CodaShelfBool(@"KeepPlayingWhenLocked", YES)) return;
                [weakSelf activatePlaybackSession];
                CodaShelfSendPlayCommandRaw();
            });
        }
    }];"""
if "CodaShelfNeedsInterruptionResume && !CodaShelfPlayingNow() && CodaShelfBool(@\"KeepPlayingWhenLocked\", YES)) {\n            NSInteger gen = CodaShelfInterruptionGen;\n            dispatch_after" not in s:
    # 只改 DidBecomeActive 那个 block（它后面紧跟 AVAudioSessionInterruptionNotification）
    target = old_active + "\n    [center addObserverForName:AVAudioSessionInterruptionNotification"
    replacement = new_active + "\n    [center addObserverForName:AVAudioSessionInterruptionNotification"
    if target not in s:
        raise SystemExit("锚点缺失: didBecomeActive resume")
    s = s.replace(target, replacement, 1)

# 版本号 +1，方便在运行日志/插件列表确认新包
s = s.replace('@"2.53"', '@"2.54"')
s = s.replace('@"CodaVer|Shelf|2.53"', '@"CodaVer|Shelf|2.54"')
p.write_text(s, encoding="utf-8")
print("v95 shelf interrupt patched")
