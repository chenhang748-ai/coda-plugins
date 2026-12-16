//
//  CodaArtRound.m
//  Coda 插件合集 · 正在播放封面圆形化
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>

static NSString *const CodaArtRoundVersionMark = @"CodaVer|ArtRound|1.3";
static void *CodaArtRoundCacheKey = &CodaArtRoundCacheKey;

static NSDictionary *CodaArtRoundConfig(void) {
    NSDictionary *loaded = nil;
    @try {
        NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        NSString *path = [documents stringByAppendingPathComponent:@"CodaPlugins.plist"];
        loaded = [NSDictionary dictionaryWithContentsOfFile:path];
    } @catch (__unused NSException *exception) { loaded = nil; }
    return [loaded isKindOfClass:NSDictionary.class] ? loaded : @{};
}

static BOOL CodaArtRoundBool(NSString *key, BOOL fallback) {
    id value = CodaArtRoundConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)value lowercaseString];
        if ([s isEqualToString:@"1"] || [s isEqualToString:@"yes"] || [s isEqualToString:@"true"]) return YES;
        if ([s isEqualToString:@"0"] || [s isEqualToString:@"no"] || [s isEqualToString:@"false"]) return NO;
    }
    return fallback;
}

static double CodaArtRoundDouble(NSString *key, double fallback) {
    id value = CodaArtRoundConfig()[key];
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value doubleValue];
    return fallback;
}

static BOOL CodaArtRoundEnabled(void) {
    if (!CodaArtRoundBool(@"RoundEnabled", YES)) return NO;
    return CodaArtRoundBool(@"RoundNowPlayingArtwork", YES);
}

static BOOL CodaArtRoundDockEnabled(void) {
    if (!CodaArtRoundBool(@"RoundEnabled", YES)) return NO;
    return CodaArtRoundBool(@"RoundDockArtwork", YES);
}

static CGFloat CodaArtRoundMaxSize(void) {
    double value = CodaArtRoundDouble(@"RoundArtworkMaxSize", 200);
    return value < 32 ? 32 : value;
}

static UIImage *CodaArtRoundImage(UIImage *image, CGSize size) {
    if (!image || size.width < 1 || size.height < 1) return image;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = 0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef ctx = context.CGContext;
        CGRect rect = CGRectMake(0, 0, size.width, size.height);
        CGContextAddEllipseInRect(ctx, rect);
        CGContextClip(ctx);
        CGSize imageSize = image.size;
        if (imageSize.width <= 0 || imageSize.height <= 0) return;
        CGFloat scale = MAX(size.width / imageSize.width, size.height / imageSize.height);
        CGRect drawRect = CGRectMake((size.width - imageSize.width * scale) / 2.0,
                                     (size.height - imageSize.height * scale) / 2.0,
                                     imageSize.width * scale, imageSize.height * scale);
        [image drawInRect:drawRect];
    }];
}

#pragma mark - 底栏封面

static CGFloat CodaArtRoundAbs(CGFloat value) { return value < 0 ? -value : value; }

static void CodaArtRoundRoundLayer(CALayer *layer) {
    if (!layer) return;
    CGSize size = layer.bounds.size;
    if (size.width < 32 || size.height < 32) return;
    if (size.width > 96 || size.height > 96) return;
    if (CodaArtRoundAbs(size.width - size.height) > 4) return;
    CGFloat radius = MIN(size.width, size.height) / 2.0;
    if (layer.masksToBounds && CodaArtRoundAbs(layer.cornerRadius - radius) < 0.5) return;
    layer.cornerRadius = radius;
    layer.masksToBounds = YES;
}

static BOOL CodaArtRoundNearSquare(CGSize size) {
    return size.width >= 28 && size.height >= 28 && size.width <= 100 && size.height <= 100 &&
           CodaArtRoundAbs(size.width - size.height) <= 4;
}

