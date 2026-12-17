#!/usr/bin/env python3
import pathlib, re, sys

INIT_OLD = """__attribute__((constructor)) static void CodaTweakInit(void) {
    @autoreleasepool {
        CodaTweakManager *manager = [CodaTweakManager sharedManager];"""
INIT_NEW = """static BOOL CodaTweakShelfDisabled(void) {
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (documents.length == 0) return NO;
    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:[documents stringByAppendingPathComponent:@"CodaPlugins.plist"]];
    id value = [config isKindOfClass:[NSDictionary class]] ? config[@"TweakDisabled"] : nil;
    if ([value isKindOfClass:[NSNumber class]]) return [value boolValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value boolValue];
    return NO;
}
__attribute__((constructor)) static void CodaTweakInit(void) {
    @autoreleasepool {
        if (CodaTweakShelfDisabled()) { NSLog(@"[CodaTweak] disabled"); return; }
        CodaTweakManager *manager = [CodaTweakManager sharedManager];"""

SIZE_NEW = """static const CGFloat kCoverInset = 5.5;
static const CGFloat kCoverSize = 38.0;"""

PLAY_OLD = '    [playPause setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];'
PLAY_NEW = """    UIImageSymbolConfiguration *playConfig = [UIImageSymbolConfiguration configurationWithPointSize:20.0 weight:UIImageSymbolWeightRegular];
    [playPause setImage:[[UIImage systemImageNamed:@"play.fill"] imageByApplyingSymbolConfiguration:playConfig] forState:UIControlStateNormal];"""

STATE_OLD = """            [spinner stopAnimating];
            BOOL drawn = (button != self.playPauseButton);
            NSString *symbol = self.playPauseShowsPlaying
                ? @"pause.fill" : @"play.fill";
            UIImage *image = [UIImage systemImageNamed:symbol];
            if (drawn) {
                UIImageSymbolConfiguration *config =
                    [UIImageSymbolConfiguration
                        configurationWithPointSize:20.0
                                            weight:UIImageSymbolWeightRegular];
                image = [image imageByApplyingSymbolConfiguration:config];
            }
            [button setImage:image forState:UIControlStateNormal];"""
STATE_NEW = """            [spinner stopAnimating];
            NSString *symbol = self.playPauseShowsPlaying ? @"pause.fill" : @"play.fill";
            UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20.0 weight:UIImageSymbolWeightRegular];
            UIImage *image = [[UIImage systemImageNamed:symbol] imageByApplyingSymbolConfiguration:config];
            [button setImage:image forState:UIControlStateNormal];"""

def main():
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_codatweak.py <CodaTweak 源码根目录>")
    p = pathlib.Path(sys.argv[1]) / "src/CodaTweak.m"
    t = p.read_text()
    if "CodaTweakShelfDisabled" not in t:
        if INIT_OLD not in t: raise SystemExit("找不到初始化锚点")
        t = t.replace(INIT_OLD, INIT_NEW, 1)
    if "cover.backgroundColor = [UIColor clearColor];" not in t:
        t, n1 = re.subn(r"cover\.layer\.cornerRadius = [0-9.]+;", "cover.layer.cornerRadius = kCoverSize / 2.0;", t)
        t, n2 = re.subn(r"cover\.backgroundColor = \[UIColor tertiarySystemFillColor\];", "cover.backgroundColor = [UIColor clearColor];", t)
        if n1 == 0 or n2 == 0: raise SystemExit("找不到封面圆角/底色锚点")
    if "kCoverInset" not in t:
        t, n = re.subn(r"static const CGFloat kCoverSize = [0-9.]+;(?:\s*//[^\n]*)?", SIZE_NEW, t)
        if n == 0: raise SystemExit("找不到封面尺寸锚点")
    t = t.replace("constraintEqualToAnchor:capsule.contentView.leadingAnchor constant:8", "constraintEqualToAnchor:capsule.contentView.leadingAnchor constant:kCoverInset")
    t = t.replace("constraintEqualToAnchor:glass.contentView.leadingAnchor constant:8", "constraintEqualToAnchor:glass.contentView.leadingAnchor constant:kCoverInset")
    t = re.sub(r"(cover\.leadingAnchor constraintEqualToAnchor:content\.leadingAnchor constant:)[0-9.]+", r"\g<1>0", t)
    if PLAY_NEW not in t:
        if PLAY_OLD not in t: raise SystemExit("找不到播放键初始图标锚点")
        t = t.replace(PLAY_OLD, PLAY_NEW, 1)
    if STATE_NEW not in t:
        if STATE_OLD not in t: raise SystemExit("找不到播放键状态图标锚点")
        t = t.replace(STATE_OLD, STATE_NEW, 1)
    # v96: 播放/暂停优先直接调用 PlayerService；回前台后缓存的原生按钮可能失效，
    # 之前 accessibility 路由返回成功但没真正切歌，表现为点播放只转圈、日志也没有点击记录。
    OLD_ROUTE = """    BOOL done = [self activateAccessoryButtonForAction:action];
    NSString *route = nil;
    if (done) {
        route = @"acc";
    } else if (CodaResolvePlayerAddresses()) {
        id svc = CodaPlayerServiceInstance();"""
    NEW_ROUTE = """    BOOL done = NO;
    NSString *route = nil;
    if (CodaResolvePlayerAddresses()) {
        id svc = CodaPlayerServiceInstance();"""
    if "v96 direct-first" not in t:
        if OLD_ROUTE not in t: raise SystemExit("找不到播放动作路由锚点")
        t = t.replace(OLD_ROUTE, NEW_ROUTE, 1)
        OLD_END = """            done = YES;
            route = @"direct";
        }
    }
    // v1.27: log which route ran"""
        NEW_END = """            done = YES;
            route = @"direct";
        }
    }
    if (!done) {
        done = [self activateAccessoryButtonForAction:action];
        if (done) route = @"acc";
    }
    // v96 direct-first
    // v1.27: log which route ran"""
        if OLD_END not in t: raise SystemExit("找不到播放动作路由结束锚点")
        t = t.replace(OLD_END, NEW_END, 1)
    p.write_text(t)
    print("  CodaTweak 补丁完成")
if __name__ == "__main__":
    main()
