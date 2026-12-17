#!/usr/bin/env python3
# v83: 歌词卡片标题/歌手、连续上滑、声纹0.1s、单独导入版本号
import pathlib, re

def rep(text, old, new, label):
    if old not in text:
        raise SystemExit("锚点缺失: " + label)
    return text.replace(old, new, 1)

p = pathlib.Path("Sources/LiveActivity/CodaPluginsActivityAttributes.swift")
a = p.read_text(encoding="utf-8")
if "lyricBase" not in a:
    a = rep(a, "        public var lyricIndex: Int?\n", "        public var lyricIndex: Int?\n        public var lyricBase: Int?\n", "attr base field")
    a = rep(a, "                    lyricIndex: Int? = nil,\n", "                    lyricIndex: Int? = nil,\n                    lyricBase: Int? = nil,\n", "attr base init")
    a = rep(a, "            self.lyricIndex = lyricIndex\n", "            self.lyricIndex = lyricIndex\n            self.lyricBase = lyricBase\n", "attr base assign")
p.write_text(a, encoding="utf-8")

p = pathlib.Path("Sources/LiveActivity/CodaLyricBatch.swift")
lb = p.read_text(encoding="utf-8")
if "base: Int" not in lb:
    lb = rep(lb, "-> (times: [Double], texts: [String])?", "-> (times: [Double], texts: [String], base: Int)?", "loader sig")
    lb = rep(lb, "return (slice.map { $0.time }, slice.map { $0.text })", "return (slice.map { $0.time }, slice.map { $0.text }, start)", "loader base")
p.write_text(lb, encoding="utf-8")

p = pathlib.Path("Sources/LiveActivity/CodaLiveActivity.swift")
la = p.read_text(encoding="utf-8")
if "currentLyricBase" not in la:
    la = rep(la, "    private var queuedLyricIndex: Int?\n", "    private var queuedLyricIndex: Int?\n    private var currentLyricBase: Int?\n", "la var")
    la = rep(la, "        currentLyricTexts = batch?.texts\n", "        currentLyricTexts = batch?.texts\n        currentLyricBase = batch?.base\n", "la assign")
    la = rep(la, "            currentLyricIndex = nil\n            queuedLyricIndex = nil\n", "            currentLyricIndex = nil\n            queuedLyricIndex = nil\n            currentLyricBase = nil\n", "la track reset")
    la = rep(la, "        currentLyricIndex = nil\n        queuedLyricIndex = nil\n        artworkReady = false", "        currentLyricIndex = nil\n        queuedLyricIndex = nil\n        currentLyricBase = nil\n        artworkReady = false", "la end reset")
    la = rep(la, "lyricIndex: currentLyricIndex, showLockScreen:", "lyricIndex: currentLyricIndex, lyricBase: currentLyricBase, showLockScreen:", "la state")
if "withTimeInterval: 0.1" not in la:
    la = rep(la, "withTimeInterval: 0.3", "withTimeInterval: 0.1", "timer 0.1")
if "waveInterval >= 0.1" not in la:
    la = rep(la, "waveInterval >= 0.3 && (waveMoved || waveInterval >= 0.75)", "waveInterval >= 0.1 && (waveMoved || waveInterval >= 0.3)", "wave due 0.1")
if "minGap: TimeInterval = 0.1" not in la:
    la = rep(la, "let minGap: TimeInterval = self.pendingCritical ? 0.15 : 0.3", "let minGap: TimeInterval = 0.1", "minGap 0.1")
p.write_text(la, encoding="utf-8")

p = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = p.read_text(encoding="utf-8")
if "ArtworkBox(base64: state.artworkBase64, size: 28)" not in w:
    new_hdr = """                ArtworkBox(base64: state.artworkBase64, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(state.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)"""
    w, n = re.subn(r"                ArtworkBox\(base64: state\.artworkBase64, size: 22\)\n                Text\(state\.title\)[^\n]*\n                Spacer\(minLength: 4\)", new_hdr, w, count=1)
    if n != 1:
        raise SystemExit("锚点缺失: widget header")
    w = rep(w, "return LyricRow(index: i, text: texts[i], isCurrent: offset == 0)", "return LyricRow(index: (state.lyricBase ?? 0) + i, text: texts[i], isCurrent: offset == 0)", "widget row index")
    w = rep(w, ".animation(state.isPlaying ? .easeInOut(duration: 0.35) : nil, value: currentIndex)", ".animation(state.isPlaying ? .easeInOut(duration: 0.45) : nil, value: (state.lyricBase ?? 0) + currentIndex)", "widget animation value")
    w = rep(w, '    var id: String { "\\(index)-\\(text)" }', "    var id: Int { index }", "widget row id")
p.write_text(w, encoding="utf-8")

p = pathlib.Path("Sources/Shelf/CodaPluginShelf.m")
sh = p.read_text(encoding="utf-8")
sh, n = re.subn(r'CodaShelfVersionOrUnknown\(CodaShelfVersionAfterToken\(CodaShelfBinaryData\(@"([^"]+)"\), @"([^"]+)"\)\)', r'CodaShelfVersionOrUnknown(CodaShelfReadVersion(@"\1", @"\2"))', sh)
if n > 0:
    print("shelf version readers switched: %d" % n)
p.write_text(sh, encoding="utf-8")
exec(open("Scripts/patch_lyrics_v90.py", encoding="utf-8").read())
print("lyrics v83 patched")