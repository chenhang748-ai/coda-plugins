//
//  CodaArtRound.m
//  Coda 插件合集 · 正在播放封面圆形化
//
//  目的：灵动岛（以及控制中心、锁屏小卡片）里的“正在播放”封面由系统绘制，
//  系统会把专辑图裁成圆角矩形，App 拿不到那个视图。但系统读的是我们写进
//  MPNowPlayingInfoCenter 的 artwork —— 只要把小尺寸的封面预先裁成圆形、
//  四角留透明，系统那圈圆角就看不出来了，显示出来就是正圆。
//
//  做法：拦截 -[MPNowPlayingInfoCenter setNowPlayingInfo:]，把
//  MPMediaItemPropertyArtwork 换成一个包装过的 MPMediaItemArtwork：
//    - 请求尺寸 <= RoundArtworkMaxSize（默认 200）时返回圆形版本 → 灵动岛/紧凑视图；
//    - 请求尺寸更大时返回原图 → 锁屏大图、播放页保持原来的方形圆角。
//  包装结果按原 artwork 对象缓存，Coda 每秒重写 now-playing 也不会反复渲染。
//
//  开关都在 Documents/CodaPlugins.plist：
//    RoundNowPlayingArtwork   总开关，默认 YES
//    RoundArtworkMaxSize      多大的请求才算“小图”，默认 200
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>

// 插件自己的版本标识，收纳页按 "CodaVer|ArtRound|" 前缀从这里读，改了功能才动它。
static NSString *const CodaArtRoundVersionMark = @"CodaVer|ArtRound|1.0";

static void *CodaArtRoundCacheKey = &CodaArtRoundCacheKey;

#pragma mark - 配置

static NSDictionary *CodaArtRoundConfig(void) {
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
    return CodaArtRoundBool(@"RoundNowPlayingArtwork", YES);
}

static CGFloat CodaArtRoundMaxSize(void) {
    double value = CodaArtRoundDouble(@"RoundArtworkMaxSize", 200);
    return value < 32 ? 32 : value;
}

#pragma mark - 裁圆

/// 把图片按 aspect-fill 画进 size 大小的圆里，四角保持透明。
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
                                     imageSize.width * scale,
                                     imageSize.height * scale);
        [image drawInRect:drawRect];
    }];
}

static MPMediaItemArtwork *CodaArtRoundWrap(MPMediaItemArtwork *original) {
    if (![original isKindOfClass:MPMediaItemArtwork.class]) return original;

    MPMediaItemArtwork *cached = objc_getAssociatedObject(original, CodaArtRoundCacheKey);
    if ([cached isKindOfClass:MPMediaItemArtwork.class]) return cached;

    CGSize bounds = CGSizeMake(512, 512);
    @try {
        bounds = original.boundsSize;
    } @catch (__unused NSException *exception) {
        bounds = CGSizeMake(512, 512);
    }
    if (bounds.width < 1 || bounds.height < 1) bounds = CGSizeMake(512, 512);

    CGFloat maxSize = CodaArtRoundMaxSize();
    MPMediaItemArtwork *wrapped = [[MPMediaItemArtwork alloc] initWithBoundsSize:bounds
                                                                 requestHandler:^UIImage *(CGSize size) {
        UIImage *image = [original imageWithSize:size];
        if (!image) return image;
        BOOL small = size.width <= maxSize && size.height <= maxSize;
        if (!small) return image;
        return CodaArtRoundImage(image, size);
    }];
    objc_setAssociatedObject(original, CodaArtRoundCacheKey, wrapped, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return wrapped;
}

#pragma mark - 拦截

static IMP gCodaArtRoundOriginalSetNowPlayingInfo = NULL;

static void CodaArtRoundSetNowPlayingInfo(MPNowPlayingInfoCenter *self, SEL _cmd, NSDictionary *info) {
    NSDictionary *output = info;
    if (info && CodaArtRoundEnabled()) {
        id artwork = info[MPMediaItemPropertyArtwork];
        if ([artwork isKindOfClass:MPMediaItemArtwork.class]) {
            @try {
                NSMutableDictionary *copy = [info mutableCopy];
                copy[MPMediaItemPropertyArtwork] = CodaArtRoundWrap((MPMediaItemArtwork *)artwork);
                output = copy;
            } @catch (__unused NSException *exception) {
                output = info;
            }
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
            } else {
                NSLog(@"[CodaPlugins/ArtRound] 找不到 setNowPlayingInfo:，未挂钩");
            }
        } @catch (__unused NSException *exception) {
            NSLog(@"[CodaPlugins/ArtRound] 挂钩失败");
        }
    }
}