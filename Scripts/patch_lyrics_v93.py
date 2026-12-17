#!/usr/bin/env python3
# v93: 锁屏歌词按当前播放行/歌曲元数据匹配，禁止按最近写入时间乱套上一首
import pathlib


def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)


p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")
if "import CoreFoundation" not in s:
    s = s.replace("import Foundation\n", "import Foundation\nimport CoreFoundation\n", 1)

old_batch_sig = "func batch(trackKey: String, title: String, subtitle: String, elapsed: Double) -> (times: [Double], texts: [String], base: Int)? {"
new_batch_sig = "func batch(trackKey: String, title: String, subtitle: String, currentLine: String = \"\", elapsed: Double) -> (times: [Double], texts: [String], base: Int)? {"
if "currentLine: String = \"\"" not in s:
    s = rep(s, old_batch_sig, new_batch_sig, "batch signature")

s = s.replace("let entries = currentEntries(title: title, artist: subtitle, elapsed: elapsed)",
              "let entries = currentEntries(title: title, artist: subtitle, currentLine: currentLine, elapsed: elapsed)", 1)

start = s.find("    private func currentEntries(")
end = s.find("    private static func seedHash(", start)
if start < 0 or end <= start:
    raise SystemExit("锚点缺失: currentEntries 区间")

new_current = '''    private func currentEntries(title: String, artist: String, currentLine: String, elapsed: Double) -> [CodaLyricEntry] {
        let lineKey = Self.normalize(currentLine)
        if let path = cachedPath, !cachedEntries.isEmpty, FileManager.default.fileExists(atPath: path) {
            if lineKey.count < 2 || cachedEntries.contains(where: {
                let k = Self.normalize($0.text)
                return k.count >= 2 && (k == lineKey || k.contains(lineKey) || lineKey.contains(k))
            }) {
                return cachedEntries
            }
            cachedPath = nil; cachedEntries = []
        }
        cachedPath = nil; cachedEntries = []
        if let exact = exactCacheEntries(title: title, artist: artist) {
            cachedPath = exact.path; cachedEntries = exact.entries
            NSLog("[CodaPlugins/LiveActivity] 歌词缓存精确命中 file=%@ lines=%lu", (exact.path as NSString).lastPathComponent, exact.entries.count)
            return exact.entries
        }
        let candidates = candidateFiles()
        guard !candidates.isEmpty else { return [] }

        // 1) 用系统当前正在显示的歌词行匹配缓存，并要求时间轴就在当前进度附近，避免套到上一首
        if lineKey.count >= 2 {
            var best: (path: String, entries: [CodaLyricEntry], diff: Double)?
            for item in candidates.prefix(120) {
                guard let entries = Self.loadEntries(path: item.path), entries.count >= 2 else { continue }
                var foundIndex: Int?
                for (index, entry) in entries.enumerated() {
                    let k = Self.normalize(entry.text)
                    guard k.count >= 2, k == lineKey || k.contains(lineKey) || lineKey.contains(k) else { continue }
                    if foundIndex == nil || abs(entry.time - elapsed) < abs(entries[foundIndex!].time - elapsed) { foundIndex = index }
                }
                guard let idx = foundIndex else { continue }
                let diff = abs(entries[idx].time - elapsed)
                guard diff <= 6.0 else { continue }
                if best == nil || diff < best!.diff { best = (item.path, entries, diff) }
            }
            if let best {
                cachedPath = best.path; cachedEntries = best.entries
                NSLog("[CodaPlugins/LiveActivity] 歌词当前行命中 file=%@ diff=%.2f lines=%lu", (best.path as NSString).lastPathComponent, best.diff, best.entries.count)
                return best.entries
            }
        }

        // 2) 再按 LRC 内嵌的歌曲/歌手信息匹配
        let titleKey = Self.normalize(Self.bareTitle(title))
        let artistKey = Self.normalize(Self.artistCore(artist))
        var metaBest: (path: String, entries: [CodaLyricEntry], score: Int)?
        for item in candidates.prefix(120) {
            guard let raw = try? String(contentsOfFile: item.path, encoding: .utf8), raw.count > 20, raw.count < 300_000,
                  let entries = Self.parse(raw), entries.count >= 2 else { continue }
            let normRaw = Self.normalize(raw)
            var score = 0
            if titleKey.count >= 2 && normRaw.contains(titleKey) { score += 6 }
            if artistKey.count >= 2 && normRaw.contains(artistKey) { score += 4 }
            if score > (metaBest?.score ?? 0) { metaBest = (item.path, entries, score) }
        }
        if let best = metaBest, best.score >= 4 {
            cachedPath = best.path; cachedEntries = best.entries
            NSLog("[CodaPlugins/LiveActivity] 歌词元数据命中 score=%d file=%@ lines=%lu", best.score, (best.path as NSString).lastPathComponent, best.entries.count)
            return best.entries
        }
        return []
    }
'''
s = s[:start] + new_current + s[end:]

