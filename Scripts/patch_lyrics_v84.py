#!/usr/bin/env python3
# v84: 歌词匹配更稳 + 设置页开关修复 + 默认歌词
# v87: 顶部显示真实歌名+歌手；切歌重置歌词缓存查询
import pathlib

def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)

p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")
if "recentCacheEntries" not in s:
    s = rep(s, "        let candidates = candidateFiles()\n", "        if let recent = recentCacheEntries() {\n            cachedPath = recent.path; cachedEntries = recent.entries\n            NSLog(\"[CodaPlugins/LiveActivity] 歌词缓存最近写入命中 file=%@ lines=%lu\", (recent.path as NSString).lastPathComponent, recent.entries.count)\n            return recent.entries\n        }\n        let candidates = candidateFiles()\n", "recent fallback")
    old_var = '''        var titles = [title]
        if let cut = title.range(of: " (") ?? title.range(of: "（") { titles.append(String(title[..<cut.lowerBound])) }
        var artists = [artist]
        for sep in ["、", "/", ",", "&", " feat", " / "] { if let r = artist.range(of: sep) { let first = String(artist[..<r.lowerBound]).trimmingCharacters(in: .whitespaces); if !first.isEmpty { artists.append(first) } } }'''
    new_var = '''        var titles = [title]
        if let cut = title.range(of: " (") ?? title.range(of: "（") { titles.append(String(title[..<cut.lowerBound])) }
        titles.append(title.components(separatedBy: .whitespaces).joined())
        var artists = [artist]
        for sep in [" · ", "·", " - ", "－", "、", "/", ",", "&", " feat", " / "] {
            for part in artist.components(separatedBy: sep) {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { artists.append(trimmed) }
            }
        }
        artists.append(artist.components(separatedBy: .whitespaces).joined())
        artists.append(artist.replacingOccurrences(of: "·", with: " "))
        artists = Array(Set(artists))'''
    s = rep(s, old_var, new_var, "artist variants")
    helper = '''    private func recentCacheEntries() -> (path: String, entries: [CodaLyricEntry])? {
        let now = Date()
        for item in candidateFiles() {
            guard now.timeIntervalSince(item.modified) < 600 else { break }
            if let entries = Self.loadEntries(path: item.path), entries.count >= 2 { return (item.path, entries) }
        }
        return nil
    }
    private func candidateFiles() -> [(path: String, modified: Date)] {'''
    s = rep(s, "    private func candidateFiles() -> [(path: String, modified: Date)] {", helper, "recent helper")
p.write_text(s, encoding="utf-8")

# v87 pre:
if "cachedQuery" not in s if False else False:
    pass
s = p.read_text(encoding="utf-8")
if "cachedQuery" not in s:
    s = rep(s, '    private var cachedTrackKey = ""\n', '    private var cachedTrackKey = ""\n    private var cachedQuery = ""\n', "cachedQuery var")
    s = rep(s, 'func reset() { cachedTrackKey = ""; cachedPath = nil; cachedEntries = [] }', 'func reset() { cachedTrackKey = ""; cachedQuery = ""; cachedPath = nil; cachedEntries = [] }', "reset query")
    s = rep(s, '        if trackKey != cachedTrackKey { reset(); cachedTrackKey = trackKey }\n', '        let queryKey = title + "|" + subtitle\n        if trackKey != cachedTrackKey || queryKey != cachedQuery { reset(); cachedTrackKey = trackKey; cachedQuery = queryKey }\n', "batch query reset")
p.write_text(s, encoding="utf-8")

p = pathlib.Path("Sources/Shelf/CodaPluginShelf.m")
sh = p.read_text(encoding="utf-8")
old_sw = """            [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        }
    } else {
        cell.textLabel.text = @"说明";
        cell.detailTextLabel.text = @"锁屏与灵动岛可分别开关"""
new_sw = """            [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
            toggle.userInteractionEnabled = YES;
            cell.accessoryView = CodaShelfSwitchAccessory(toggle, NO);
        }
    } else {
        cell.textLabel.text = @"说明";
        cell.detailTextLabel.text = @"锁屏与灵动岛可分别开关"""
if old_sw in sh:
    sh = sh.replace(old_sw, new_sw, 1)
sh = sh.replace('seg.selectedSegmentIndex = CodaShelfBool(@"LiveActivityLockScreenLyrics", NO) ? 1 : 0;', 'seg.selectedSegmentIndex = CodaShelfBool(@"LiveActivityLockScreenLyrics", YES) ? 1 : 0;')
p.write_text(sh, encoding="utf-8")

p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")
la = la.replace('return boolValue("LiveActivityLockScreenLyrics") ?? false', 'return boolValue("LiveActivityLockScreenLyrics") ?? true')
if "resolvedSubtitle" not in la:
    old_ts = "        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)\n        let subtitle = rawSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)\n"
    new_ts = """        var resolvedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedSubtitle = rawSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" · ", "·", " - "] {
            if let r = resolvedSubtitle.range(of: sep) {
                let left = resolvedSubtitle[..<r.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                let right = resolvedSubtitle[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty && !right.isEmpty {
                    resolvedTitle = left
                    resolvedSubtitle = right
                    break
                }
            }
        }
        let title = resolvedTitle
        let subtitle = resolvedSubtitle
"""
    la = rep(la, old_ts, new_ts, "title subtitle resolve")
    la = rep(la, 'let trackKey = "\\(album)|\\(Int(duration.rounded()))"', 'let trackKey = "\\(title)|\\(album)|\\(Int(duration.rounded()))"', "trackKey title")
p.write_text(la, encoding="utf-8")
print("lyrics v84+v87 patched")
