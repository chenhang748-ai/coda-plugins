#!/usr/bin/env python3
"""B 版「液态玻璃彩」布局补丁：作用于官方 Coda 0.1.7 源码目录。
- 主题色：网易红 -> 紫粉橙渐变（液态玻璃彩）
- 玻璃面更通透、高光更强
- 封面取色饱和度拉高，背景渐变更浓郁
- 圆角加大（卡片/封面/面板）
官方源码 AGPL-3.0，本补丁同许可证。"""
import pathlib, sys
src = pathlib.Path(sys.argv[1])
def patch(rel, pairs):
    p = src / rel
    t = p.read_text()
    for old, new in pairs:
        if old not in t:
            print(f"WARN not found in {rel}: {old[:60]}")
        t = t.replace(old, new)
    p.write_text(t)
    print("patched", rel)

patch("Sources/Coda/DesignSystem/Theme.swift", [
    ("static let accent = Color(red: 0.925, green: 0.286, blue: 0.286) // #EC4949",
     "static let accent = Color(red: 0.62, green: 0.36, blue: 0.98) // B版紫"),
    ("static let accentDeep = Color(red: 0.788, green: 0.161, blue: 0.161) // #C92929",
     "static let accentDeep = Color(red: 0.98, green: 0.36, blue: 0.62) // B版粉"),
    ("colors: [Color(red: 0.973, green: 0.357, blue: 0.357), accentDeep]",
     "colors: [Color(red: 0.55, green: 0.35, blue: 1.0), Color(red: 0.98, green: 0.40, blue: 0.65), Color(red: 1.0, green: 0.62, blue: 0.35)]"),
    ("static let barMaterial: Material = .regular",
     "static let barMaterial: Material = .ultraThin"),
    ("static let cover: CGFloat = 22", "static let cover: CGFloat = 28"),
    ("static let panel: CGFloat = 20", "static let panel: CGFloat = 26"),
    ("static let large: CGFloat = 12", "static let large: CGFloat = 16"),
])
patch("Sources/Coda/DesignSystem/GlassSurface.swift", [
    ("static let lightFaceOpacity = 0.10", "static let lightFaceOpacity = 0.16"),
    ("static let darkFaceOpacity = 0.14", "static let darkFaceOpacity = 0.20"),
    ("static let lightHighlightOpacity = 0.58", "static let lightHighlightOpacity = 0.75"),
    ("static let darkHighlightOpacity = 0.28", "static let darkHighlightOpacity = 0.45"),
])
patch("Sources/Coda/DesignSystem/ArtworkPalette.swift", [
    ("let saturation = min(satSum / weightSum * 1.15, 0.72)",
     "let saturation = min(satSum / weightSum * 1.45, 0.88)"),
    ("saturation: min(saturation * 1.1, 0.8)",
     "saturation: min(saturation * 1.15, 0.92)"),
])
print("B liquid glass patch done")
