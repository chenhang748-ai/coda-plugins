import Foundation

struct CodaLyricEntry {
    let time: Double
    let text: String
}

/// 从歌词插件写出的 LRC 缓存里取当前歌曲的歌词时间轴，
/// 每次把连续一小段（约 6 句）随 Live Activity 状态一起发给卡片，
/// 卡片本地按时间换算当前句，避免每换一句就调一次 ActivityKit.update 被系统限流。
final class CodaLyricBatchLoader {
    private var cachedTrackKey = ""
    private var cachedPath: String?
    private var cachedEntries: [CodaLyricEntry] = []

    private let blockSize = 6

    func reset() {
        cachedTrackKey = ""
        cachedPath = nil
        cachedEntries = []
    }

    /// 返回当前歌曲的一段歌词（时间 + 文本）。找不到可信缓存时返回 nil。
    func batch(trackKey: String, title: String, subtitle: String, elapsed: Double) -> (times: [Double], texts: [String])? {
        if trackKey != cachedTrackKey {
            reset()
            cachedTrackKey = trackKey
        }
        let entries = currentEntries(title: title, elapsed: elapsed)
        guard entries.count >= 2 else { return nil }

        var active = -1
        for (index, entry) in entries.enumerated() {
            if entry.time <= elapsed + 0.15 { active = index } else { break }
        }
        let start = active >= 0 ? (active / blockSize) * blockSize : 0
        let end = min(entries.count, start + blockSize + 2)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text })
    }

    // MARK: - 找缓存文件

    private func currentEntries(title: String, elapsed: Double) -> [CodaLyricEntry] {
        if let path = cachedPath, !cachedEntries.isEmpty, FileManager.default.fileExists(atPath: path) {
            return cachedEntries
        }
        cachedPath = nil
        cachedEntries = []
        let candidates = candidateFiles()
        guard !candidates.isEmpty else { return [] }
        let titleKey = Self.normalize(title)

        var best: (path: String, entries: [CodaLyricEntry], score: Int)?
        for item in candidates.prefix(80) {
            guard let entries = Self.loadEntries(path: item.path), entries.count >= 2 else { continue }
            var active = -1
            for (index, entry) in entries.enumerated() {
                if entry.time <= elapsed + 0.6 { active = index } else { break }
            }
            var score = 0
            if titleKey.count >= 1 {
                if active >= 0 {
                    let target = Self.normalize(entries[active].text)
                    if target == titleKey || target.contains(titleKey) || titleKey.contains(target) {
                        score = 3
                    }
                }
                for delta in [-1, 1] {
                    let idx = active + delta
                    if idx >= 0, idx < entries.count {
                        let target = Self.normalize(entries[idx].text)
                        if target == titleKey || target.contains(titleKey) || titleKey.contains(target) {
                            score = max(score, 2)
                        }
                    }
                }
            }
            // 前奏期：歌词还没开始滚，标题还是真歌名；只有最近几秒刚写入的缓存才认。
            let age = Date().timeIntervalSince(item.modified)
            if score == 0, age < 12, elapsed <= max(entries.first?.time ?? 0, 10) + 3 {
                score = 1
            }
            if score > (best?.score ?? 0) {
                best = (item.path, entries, score)
            }
        }
        if let best {
            cachedPath = best.path
            cachedEntries = best.entries
            NSLog("[CodaPlugins/LiveActivity] 歌词缓存命中 score=%d file=%@ lines=%lu",
                  best.score, (best.path as NSString).lastPathComponent, (unsigned long)best.entries.count)
            return best.entries
        }
        return []
    }

    private func candidateFiles() -> [(path: String, modified: Date)] {
        var dirs: [String] = []
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(docs.appendingPathComponent("lyrics_cache/plugin").path)
            dirs.append(docs.appendingPathComponent("lyrics_cache").path)
        }
        dirs.append("/var/mobile/Library/CodaLockLyrics/lyrics/plugin")
        dirs.append("/var/mobile/Library/CodaLockLyrics/lyrics")

        let fm = FileManager.default
        var result: [(path: String, modified: Date)] = []
        var seen = Set<String>()
        for dir in dirs {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in names where name.hasSuffix(".lrc") {
                let path = (dir as NSString).appendingPathComponent(name)
                if !seen.insert(path).inserted { continue }
                let attrs = try? fm.attributesOfItem(atPath: path)
                let modified = (attrs?[.modificationDate] as? Date) ?? .distantPast
                result.append((path, modified))
            }
        }
        return result.sorted { $0.modified > $1.modified }
    }

    // MARK: - 解析 LRC

    private static let timeRegex = try! NSRegularExpression(
        pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[\\.:](\\d{1,3}))?\\]", options: [])

    static func loadEntries(path: String) -> [CodaLyricEntry]? {
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8),
              raw.count > 20, raw.count < 300_000 else { return nil }
        return parse(raw)
    }

    static func parse(_ raw: String) -> [CodaLyricEntry]? {
        var merged: [Int: String] = [:]
        for line in raw.components(separatedBy: .newlines) {
            let ns = line as NSString
            let matches = timeRegex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let textStart = last.range.location + last.range.length
            guard textStart <= ns.length else { continue }
            let text = ns.substring(from: textStart).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            for match in matches {
                guard match.numberOfRanges >= 3,
                      let min = Double(ns.substring(with: match.range(at: 1))),
                      let sec = Double(ns.substring(with: match.range(at: 2))) else { continue }
                var frac = 0.0
                if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                    let digits = ns.substring(with: match.range(at: 3))
                    if let v = Double(digits) {
                        if digits.count == 1 { frac = v / 10 }
                        else if digits.count == 2 { frac = v / 100 }
                        else { frac = v / 1000 }
                    }
                }
                let t = min * 60 + sec + frac
                let ms = Int((t * 1000).rounded())
                if merged[ms] == nil { merged[ms] = text }
            }
        }
        guard merged.count >= 2 else { return nil }
        return merged.keys.sorted().map { key in
            CodaLyricEntry(time: Double(key) / 1000.0, text: merged[key] ?? "")
        }
    }

    static func normalize(_ text: String) -> String {
        let dropped = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)
        return text.components(separatedBy: dropped).joined().lowercased()
    }
}
