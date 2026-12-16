#!/usr/bin/env python3
import pathlib, sys
PATH = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "Sources/Shelf/CodaPluginShelf.m")
text = PATH.read_text(encoding="utf-8")
if "CodaShelfAudioInterrupted" in text:
    print("音频会话保护已存在，跳过")
else:
    text = text.replace("static BOOL CodaShelfAppBackgrounded = NO;", "static BOOL CodaShelfAppBackgrounded = NO;\nstatic BOOL CodaShelfAudioInterrupted = NO;", 1)
    helper = r"""static BOOL CodaShelfBridgeNumber(NSString *selectorName, BOOL fallback) {
    Class cls = NSClassFromString(@"CodaLiveBridge");
    if (!cls) return fallback;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = class_getClassMethod(cls, sel);
    if (!method) return fallback;
    typedef id (*Fn)(id, SEL);
    id result = ((Fn)method_getImplementation(method))((id)cls, sel);
    if ([result isKindOfClass:[NSNumber class]]) return [(NSNumber *)result boolValue];
    return fallback;
}

static BOOL CodaShelfCodaOwnsAudio(void) {
    if (!NSClassFromString(@"CodaLiveBridge")) return YES;
    if (CodaShelfBridgeNumber(@"isOtherAudioPlaying", NO)) return NO;
    return CodaShelfBridgeNumber(@"isCodaPlaying", NO);
}

"""
    text = text.replace("static BOOL CodaShelfPlayingNow(void) {", helper + "static BOOL CodaShelfPlayingNow(void) {\n    if (!CodaShelfCodaOwnsAudio()) return NO;", 1)
    text = text.replace("static void CodaShelfSendPlayCommand(void) {\n    static dispatch_once_t once;", "static void CodaShelfSendPlayCommand(void) {\n    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;\n    static dispatch_once_t once;", 1)
    text = text.replace("static BOOL CodaShelfShouldHoldPause(void) {\n    if (!CodaShelfAppBackgrounded) return NO;", "static BOOL CodaShelfShouldHoldPause(void) {\n    if (CodaShelfAudioInterrupted) return NO;\n    if (!CodaShelfAppBackgrounded) return NO;\n    if (!CodaShelfPlayingNow()) return NO;", 1)
    text = text.replace('    if (!active && CodaShelfShouldHoldPause() && CodaShelfBool(@"KeepPlayingWhenLocked", YES)) {', '    if (active) CodaShelfAudioInterrupted = NO;\n    if (!active && CodaShelfShouldHoldPause() && CodaShelfBool(@"KeepPlayingWhenLocked", YES) && CodaShelfPlayingNow() && !CodaShelfAudioInterrupted) {', 1)
    text = text.replace("    if (session.category == nil) return;\n    [session setActive:YES error:nil];", "    if (session.category == nil) return;\n    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;\n    [session setActive:YES error:nil];", 1)
    text = text.replace('if (CodaShelfBool(@"KeepPlayingWhenLocked", YES)) CodaShelfSendPlayCommand();', 'if (CodaShelfBool(@"KeepPlayingWhenLocked", YES) && !CodaShelfAudioInterrupted && CodaShelfPlayingNow()) CodaShelfSendPlayCommand();', 1)
    text = text.replace("        CodaShelfAppBackgrounded = NO;\n        [weakSelf activatePlaybackSession];", "        CodaShelfAppBackgrounded = NO;\n        if (CodaShelfPlayingNow()) [weakSelf activatePlaybackSession];", 1)
    old_obs = """    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
        [weakSelf activatePlaybackSession];
    }];"""
    new_obs = """    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan) {
            CodaShelfAudioInterrupted = YES;
        }
    }];"""
    if old_obs in text:
        text = text.replace(old_obs, new_obs, 1)
    print("音频会话保护：已禁止抢回其他 App 播放")
PATH.write_text(text, encoding="utf-8")
print("完成")
