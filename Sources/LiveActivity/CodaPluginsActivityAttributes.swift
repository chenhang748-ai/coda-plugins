import ActivityKit
import Foundation

/// 灵动岛 / 锁屏卡片的共享数据结构。
///
/// ⚠️ 这个文件会被编进两个 target：宿主 dylib 和 Widget 扩展。
/// 两边的 module name 必须一致（本工程都叫 CodaPluginsLiveActivity），
/// 否则 ActivityKit 会认为是两个不同的 Attributes 类型，卡片不会渲染。
@available(iOS 16.2, *)
public struct CodaPluginsActivityAttributesV2: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// 第一行：歌名（Coda 会把锁屏歌词写进 now-playing 的 title，这里跟着走）。
        public var title: String
        /// 第二行：歌手。
        public var subtitle: String
        /// 是否正在播放，用来切换右侧波形 / 暂停图标。
        public var isPlaying: Bool
        /// 当前歌曲封面（小 JPEG 的 base64）。空则回退成音符图标。
        public var artworkBase64: String?
        /// 歌曲总长度（秒），0 表示未知，进度条不显示。
        public var duration: Double
        /// 生成这条状态时的播放位置（秒），配合 duration 让系统自己推进进度条。
        public var elapsed: Double
        /// 生成这条状态的时间点，用来把 elapsed 换算成绝对时间。
        public var timestamp: Date
        /// 声纹柱动画相位：宿主播放时每秒 +1，卡片按相位换柱高，看起来像跟着音乐跳。
        public var wavePhase: Int
        /// 收藏星标状态（可空以便旧活动状态解码）。
        public var isLoved: Bool?
        /// 本批歌词各句的起始时间（秒）与文本；卡片本地按进度切句，减少 ActivityKit 更新次数。
        public var lyricTimes: [Double]?
        public var lyricTexts: [String]?

        public init(title: String,
                    subtitle: String,
                    isPlaying: Bool,
                    artworkBase64: String? = nil,
                    duration: Double = 0,
                    elapsed: Double = 0,
                    timestamp: Date = Date(),
                    wavePhase: Int = 0,
                    isLoved: Bool = false,
                    lyricTimes: [Double]? = nil,
                    lyricTexts: [String]? = nil) {
            self.title = title
            self.subtitle = subtitle
            self.isPlaying = isPlaying
            self.artworkBase64 = artworkBase64
            self.duration = duration
            self.elapsed = elapsed
            self.timestamp = timestamp
            self.wavePhase = wavePhase
            self.isLoved = isLoved
            self.lyricTimes = lyricTimes
            self.lyricTexts = lyricTexts
        }
    }

    public var appName: String

    public init(appName: String) {
        self.appName = appName
    }
}
