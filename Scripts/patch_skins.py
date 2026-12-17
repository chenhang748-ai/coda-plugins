#!/usr/bin/env python3
"""主题皮肤系统补丁：作用于官方 Coda 0.1.7 源码目录。"""
import pathlib, shutil, sys
src = pathlib.Path(sys.argv[1])
def patch(rel, pairs):
    p = src / rel; t = p.read_text()
    for old, new in pairs:
        if old not in t: print(f"WARN not found in {rel}: {old[:70]}")
        t = t.replace(old, new)
    p.write_text(t); print("patched", rel)

# 1. 写入皮肤系统文件
shutil.copy(pathlib.Path(__file__).parent / "skins" / "SkinTheme.swift",
            src / "Sources/Coda/DesignSystem/SkinTheme.swift")
print("SkinTheme.swift installed")

# 2. Theme 改为读当前皮肤（首页皮肤为全局基准）
patch("Sources/Coda/DesignSystem/Theme.swift", [
    ("static let accent = Color(red: 0.925, green: 0.286, blue: 0.286) // #EC4949",
     "static var accent: Color { SkinStore.shared.current.accent }"),
    ("static let accentDeep = Color(red: 0.788, green: 0.161, blue: 0.161) // #C92929",
     "static var accentDeep: Color { SkinStore.shared.current.deep }"),
    ("static let barMaterial: Material = .regular",
     "static var barMaterial: Material { SkinStore.shared.current.barMaterial }"),
    ("""    static let accentGradient = LinearGradient(
        colors: [Color(red: 0.973, green: 0.357, blue: 0.357), accentDeep],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )""",
     """    static var accentGradient: LinearGradient {
        LinearGradient(colors: SkinStore.shared.current.gradient,
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }"""),
    ("static let large: CGFloat = 12", "static var large: CGFloat { SkinStore.shared.current.largeRadius }"),
    ("static let cover: CGFloat = 22", "static var cover: CGFloat { SkinStore.shared.current.coverRadius }"),
    ("static let panel: CGFloat = 20", "static var panel: CGFloat { SkinStore.shared.current.panelRadius }"),
])
# 3. 玻璃透明度跟随皮肤
patch("Sources/Coda/DesignSystem/GlassSurface.swift", [
    ("static let lightFaceOpacity = 0.10", "static var lightFaceOpacity: Double { SkinStore.shared.current.glassFace }"),
    ("static let darkFaceOpacity = 0.14", "static var darkFaceOpacity: Double { SkinStore.shared.current.glassFace }"),
    ("static let lightHighlightOpacity = 0.58", "static var lightHighlightOpacity: Double { SkinStore.shared.current.glassHighlight }"),
    ("static let darkHighlightOpacity = 0.28", "static var darkHighlightOpacity: Double { SkinStore.shared.current.glassHighlight }"),
])
# 4. 封面取色更浓郁
patch("Sources/Coda/DesignSystem/ArtworkPalette.swift", [
    ("let saturation = min(satSum / weightSum * 1.15, 0.72)",
     "let saturation = min(satSum / weightSum * 1.45, 0.88)"),
])
# 5. 设置页入口
patch("Sources/Coda/Features/Pages/SettingsView.swift", [
    ("    case general\n", "    case general\n    case skins\n"),
    ('SettingsPageLink(page: .general, title: "通用", systemImage: "gearshape")',
     'SettingsPageLink(page: .general, title: "通用", systemImage: "gearshape")\n                SettingsPageLink(page: .skins, title: "主题皮肤", systemImage: "paintpalette")'),
    ("        case .general: GeneralSettingsPage()\n",
     "        case .general: GeneralSettingsPage()\n        case .skins: SkinSettingsPage()\n"),
])

# 6. 根视图观察皮肤变化，切换即时生效（重建视图树）
patch("Sources/Coda/Features/IOSMainWindow.swift", [
    ("public struct IOSMainWindow: View {\n    @Environment(\\.scenePhase) private var scenePhase",
     "public struct IOSMainWindow: View {\n    @ObservedObject private var skins = SkinStore.shared\n    @Environment(\\.scenePhase) private var scenePhase"),
    ("        presentationRoot\n",
     "        presentationRoot.id(skins.version)\n"),
])
print("skins patch done")