/// 找底栏胶囊：高度 36~96、宽度至少两倍高度，取最外层那个。
static UIView *CodaArtRoundPillContainer(UIView *view, UIWindow *window) {
    UIView *best = nil;
    UIView *cursor = view.superview;
    CGFloat windowWidth = window.bounds.size.width;
    while (cursor && cursor != window) {
        CGSize size = cursor.bounds.size;
        if (size.height >= 36 && size.height <= 96 && size.width >= size.height * 2.0 &&
            size.width < windowWidth - 8) {
            BOOL capsule = cursor.layer.cornerRadius >= size.height * 0.42;
            if (capsule || size.width >= 220) best = cursor;
        }
        if (size.height > 130 || (size.width >= windowWidth - 8)) break;
        cursor = cursor.superview;
    }
    return best;
}

static BOOL CodaArtRoundIsPillCover(UIView *view, UIView *pill) {
    if (!view || !pill) return NO;
    if (!CodaArtRoundNearSquare(view.bounds.size)) return NO;
    CGRect box = [view convertRect:view.bounds toView:pill];
    CGFloat minX = CGRectGetMinX(box) - CGRectGetMinX(pill.bounds);
    CGFloat pillHeight = pill.bounds.size.height;
    if (minX > 14) return NO;
    if (box.size.height < pillHeight * 0.55) return NO;
    return YES;
}

/// 封面改成与左侧圆弧同心：直径 = 胶囊高度 - 4，左 / 上 / 下留白 2pt。
static void CodaArtRoundFitPillCover(UIView *view, UIView *pill) {
    CGFloat pillHeight = pill.bounds.size.height;
    if (pillHeight < 24 || pillHeight > 120) return;
    CGFloat side = MAX(20, pillHeight - 4);
    UIView *host = view;
    while (host.superview && host.superview != pill) {
        UIView *parent = host.superview;
        if (!CodaArtRoundNearSquare(parent.bounds.size)) break;
        CGRect parentBox = [parent convertRect:parent.bounds toView:pill];
        CGFloat parentMinX = CGRectGetMinX(parentBox) - CGRectGetMinX(pill.bounds);
        if (parentMinX > 16) break;
        host = parent;
    }
    if (!host.superview) return;
    CGRect targetInPill = CGRectMake(CGRectGetMinX(pill.bounds) + 2,
                                     CGRectGetMinY(pill.bounds) + 2, side, side);
    CGRect target = [pill convertRect:targetInPill toView:host.superview];
    if (!CGRectEqualToRect(host.frame, target)) host.frame = target;
    host.layer.cornerRadius = side / 2.0;
    host.layer.masksToBounds = YES;
    if (@available(iOS 13.0, *)) host.layer.cornerCurve = kCACornerCurveCircular;
    for (UIView *child in host.subviews) {
        if (CodaArtRoundNearSquare(child.bounds.size) && child.bounds.size.width >= side * 0.6) {
            child.frame = host.bounds;
            child.layer.cornerRadius = side / 2.0;
            child.layer.masksToBounds = YES;
            if (@available(iOS 13.0, *)) child.layer.cornerCurve = kCACornerCurveCircular;
        }
    }
}

static void CodaArtRoundWalkView(UIView *view, CGFloat hotZoneY, NSInteger depth, NSInteger *visited) {
    if (!view || depth > 40 || *visited > 2000) return;
    *visited += 1;
    CGRect box = [view convertRect:view.bounds toView:nil];
    BOOL nearBottom = CGRectGetMinY(box) > hotZoneY;
    if (nearBottom) {
        BOOL square = view.bounds.size.width >= 32 &&
                      CodaArtRoundAbs(view.bounds.size.width - view.bounds.size.height) <= 4;
        BOOL glass = [view isKindOfClass:NSClassFromString(@"UIVisualEffectView")];
        BOOL image = [view isKindOfClass:UIImageView.class];
        BOOL draws = view.layer.contents != nil;
        if (square && (glass || image || draws)) {
            UIWindow *window = view.window;
            UIView *pill = window ? CodaArtRoundPillContainer(view, window) : nil;
            if (pill && CodaArtRoundIsPillCover(view, pill)) {
                CodaArtRoundFitPillCover(view, pill);
            } else {
                CodaArtRoundRoundLayer(view.layer);
                if (image || glass) CodaArtRoundRoundLayer(view.superview.layer);
            }
        }
    }
    for (UIView *child in view.subviews) {
        CodaArtRoundWalkView(child, hotZoneY, depth + 1, visited);
    }
}