# 扩展精确缓存搜索目录与歌名/歌手变体
old_dirs = '''    private func exactCacheEntries(title: String, artist: String) -> (path: String, entries: [CodaLyricEntry])? {
        var dirs: [String] = []
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first { dirs.append(docs.appendingPathComponent("lyrics_cache/plugin").path) }
        dirs.append("/var/mobile/Library/CodaLockLyrics/lyrics/plugin")'''
new_dirs = '''    private func exactCacheEntries(title: String, artist: String) -> (path: String, entries: [CodaLyricEntry])? {
        var dirs: [String] = []
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(docs.appendingPathComponent("lyrics_cache/plugin").path)
            dirs.append(docs.appendingPathComponent("lyrics_cache").path)
        }
        dirs.append("/var/mobile/Library/CodaLockLyrics/lyrics/plugin")
        dirs.append("/var/mobile/Library/CodaLockLyrics/lyrics")'''
if "docs.appendingPathComponent(\"lyrics_cache\").path)" not in s.split("private func exactCacheEntries")[1][:800]:
    s = rep(s, old_dirs, new_dirs, "exact dirs")

old_titles = '''        var titles = [title]
        if let cut = title.range(of: " (") ?? title.range(of: "（") { titles.append(String(title[..<cut.lowerBound])) }
        titles.append(title.components(separatedBy: .whitespaces).joined())'''
new_titles = '''        let bare = Self.bareTitle(title)
        var titles = [title, bare, Self.simp(title), Self.simp(bare)]
        titles.append(title.components(separatedBy: .whitespaces).joined())
        titles.append(bare.components(separatedBy: .whitespaces).joined())'''
if "Self.bareTitle(title)" not in s.split("private func exactCacheEntries")[1][:1200]:
    s = rep(s, old_titles, new_titles, "title variants")

old_artists = '''        artists.append(artist.components(separatedBy: .whitespaces).joined())
        artists.append(artist.replacingOccurrences(of: "·", with: " "))
        artists = Array(Set(artists))'''
new_artists = '''        artists.append(artist.components(separatedBy: .whitespaces).joined())
        artists.append(artist.replacingOccurrences(of: "·", with: " "))
        let core = Self.artistCore(artist)
        if !core.isEmpty { artists.append(core) }
        let simpArtist = Self.simp(artist)
        if simpArtist != artist { artists.append(simpArtist) }
        artists = Array(Set(artists))'''
if "Self.artistCore(artist)" not in s.split("private func exactCacheEntries")[1][:1600]:
    s = rep(s, old_artists, new_artists, "artist variants")

# 在 normalize 前增加简繁转换、去括号歌名/歌手工具
old_norm = "    static func normalize(_ text: String) -> String {"
new_norm = '''    static func simp(_ text: String) -> String {
        let m = NSMutableString(string: text)
        CFStringTransform(m, nil, "Hant-Hans" as CFString, false)
        return m as String
    }
    static func bareTitle(_ text: String) -> String {
        var s = Self.simp(text)
        for sep in ["（", "(", "【", "[", " - ", "－"] {
            if let r = s.range(of: sep), r.lowerBound > s.startIndex { s = String(s[..<r.lowerBound]) }
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? text : trimmed
    }
    static func artistCore(_ text: String) -> String {
        var s = Self.simp(text)
        for (open, close) in [("(", ")"), ("（", "）"), ("[", "]"), ("【", "】")] {
            while let l = s.range(of: open), let r = s.range(of: close, range: l.upperBound..<s.endIndex) {
                s.removeSubrange(l.lowerBound..<r.upperBound)
            }
        }
        let seps = ["、", "/", "&", ",", "，", " ", "·", "－", "-"]
        for sep in seps { s = s.replacingOccurrences(of: sep, with: "") }
        return s.lowercased()
    }
    static func normalize(_ text: String) -> String {'''
if "static func bareTitle(" not in s:
    s = rep(s, old_norm, new_norm, "helpers")

p.write_text(s, encoding="utf-8")

# CodaLiveActivity: 把系统当前播放行作为校验线索传给歌词匹配
p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")
old_call = "        let batch = lyricLoader.batch(trackKey: trackKey, title: title, subtitle: shownSubtitle, elapsed: elapsed)"
new_call = '''        let displayLine = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentLine = (displayLine != title && displayLine != subtitle && displayLine != shownSubtitle) ? displayLine : ""
        let batch = lyricLoader.batch(trackKey: trackKey, title: title, subtitle: shownSubtitle, currentLine: currentLine, elapsed: elapsed)'''
if "currentLine: currentLine" not in la:
    la = rep(la, old_call, new_call, "tick batch call")
p.write_text(la, encoding="utf-8")

print("v93 patched")
