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
        /// 当前歌曲封面（64×64 JPEG 的 base64）。空则回退成音符图标。
        public var artworkBase64: String?

        public init(title: String, subtitle: String, isPlaying: Bool, artworkBase64: String? = nil) {
            self.title = title
            self.subtitle = subtitle
            self.isPlaying = isPlaying
            self.artworkBase64 = artworkBase64
        }
    }

    public var appName: String

    public init(appName: String) {
        self.appName = appName
    }
}
