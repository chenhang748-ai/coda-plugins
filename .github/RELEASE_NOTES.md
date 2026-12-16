### 底包

Coda 0.1.7（build 110），由官方 v0.1.7 源码编译；另附 Coda 0.1.8-beta1 插件包（基于 v2.49 的 0.1.8-beta1 包做二进制替换插件）。均未签名，使用侧载工具重签后安装。

### v68 修复

- 锁屏卡片点歌名/封面/进度条没反应：之前这些区域被 Button(intent: CodaLiveOpenIntent) 包住，按钮拦截点击但 openAppWhenRun 在锁屏上不会把 App 拉到前台；现在改为直接继承整卡的 `widgetURL(coda-plugins-x://open)`，灵动岛展开态改用 SwiftUI `Link`，紧凑态/最小态单独挂 `widgetURL`。
- 实时活动收藏与 App 不联动：点击星标时扩展进程找不到宿主主程序里的 CodaLiveBridge，会退回扩展沙盒里的本地值。现在扩展发 Darwin 通知，宿主进程里的 CodaLiveActivity.dylib 接收后调用 CodaLiveBridge.toggleLike，真实写入 Coda 的 AccountStore「我喜欢的音乐」，再由宿主把真实收藏状态推回卡片。
- 隔空播放点击没反应：改为 `Link(destination: coda-plugins-x://airplay)`，先由系统拉起宿主 App，再由宿主 `onOpenURL` 延时 0.55 秒调用 MPMediaControls（回退 AVRoutePickerView）弹出系统播放设备面板。

### 实时活动 v1.9

- 修复暂停时进度条继续走：优先按系统 playbackState 判断播放/暂停，暂停时进度冻结、声纹停止。
- 修复实时活动内容不更新、过一会卡住：只在歌词/歌名、播放状态、封面、收藏、拖动进度真正变化时推送，去掉每秒心跳；声纹与进度条由卡片本地时间线驱动，并保留 15 秒轻量兜底。
- 暂停态声纹改为原版卡片同款一排小圆点。
- 扩展 Bundle ID 按主 App 自动写入 `wow.caicai.coda.CodaPluginsLiveActivity`；重签名时请确保主 App Bundle ID 与证书一致，否则系统可能跳到其他 Coda 副本。

### 两个插件包的区别

- `Coda-0.1.7-Plugins-v68.ipa`：完整版，含 6 条快捷指令、真实收藏/隔空播放宿主桥、宿主 onOpenURL 深链处理、锁屏/灵动岛点击返回宿主。
- `Coda-0.1.8-beta1-Plugins-v68.ipa`：二进制替换新 dylib、实时活动 appex、歌词增强，包含实时活动更新频率/暂停小圆点/widgetURL 与锁屏点击修复。限制：官方 0.1.8-beta1 无源码，无法追加 AppIntents 快捷指令（AppIntents 必须编入主程序）；主程序没有 CodaLiveBridge 类与 onOpenURL 深链补丁，因此收藏仅本地状态、隔空播放不会弹出面板；底栏圆形封面补丁无法通过二进制注入生效。

### 快捷指令（仅 0.1.7 包）

内置 6 条 App Intents：播放、暂停、播放暂停、播放我喜欢的音乐、播放每日推荐、播放猜你喜欢。

### 其他插件

- 插件收纳：检测更新页显示自带插件真实版本；底栏圆形封面修复。
- 车机播放、圆形封面、CodaTweak、歌词增强（1.76）。
- 不注入：动态封面、自动切歌、音效增强。

### 安装

IPA 未签名，用侧载工具重签后安装；压缩包内同时提供各 dylib、CodaPluginsLiveActivity.appex.zip 与 Metadata.appintents.zip 供单独替换。
