import ActivityKit
import Foundation

@available(iOS 16.2, *)
public struct CodaPluginsActivityAttributesV2: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var title: String
        public var subtitle: String
        public var isPlaying: Bool
        public var artworkBase64: String?
        public var duration: Double
        public var elapsed: Double
        public var timestamp: Date
        public var wavePhase: Int
        public var isLoved: Bool?
        public var lyricTimes: [Double]?
        public var lyricTexts: [String]?
        public var waveLevels: [Double]?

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
                    lyricTexts: [String]? = nil,
                    waveLevels: [Double]? = nil) {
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
            self.waveLevels = waveLevels
        }
    }

    public var appName: String
    public init(appName: String) { self.appName = appName }
}
