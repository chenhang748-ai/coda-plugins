#!/usr/bin/env python3
# v90: 5行窗口稳定不逐句重排，修复更新歌词时闪一下
import pathlib

def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)

p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
s = p.read_text(encoding="utf-8")
if "windowStart" not in s:
    s = rep(s, '    private var cachedTrackKey = ""\n', '    private var cachedTrackKey = ""\n    private var windowStart = -1\n    private var windowTrackKey = ""\n', "window vars")
    old = '''        let start = active >= 0 ? max(0, active - 1) : 0
        let end = min(entries.count, start + 3)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)'''
    new = '''        if windowTrackKey != trackKey { windowTrackKey = trackKey; windowStart = -1 }
        let maxStart = max(0, entries.count - 5)
        if windowStart < 0 || windowStart > maxStart || (active >= 0 && (active < windowStart + 2 || active > windowStart + 3)) {
            windowStart = active >= 0 ? max(0, min(active - 2, maxStart)) : 0
        }
        let start = windowStart
        let end = min(entries.count, start + 5)
        guard start < end else { return nil }
        let slice = Array(entries[start..<end])
        return (slice.map { $0.time }, slice.map { $0.text }, start)'''
    s = rep(s, old, new, "stable window")
p.write_text(s, encoding="utf-8")
print("lyrics v90 patched")
