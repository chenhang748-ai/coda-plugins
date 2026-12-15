#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>

// Coda 0.1.7 的 NowPlayingManager 里是这么把封面交给系统的：
//
//     MPMediaItemArtwork(boundsSize: image.size) { _ in image }
//
// 这个对象会被写进 nowPlayingInfo，但插件进程里再读 nowPlayingInfo 时，
// 封面的 MPMediaItemArtwork 不一定还能拿到能用的图（读回来是空的），
// 所以这里在 MPMediaItemArtwork 创建时把它的 requestHandler 记下来，
// 实时活动要封面时直接调用它拿原图，不依赖 nowPlayingInfo 的回读。

typedef UIImage * _Nullable (^CodaArtworkRequestHandler)(CGSize size);

static CodaArtworkRequestHandler gCodaArtworkHandler = nil;
static NSInteger gCodaArtworkGeneration = 0;
static BOOL gCodaArtworkSwizzled = NO;

static void CodaArtworkInstallSwizzle(void) {
    if (gCodaArtworkSwizzled) return;
    Class cls = NSClassFromString(@"MPMediaItemArtwork");
    if (!cls) return;
    SEL origSel = @selector(initWithBoundsSize:requestHandler:);
    SEL swizSel = @selector(initWithCodaCapture_boundsSize:requestHandler:);
    Method orig = class_getInstanceMethod(cls, origSel);
    Method swiz = class_getInstanceMethod(cls, swizSel);
    if (orig && swiz && orig != swiz) {
        method_exchangeImplementations(orig, swiz);
        gCodaArtworkSwizzled = YES;
    }
}

@interface MPMediaItemArtwork (CodaCapture)
- (instancetype)initWithCodaCapture_boundsSize:(CGSize)boundsSize
                                requestHandler:(CodaArtworkRequestHandler)requestHandler;
@end

@implementation MPMediaItemArtwork (CodaCapture)

+ (void)load {
    CodaArtworkInstallSwizzle();
}

// 方法名以 initWith 开头（后面是大写 C），ARC 才会按 init 家族处理所有权。
- (instancetype)initWithCodaCapture_boundsSize:(CGSize)boundsSize
                                requestHandler:(CodaArtworkRequestHandler)requestHandler {
    CodaArtworkInstallSwizzle();
    if (requestHandler) {
        // block 可能是栈上的，必须 copy 到堆上再存。
        CodaArtworkRequestHandler copied = [requestHandler copy];
        @synchronized ([MPMediaItemArtwork class]) {
            gCodaArtworkHandler = copied;
            gCodaArtworkGeneration += 1;
        }
    }
    // 交换过实现后，这里调到的是系统原本的 initWithBoundsSize:requestHandler:
    return [self initWithCodaCapture_boundsSize:boundsSize requestHandler:requestHandler];
}

@end

/// 每创建一个新的 MPMediaItemArtwork 就 +1，用来判断封面是不是换过了。
NSInteger CodaArtworkCaptureGeneration(void) {
    CodaArtworkInstallSwizzle();
    @synchronized ([MPMediaItemArtwork class]) {
        return gCodaArtworkGeneration;
    }
}

/// 直接问最近一次创建的 MPMediaItemArtwork 要图（返回 +0 对象，和普通 ObjC 方法一致）。
/// 没有捕获到任何封面时返回 nil。
UIImage * _Nullable CodaArtworkCapturedImage(double side) {
    CodaArtworkInstallSwizzle();
    CodaArtworkRequestHandler handler = nil;
    @synchronized ([MPMediaItemArtwork class]) {
        handler = gCodaArtworkHandler;
    }
    if (!handler) return nil;
    double s = side > 0 ? side : 512.0;
    UIImage *image = handler(CGSizeMake(s, s));
    if (image && image.size.width > 0 && image.size.height > 0) return image;
    // 有的 handler 只认某个尺寸，换大图再要一次。
    image = handler(CGSizeMake(1024.0, 1024.0));
    if (image && image.size.width > 0 && image.size.height > 0) return image;
    return nil;
}
