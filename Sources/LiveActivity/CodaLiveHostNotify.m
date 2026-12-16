//
//  CodaLiveHostNotify.m
//  Coda 插件合集 · 实时活动
//
//  扩展进程执行 LiveActivityIntent 时找不到宿主主程序里的 CodaLiveBridge，
//  收藏按钮会发 Darwin 通知过来；这里在宿主 App 进程内接收并调用真实收藏逻辑。
//
#import <Foundation/Foundation.h>
#include <stdbool.h>

extern bool CodaHostBridgeToggleLike(void);

static void CodaHostNotifyCallback(CFNotificationCenterRef center,
                                   void *observer,
                                   CFNotificationName name,
                                   const void *object,
                                   CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        CodaHostBridgeToggleLike();
    });
}

__attribute__((constructor))
static void CodaLiveHostNotifyInit(void) {
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    NULL,
                                    CodaHostNotifyCallback,
                                    CFSTR("com.lanrenwanji.coda.toggleLike"),
                                    NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
}
