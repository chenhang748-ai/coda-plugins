### 底包

Coda 0.1.7（build 110），由官方 v0.1.7 源码编译；另附 Coda 0.1.8-beta1 插件包（基于 v2.49 的 0.1.8-beta1 包做二进制替换插件）。均未签名，使用侧载工具重签后安装。

### 实时活动 v1.9

- 修复暂停时进度条继续走：优先按系统 playbackState 判断播放/暂停，暂停时进度冻结、声纹停止。
- 修复实时活动内容不更新、过一会卡住：只在歌词/歌名、播放状态、封面、收藏、拖动进度真正变化时推送，去掉每秒心跳；声纹与进度条由卡片本地时间线驱动，并保留 15 秒轻量兜底。
- 收藏按钮改为真正调用 Coda 的 AccountStore.toggleLike，写入平台「我喜欢的音乐」，星标读取真实收藏状态。
- 隔空播放按钮改为弹出系统播放设备选择面板（MPMediaControls / AVRoutePickerView）。
- 暂停态声纹改为原版卡片同款一排小圆点。
- 恢复实时活动 widgetURL（coda-plugins-x://open）；扩展 Bundle ID 按主 App 自动写入 `wow.caicai.coda.CodaPluginsLiveActivity`。重签名时请确保主 App Bundle ID 与证书一致，否则系统可能跳到其他 Coda 副本。
- 灵动岛/锁屏点击通过 openAppWhenRun 的 LiveActivityIntent 回到当前宿主 Coda，直接打开正在播放页。

### 两个插件包的区别

- `Coda-0.1.7-Plugins-v67.ipa`：完整版，含 6 条快捷指令、真实收藏/隔空播放宿主桥、宿主主程序补丁。
- `Coda-0.1.8-beta1-Plugins-v67.ipa`：二进制替换新 dylib、实时活动 appex、歌词增强，包含实时活动更新频率/暂停小圆点/widgetURL 修复。限制：官方 0.1.8-beta1 无源码，无法追加 AppIntents 快捷指令（AppIntents 必须编入主程序）；无宿主桥类，收藏按钮仅写本地状态、隔空播放无效；底栏圆形封面补丁无法通过二进制注入生效。

### 快捷指令（仅 0.1.7 包）

内置 6 条 App Intents：播放、暂停、播放暂停、播放我喜欢的音乐、播放每日推荐、播放猜你喜欢。

### 其他插件

- 插件收纳：检测更新页显示自带插件真实版本；底栏圆形封面修复。
- 车机播放、圆形封面、CodaTweak、歌词增强（1.76）。
- 不注入：动态封面、自动切歌、音效增强。

### 安装

IPA 未签名，用侧载工具重签后安装；压缩包内同时提供各 dylib、CodaPluginsLiveActivity.appex.zip 与 Metadata.appintents.zip 供单独替换。
