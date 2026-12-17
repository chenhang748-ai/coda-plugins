#!/usr/bin/env python3
# v94: 修复 v93 歌词匹配在主线程反复扫描缓存造成的卡顿与 CPU 99%
import pathlib


def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)


p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")

old_fields = '''    private var cachedPath: String?
    private var cachedEntries: [CodaLyricEntry] = []
    func reset() { cachedTrackKey = ""; cachedQuery = ""; cachedPath = nil; cachedEntries = [] }'''
new_fields = '''    private var cachedPath: String?
    private var cachedEntries: [CodaLyricEntry] = []
    private var searchQuery = ""
    private var exactChecked = false
    private var lineAttempts = 0
    private var metaChecked = false
    func reset() {
        cachedTrackKey = ""; cachedQuery = ""; cachedPath = nil; cachedEntries = []
        searchQuery = ""; exactChecked = false; lineAttempts = 0; metaChecked = false
    }'''
if "private var searchQuery" not in s:
    s = rep(s, old_fields, new_fields, "fields")

start = s.find("    private func currentEntries(")
end = s.find("    private static func seedHash(", start)
if start < 0 or end <= start:
    raise SystemExit("锚点缺失: currentEntries 区间")

new_current = '''    private func currentEntries(title: String, artist: String, currentLine: String, elapsed: Double) -> [CodaLyricEntry] {
        let query = title + "|" + artist
        if query != searchQuery {
            searchQuery = query
            exactChecked = false
            lineAttempts = 0
            metaChecked = false
            cachedPath = nil
            cachedEntries = []
        }
        if let path = cachedPath, !cachedEntries.isEmpty, FileManager.default.fileExists(atPath: path) {
            return cachedEntries
        }
        // 精确哈希缓存每首歌只查一次
        if !exactChecked {
            exactChecked = true
            if let exact = exactCacheEntries(title: title, artist: artist) {
                cachedPath = exact.path; cachedEntries = exact.entries
                NSLog("[CodaPlugins/LiveActivity] 歌词缓存精确命中 file=%@ lines=%lu", (exact.path as NSString).lastPathComponent, exact.entries.count)
                return exact.entries
            }
        }
        let line = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let lineKey = Self.normalize(line)
        // 当前行出现后最多扫描两次；匹配不到就停止，绝不每 0.2 秒重复扫盘
        guard lineKey.count >= 2, lineAttempts < 2 else { return [] }
        lineAttempts += 1

        let candidates = candidateFiles()
        guard !candidates.isEmpty else { return [] }
        let needleHead = String(line.prefix(4))
        let needleTail = String(line.suffix(4))

        var best: (path: String, entries: [CodaLyricEntry], diff: Double)?
        for item in candidates.prefix(40) {
            guard let raw = try? String(contentsOfFile: item.path, encoding: .utf8), raw.count > 20, raw.count < 300_000 else { continue }
            // 先用原文粗筛，绝大多数文件不用解析时间轴
            guard raw.contains(line) || raw.contains(needleHead) || raw.contains(needleTail) else { continue }
            guard let entries = Self.parse(raw), entries.count >= 2 else { continue }
            var foundIndex: Int?
            for (index, entry) in entries.enumerated() {
                let k = Self.normalize(entry.text)
                guard k.count >= 2, k == lineKey || k.contains(lineKey) || lineKey.contains(k) else { continue }
                if foundIndex == nil || abs(entry.time - elapsed) < abs(entries[foundIndex!].time - elapsed) { foundIndex = index }
            }
            guard let idx = foundIndex else { continue }
            let diff = abs(entries[idx].time - elapsed)
            guard diff <= 8.0 else { continue }
            if best == nil || diff < best!.diff { best = (item.path, entries, diff) }
        }
        if let best {
            cachedPath = best.path; cachedEntries = best.entries
            NSLog("[CodaPlugins/LiveActivity] 歌词当前行命中 file=%@ diff=%.2f lines=%lu", (best.path as NSString).lastPathComponent, best.diff, best.entries.count)
            return best.entries
        }

        // 元数据兜底也只做一次，最多看最近 20 个缓存文件
        if !metaChecked {
            metaChecked = true
            let titleKey = Self.normalize(Self.bareTitle(title))
            let artistKey = Self.normalize(Self.artistCore(artist))
            var metaBest: (path: String, entries: [CodaLyricEntry], score: Int)?
            for item in candidates.prefix(20) {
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
        }
        return []
    }
'''
s = s[:start] + new_current + s[end:]
p.write_text(s, encoding="utf-8")
print("v94 patched")
