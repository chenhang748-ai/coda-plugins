#!/usr/bin/env python3
# v96: 实时活动歌词
# 1) 直接读取 0.1.7 宿主导出的原生歌词 coda_native.json（不依赖歌词增强插件缓存）
# 2) 切歌后立即用元数据匹配已有缓存，不等系统吐出当前歌词行
# 3) 没有缓存时，用系统正在显示的歌词行按时间累积成时间轴兜底
import pathlib

def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)

p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")

if "nativeCacheEntries" not in s:
    old_props = """    private var exactChecked = false
    private var lineAttempts = 0
    private var metaChecked = false
    func reset() {
        cachedTrackKey = ""; cachedQuery = ""; cachedPath = nil; cachedEntries = []
        searchQuery = ""; exactChecked = false; lineAttempts = 0; metaChecked = false
    }"""
    new_props = """    private var exactChecked = false
    private var lineAttempts = 0
    private var metaChecked = false
    private var nativeMtime: Date?
    private var observed: [(time: Double, text: String)] = []
    func reset() {
        cachedTrackKey = ""; cachedQuery = ""; cachedPath = nil; cachedEntries = []
        searchQuery = ""; exactChecked = false; lineAttempts = 0; metaChecked = false
        nativeMtime = nil; observed = []
    }"""
    s = rep(s, old_props, new_props, "loader props/state")

    start = s.find("    private func currentEntries(")
    end = s.find("    private static func seedHash(", start)
    if start < 0 or end <= start:
        raise SystemExit("锚点缺失: currentEntries 区间")

    new_current = r'''    private func recordObserved(line: String, elapsed: Double) {
        guard elapsed.isFinite else { return }
        if let last = observed.last, last.text == line {
            return
        }
        if let last = observed.last, elapsed + 1.5 < last.time {
            observed.removeAll()
        }
        observed.append((time: elapsed, text: line))
        if observed.count > 240 { observed = Array(observed.suffix(240)) }
    }

    private func observedEntries() -> [CodaLyricEntry] {
        guard observed.count >= 2 else { return [] }
        return observed.sorted { $0.time < $1.time }.map { CodaLyricEntry(time: $0.time, text: $0.text) }
    }

    private func currentEntries(title: String, artist: String, currentLine: String, elapsed: Double) -> [CodaLyricEntry] {
        let query = title + "|" + artist
        if query != searchQuery {
            searchQuery = query
            exactChecked = false
            lineAttempts = 0
            metaChecked = false
            cachedPath = nil
            cachedEntries = []
            nativeMtime = nil
            observed = []
        }
        if let path = cachedPath, !cachedEntries.isEmpty, FileManager.default.fileExists(atPath: path) {
            return cachedEntries
        }
        cachedPath = nil; cachedEntries = []

        // 0) 宿主原生导出的完整歌词（0.1.7 源码补丁写入），切歌后歌词一加载就能立刻显示
        if let native = nativeCacheEntries(title: title, artist: artist) {
            cachedPath = native.path; cachedEntries = native.entries
            NSLog("[CodaPlugins/LiveActivity] 歌词原生命中 lines=%lu", native.entries.count)
            return native.entries
        }

        // 1) 歌词增强插件/旧锁屏插件的哈希缓存，每首歌只查一次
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
        if lineKey.count >= 2 {
            recordObserved(line: line, elapsed: elapsed)
        }

        let candidates = candidateFiles()

        // 2) 用系统当前显示的歌词行匹配缓存，最多扫两次，避免主线程卡顿
        if lineKey.count >= 2, lineAttempts < 2, !candidates.isEmpty {
            lineAttempts += 1
            let needleHead = String(line.prefix(4))
            let needleTail = String(line.suffix(4))
            var best: (path: String, entries: [CodaLyricEntry], diff: Double)?
            for item in candidates.prefix(40) {
                guard let raw = try? String(contentsOfFile: item.path, encoding: .utf8), raw.count > 20, raw.count < 300_000 else { continue }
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
        }

        // 3) 元数据兜底：切歌后当前歌词行还没出现时也要立刻匹配，不能等第一句歌词时间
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

        // 4) 完全没缓存时，把系统逐句吐出的歌词按进度累积成时间轴（0.1.8 原生锁屏歌词也能用）
        let seen = observedEntries()
        if !seen.isEmpty { return seen }
        return []
    }

    private func nativeCacheEntries(title: String, artist: String) -> (path: String, entries: [CodaLyricEntry])? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let path = docs.appendingPathComponent("lyrics_cache/coda_native.json").path
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path), let mtime = attrs[.modificationDate] as? Date else { return nil }
        if let old = nativeMtime, old == mtime { return nil }
        nativeMtime = mtime
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let jTitle = obj["title"] as? String,
              let rawLines = obj["lines"] as? [[String: Any]], rawLines.count >= 2 else { return nil }
        let jArtist = (obj["artist"] as? String) ?? ""
        let t1 = Self.normalize(Self.bareTitle(title))
        let t2 = Self.normalize(Self.bareTitle(jTitle))
        guard t1.count >= 1, t2.count >= 1, t1 == t2 || t1.contains(t2) || t2.contains(t1) else { return nil }
        let a1 = Self.normalize(Self.artistCore(artist))
        let a2 = Self.normalize(Self.artistCore(jArtist))
        if a1.count >= 1 && a2.count >= 1 && !(a1 == a2 || a1.contains(a2) || a2.contains(a1)) { return nil }
        var entries: [CodaLyricEntry] = []
        for item in rawLines {
            guard let t = (item["t"] as? NSNumber)?.doubleValue, let text = item["x"] as? String else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            entries.append(CodaLyricEntry(time: t, text: trimmed))
        }
        guard entries.count >= 2 else { return nil }
        entries.sort { $0.time < $1.time }
        return (path, entries)
    }
'''
    s = s[:start] + new_current + s[end:]

p.write_text(s, encoding="utf-8")

la = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
t = la.read_text(encoding="utf-8")
t = t.replace('CodaVer|LiveActivity|1.16', 'CodaVer|LiveActivity|1.17')
la.write_text(t, encoding="utf-8")
print("v96 lyrics patched")
