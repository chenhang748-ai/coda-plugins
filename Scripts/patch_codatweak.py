#!/usr/bin/env python3
"""给 CodaTweak 源码打补丁：收口开关、底栏封面改圆、播放键图标统一。

（2026-12-15 第三轮：加收纳页开关、Safari 胶囊播放键图标与另两处统一 20pt。）

1. 收纳页的「CodaTweak」开关写 Documents/CodaPlugins.plist 的 TweakDisabled，
   在 constructor 入口读一次，关掉就整套 hook 不装（重启生效）。
2. 底栏封面：30pt 圆形 → 38pt，左右留白与上下留白统一 5.5（两个容器）。
3. 播放/暂停三处按钮：Safari 胶囊那处原来用默认 17pt 符号，另两处是
   20pt regular，切换风格时图标忽大忽小 —— 统一成 20pt regular。

用法：python3 Scripts/patch_codatweak.py <CodaTweak 源码根目录>
"""
import pathlib
import sys

# —— 1. 收纳页开关 ——
OLD_INIT = """__attribute__((constructor)) static void CodaTweakInit(void) {
    @autoreleasepool {
        CodaTweakManager *manager = [CodaTweakManager sharedManager];"""

NEW_INIT = """/// 收纳页的 CodaTweak 开关：Documents/CodaPlugins.plist 里 TweakDisabled=YES 就不挂钩子。
/// 钩子是启动时装上的，拨了开关要退出 App 再打开才真正生效。
static BOOL CodaTweakShelfDisabled(void) {
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (documents.length == 0) return NO;
    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:
        [documents stringByAppendingPathComponent:@"CodaPlugins.plist"]];
    id value = [config isKindOfClass:[NSDictionary class]] ? config[@"TweakDisabled"] : nil;
    if ([value isKindOfClass:[NSNumber class]]) return [value boolValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value boolValue];
    return NO;
}

__attribute__((constructor)) static void CodaTweakInit(void) {
    @autoreleasepool {
        if (CodaTweakShelfDisabled()) {
            NSLog(@"[CodaTweak] 收纳页已关闭，本次不挂钩子");
            return;
        }
        CodaTweakManager *manager = [CodaTweakManager sharedManager];"""

# —— 2. 封面样式：正圆 + 透明底（两个容器各一处）——
OLD_STYLE = """    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = 6;
    cover.backgroundColor = [UIColor tertiarySystemFillColor];"""

NEW_STYLE = """    cover.clipsToBounds = YES;
    // 底栏封面是正圆：圆角取边长一半，灰底换成透明，否则会露出一圈方形。
    cover.layer.cornerRadius = kCoverSize / 2.0;
    cover.backgroundColor = [UIColor clearColor];"""

# —— 3. 封面尺寸与四周留白 ——
OLD_SIZE = "static const CGFloat kCoverSize = 30.0;"

NEW_SIZE = """// 底栏封面的左右留白和上下留白取同一个值：38pt 的圆放在 49pt 高的胶囊里，
// 上下各 5.5pt；两个容器的 leading 也改成 5.5，四面等距。原来写死 30x30 偏小。
// 这里直接写数值：.m 是 C 语义，静态变量的初始化器不要引另一个 const 变。
static const CGFloat kCoverInset = 5.5;
static const CGFloat kCoverSize = 38.0;  // kBarHeight(49) - kCoverInset * 2"""

OLD_LEADING_CAPSULE = (
    "[content.leadingAnchor constraintEqualToAnchor:capsule.contentView.leadingAnchor constant:8]"
)
NEW_LEADING_CAPSULE = (
    "[content.leadingAnchor constraintEqualToAnchor:capsule.contentView.leadingAnchor "
    "constant:kCoverInset]"
)

OLD_LEADING_GLASS = (
    "[content.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor constant:8]"
)
NEW_LEADING_GLASS = (
    "[content.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor "
    "constant:kCoverInset]"
)

# —— 4. Safari 胶囊的播放键初始图标 ——
OLD_INITIAL_PLAY = (
    '    [playPause setImage:[UIImage systemImageNamed:@"play.fill"] '
    "forState:UIControlStateNormal];"
)

NEW_INITIAL_PLAY = """    // 和另外两处按钮用同一个 20pt regular，切换风格时图标不会忽大忽小。
    UIImageSymbolConfiguration *playConfig =
        [UIImageSymbolConfiguration configurationWithPointSize:20.0
                                                        weight:UIImageSymbolWeightRegular];
    [playPause setImage:[[UIImage systemImageNamed:@"play.fill"]
                            imageByApplyingSymbolConfiguration:playConfig]
               forState:UIControlStateNormal];"""

# —— 5. 播放状态刷新时统一图标尺寸 ——
OLD_PLAY_STATE = """            [spinner stopAnimating];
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

NEW_PLAY_STATE = """            [spinner stopAnimating];
            NSString *symbol = self.playPauseShowsPlaying
                ? @"pause.fill" : @"play.fill";
            // 三处按钮（Safari 胶囊 / 展开态 / 胶囊条）统一 20pt regular，
            // 以前 Safari 胶囊那处用的是默认 17pt，播起来图标会突然变小。
            UIImageSymbolConfiguration *config =
                [UIImageSymbolConfiguration
                    configurationWithPointSize:20.0
                                        weight:UIImageSymbolWeightRegular];
            UIImage *image = [[UIImage systemImageNamed:symbol]
                                 imageByApplyingSymbolConfiguration:config];
            [button setImage:image forState:UIControlStateNormal];"""


def apply(text: str, old: str, new: str, label: str, changed: list) -> str:
    """幂等替换：已经改过就跳过，锚点找不到就报错退出（源码结构变了要人看）。"""
    if new in text:
        print("  %s 已处理，跳过" % label)
        return text
    if old not in text:
        raise SystemExit("找不到%s的锚点，CodaTweak 源码结构变了" % label)
    changed.append(label)
    return text.replace(old, new)


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_codatweak.py <CodaTweak 源码根目录>")
    path = pathlib.Path(sys.argv[1]) / "src/CodaTweak.m"
    if not path.exists():
        raise SystemExit(f"找不到源码: {path}")

    text = path.read_text()
    changed = []

    text = apply(text, OLD_INIT, NEW_INIT, "收纳页开关", changed)
    text = apply(text, OLD_STYLE, NEW_STYLE, "封面圆角/底色", changed)
    text = apply(text, OLD_SIZE, NEW_SIZE, "封面尺寸 30→38", changed)
    text = apply(text, OLD_LEADING_CAPSULE, NEW_LEADING_CAPSULE, "胶囊 leading", changed)
    text = apply(text, OLD_LEADING_GLASS, NEW_LEADING_GLASS, "玻璃胶囊 leading", changed)
    text = apply(text, OLD_INITIAL_PLAY, NEW_INITIAL_PLAY, "播放键初始图标", changed)
    text = apply(text, OLD_PLAY_STATE, NEW_PLAY_STATE, "播放键状态图标", changed)

    path.write_text(text)
    print("  CodaTweak：" + ("、".join(changed) if changed else "无需改动"))


if __name__ == "__main__":
    main()