static UIWindow *CodaArtRoundKeyWindow(void) {
    UIWindow *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) return window;
            if (!fallback) fallback = window;
        }
    }
    return fallback;
}

static void CodaArtRoundSweep(void) {
    if (![NSThread isMainThread]) return;
    if (!CodaArtRoundDockEnabled()) return;
    UIWindow *window = CodaArtRoundKeyWindow();
    if (!window) return;
    CGFloat hotZoneY = window.bounds.size.height * 0.65;
    NSInteger visited = 0;
    CodaArtRoundWalkView(window, hotZoneY, 0, &visited);
}

static void CodaArtRoundStartSweeper(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSTimer *sweeper = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *tick) {
            @try { CodaArtRoundSweep(); } @catch (__unused NSException *exception) {}
        }];
        [[NSRunLoop mainRunLoop] addTimer:sweeper forMode:NSRunLoopCommonModes];
        NSLog(@"[CodaPlugins/ArtRound] 底栏封面巡检已启动");
    });
}

#pragma mark - 拦截

static IMP gCodaArtRoundOriginalSetNowPlayingInfo = NULL;

static MPMediaItemArtwork *CodaArtRoundWrap(MPMediaItemArtwork *original) {
    if (![original isKindOfClass:MPMediaItemArtwork.class]) return original;
    MPMediaItemArtwork *cached = objc_getAssociatedObject(original, CodaArtRoundCacheKey);
    if ([cached isKindOfClass:MPMediaItemArtwork.class]) return cached;
    CGSize bounds = CGSizeMake(2048, 2048);
    CGFloat maxSize = CodaArtRoundMaxSize();
    MPMediaItemArtwork *wrapped = [[MPMediaItemArtwork alloc] initWithBoundsSize:bounds requestHandler:^UIImage *(CGSize size) {
        UIImage *image = [original imageWithSize:size];
        if (!image) return image;
        BOOL small = size.width <= maxSize && size.height <= maxSize;
        if (!small) return image;
        return CodaArtRoundImage(image, size);
    }];
    objc_setAssociatedObject(original, CodaArtRoundCacheKey, wrapped, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return wrapped;
}

static void CodaArtRoundSetNowPlayingInfo(MPNowPlayingInfoCenter *self, SEL _cmd, NSDictionary *info) {
    NSDictionary *output = info;
    if (info && CodaArtRoundEnabled()) {
        id artwork = info[MPMediaItemPropertyArtwork];
        if ([artwork isKindOfClass:MPMediaItemArtwork.class]) {
            @try {
                NSMutableDictionary *copy = [info mutableCopy];
                copy[MPMediaItemPropertyArtwork] = CodaArtRoundWrap((MPMediaItemArtwork *)artwork);
                output = copy;
            } @catch (__unused NSException *exception) { output = info; }
        }
    }
    if (gCodaArtRoundOriginalSetNowPlayingInfo) {
        ((void (*)(id, SEL, NSDictionary *))gCodaArtRoundOriginalSetNowPlayingInfo)(self, _cmd, output);
    }
}

__attribute__((constructor))
static void CodaArtRoundInitialize(void) {
    @autoreleasepool {
        @try {
            Method method = class_getInstanceMethod(MPNowPlayingInfoCenter.class, @selector(setNowPlayingInfo:));
            if (method) {
                gCodaArtRoundOriginalSetNowPlayingInfo = method_getImplementation(method);
                method_setImplementation(method, (IMP)CodaArtRoundSetNowPlayingInfo);
                NSLog(@"[CodaPlugins/ArtRound] 已加载 (%@)", CodaArtRoundVersionMark);
            }
        } @catch (__unused NSException *exception) { NSLog(@"[CodaPlugins/ArtRound] 挂钩失败"); }
        @try { if (CodaArtRoundDockEnabled()) CodaArtRoundStartSweeper(); }
        @catch (__unused NSException *exception) { NSLog(@"[CodaPlugins/ArtRound] 底栏巡检启动失败"); }
    }
}
