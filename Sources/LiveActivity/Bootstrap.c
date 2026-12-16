//
//  Bootstrap.c
//  Coda 插件合集 · 实时活动
//
//  dyld 加载 dylib 时先跑 constructor，此时 UIApplication 还不存在，
//  所以只做「注册通知」这种不需要 App 实例的动作，真正的启动放到
//  didFinishLaunching / didBecomeActive 之后。
//

extern void CodaLiveActivityBootstrap(void);
extern void CodaLiveActivityTerminateInstall(void);

__attribute__((constructor))
static void CodaLiveActivityLoad(void) {
    CodaLiveActivityBootstrap();
    CodaLiveActivityTerminateInstall();
}
