#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdbool.h>

static Class CodaHostBridgeClass(void) { return NSClassFromString(@"CodaLiveBridge"); }

static id CodaHostBridgeCall(const char *selectorName) {
    Class cls = CodaHostBridgeClass();
    if (!cls) return nil;
    SEL sel = sel_registerName(selectorName);
    Method method = class_getClassMethod(cls, sel);
    if (!method) return nil;
    typedef id (*BridgeFn)(id, SEL);
    BridgeFn fn = (BridgeFn)method_getImplementation(method);
    return fn((id)cls, sel);
}

bool CodaHostBridgeLikeState(bool *known) {
    id result = CodaHostBridgeCall("likeState");
    if (!result) { if (known) *known = false; return false; }
    if (known) *known = true;
    if ([result isKindOfClass:[NSNumber class]]) return [(NSNumber *)result boolValue];
    return false;
}

bool CodaHostBridgeToggleLike(void) { return CodaHostBridgeCall("toggleLike") != nil; }
bool CodaHostBridgePresentAirPlay(void) { return CodaHostBridgeCall("presentAirPlay") != nil; }

int CodaHostSpectrumLevels(float *out, int maxCount) {
    Class cls = NSClassFromString(@"CodaSpectrumBridge");
    if (!cls || !out || maxCount <= 0) return 0;
    SEL sel = sel_registerName("levels");
    Method method = class_getClassMethod(cls, sel);
    if (!method) return 0;
    typedef id (*BridgeFn)(id, SEL);
    BridgeFn fn = (BridgeFn)method_getImplementation(method);
    id result = fn((id)cls, sel);
    if (![result isKindOfClass:[NSArray class]]) return 0;
    NSArray *arr = (NSArray *)result;
    int count = 0;
    for (id item in arr) {
        if (count >= maxCount) break;
        if ([item isKindOfClass:[NSNumber class]]) out[count++] = [(NSNumber *)item floatValue];
    }
    return count;
}
