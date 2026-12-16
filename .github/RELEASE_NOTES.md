### v2.51 新增

实时活动刷新频率优化（LiveActivity 1.10）：

- 宿主轮询 `MPNowPlayingInfoCenter` 的间隔从 0.5 秒缩短到 0.25 秒，切歌、暂停、收藏等状态变化显示更及时。
- 关键事件（切歌、播放/暂停、收藏、拖动进度、封面变化、时长变化）立即推送，仅保留 0.2 秒最小发送间隔。
- 歌词逐句切换等普通文字更新改为合并 + 0.75 秒限速，只发送最新状态，避免连续几行歌词瞬间打满 ActivityKit 更新预算。
- 去掉 15 秒定时兜底推送（进度条与声纹已由卡片本地 TimelineView 驱动），安静播放时不再消耗更新配额，减少用久后系统停止接收更新的情况。

### v68 已有修复

- 锁屏卡片点歌名/封面/进度条：直接走整卡 `widgetURL(coda-plugins-x://open)`，灵动岛展开态用 `Link`，紧凑态/最小态单独挂 `widgetURL`，点击可拉起宿主 Coda 并进入正在播放页。
- 实时活动收藏联动：扩展发 Darwin 通知，宿主 `CodaLiveActivity.dylib` 接收后调用 `CodaLiveBridge.toggleLike`，真实写入 Coda 的「我喜欢的音乐」，并把真实收藏状态推回卡片。
- 隔空播放：点击走 `coda-plugins-x://airplay` 深链拉起宿主，宿主 `onOpenURL` 延时调用系统播放设备面板（`MPMediaControls`，回退 `AVRoutePickerView`）。

### 底包

- `Coda-0.1.7-Plugins-v69.ipa`：Coda 0.1.7（build 110），官方 v0.1.7 源码编译，含 6 条快捷指令、宿主桥、深链处理，功能完整。
- `Coda-0.1.8-beta1-Plugins-v69.ipa`：基于 0.1.8-beta1 基础包做二进制替换插件。实时活动刷新优化、暂停小圆点、点击跳转可用；因官方无源码，0.1.8 包不含 6 条快捷指令、没有宿主桥和 onOpenURL 补丁（收藏不同步 App、隔空播放不弹面板），底栏圆形封面补丁也无法二进制注入。

### 插件清单

- 实时活动 1.10（刷新频率优化 + 收藏/隔空播放/点击跳转修复）
- 插件收纳、车机播放、圆形封面、CodaTweak、歌词增强（1.76）
- 不注入：动态封面、自动切歌、音效增强

### 安装

IPA 未签名，请用侧载工具重签安装；压缩包内提供各 dylib、CodaPluginsLiveActivity.appex.zip 与 Metadata.appintents.zip 供单独替换。
