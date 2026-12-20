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

# 7. 皮肤完整生效：背景/卡片/底栏/玻璃/播放页（修复只有字体色变）
# 7a. LikedMusic 页面色全部改为皮肤混色（首页/详情/表单/列表共用）
patch("Sources/Coda/DesignSystem/Theme.swift", [
    ("""        static func background(_ scheme: ColorScheme) -> Color {
            #if os(iOS)
            return Color(uiColor: .systemBackground)
            #else
            return groupedBackground(scheme)
            #endif
        }""",
     """        static func background(_ scheme: ColorScheme) -> Color {
            SkinStore.shared.current.pageColor(dark: scheme == .dark)
        }"""),
    ("""        static func groupedBackground(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(white: 0.063) : Color(red: 0.95, green: 0.95, blue: 0.965)
        }""",
     """        static func groupedBackground(_ scheme: ColorScheme) -> Color {
            SkinStore.shared.current.groupedColor(dark: scheme == .dark)
        }"""),
    ("""        static func surface(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(red: 0.106, green: 0.106, blue: 0.118) : .white
        }""",
     """        static func surface(_ scheme: ColorScheme) -> Color {
            SkinStore.shared.current.surfaceColor(dark: scheme == .dark)
        }"""),
    ("""        static func selection(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(red: 0.18, green: 0.12, blue: 0.12) : Color(red: 0.99, green: 0.94, blue: 0.94)
        }""",
     """        static func selection(_ scheme: ColorScheme) -> Color {
            SkinStore.shared.current.selectionColor(dark: scheme == .dark)
        }"""),
    ("""        static func accent(_ scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(red: 1, green: 0.43, blue: 0.38) : Color(red: 0.81, green: 0.19, blue: 0.16)
        }""",
     """        static func accent(_ scheme: ColorScheme) -> Color {
            SkinStore.shared.current.accent
        }"""),
    # 原生液态玻璃带皮肤 tint（iOS 26+ 底栏/悬浮按钮/卡片玻璃）
    ("content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)",
     "content.glassEffect((interactive ? Glass.regular.interactive() : Glass.regular).tint(SkinStore.shared.current.accent.opacity(0.38)), in: shape)"),
])
# 7b. 首页背景换皮肤渐变
patch("Sources/Coda/Features/Home/AggregateHomeView.swift", [
    (".background(Theme.LikedMusic.background(colorScheme))",
     ".background(SkinBackdrop())"),
])
# 7c. 根视图 + 每个 tab 根页面铺皮肤背景；原生底栏带皮肤色
patch("Sources/Coda/Features/IOSMainWindow.swift", [
    ("        presentationRoot.id(skins.version)\n",
     "        presentationRoot.id(skins.version)\n            .background(SkinBackdrop())\n"),
    ("""        NavigationStack(path: binding(for: tab)) {
            content()
                .appDestinations()
        }""",
     """        NavigationStack(path: binding(for: tab)) {
            content()
                .background(SkinBackdrop())
                .appDestinations()
        }"""),
])
# 7d. 旧玻璃面带皮肤色（iOS 26 以下底栏/悬浮面）
patch("Sources/Coda/DesignSystem/GlassSurface.swift", [
    ("""                shape.fill((dark ? Color.black : .white)
                    .opacity(GlassSurfaceStyle.faceOpacity(dark: dark)))""",
     """                shape.fill(SkinStore.shared.current.accent
                    .opacity(GlassSurfaceStyle.faceOpacity(dark: dark) + 0.18))"""),
    ("""                shape.fill(LinearGradient(
                    colors: [.white.opacity(dark ? 0.07 : 0.18), .white.opacity(0.01),
                             .black.opacity(dark ? 0.06 : 0.02)],""",
     """                shape.fill(LinearGradient(
                    colors: SkinStore.shared.current.gradient.map { $0.opacity(dark ? 0.28 : 0.38) },"""),
])
# 7e. 播放页/歌词页：流体背景上叠皮肤渐变（播放页皮肤单独选）
patch("Sources/Coda/Features/Player/NowPlayingView.swift", [
    ("""        return NowPlayingFluidBackground(artwork: artworkImage, artworkKey: player.currentTrack?.album.picUrl,
                                         colors: colors, playing: player.isPlaying && !immersive)
            .environment(\\.colorScheme, backgroundColorScheme)""",
     """        return NowPlayingFluidBackground(artwork: artworkImage, artworkKey: player.currentTrack?.album.picUrl,
                                         colors: colors, playing: player.isPlaying && !immersive)
            .overlay {
                LinearGradient(colors: SkinStore.shared.skin(.player).gradient,
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(0.42)
                    .allowsHitTesting(false)
            }
            .environment(\\.colorScheme, backgroundColorScheme)"""),
])
# 7f. 灰色面（搜索框/胶囊/卡片底）换皮肤色：全局替换常用灰阶填充
import re as _re
for _rel in [
    "Sources/Coda/Features/Pages/SearchView.swift",
    "Sources/Coda/Features/Pages/CollectionsView.swift",
    "Sources/Coda/DesignSystem/Cards.swift",
    "Sources/Coda/DesignSystem/Components.swift",
    "Sources/Coda/Features/GlassTabBar.swift",
]:
    _p = src / _rel
    if not _p.exists():
        print("WARN missing", _rel); continue
    _t = _p.read_text()
    # 注意顺序：必须先处理 Color.primary，否则先替换 .primary 会生成 ColorSkinStore
    _t2 = _t.replace("Color.primary.opacity(0.06)", "SkinStore.shared.current.accent.opacity(0.18)")
    _t2 = _t2.replace("Color.primary.opacity(0.08)", "SkinStore.shared.current.accent.opacity(0.35)")
    _t2 = _re.sub(r"(?<![\w.])\.primary\.opacity\(0\.06\)",
                  "SkinStore.shared.current.accent.opacity(0.18)", _t2)
    _t2 = _re.sub(r"(?<![\w.])\.primary\.opacity\(0\.08\)",
                  "SkinStore.shared.current.accent.opacity(0.35)", _t2)
    if _t2 != _t:
        _p.write_text(_t2); print("skin-tinted surfaces", _rel)
# 7g. 设置表单透出皮肤背景
patch("Sources/Coda/Features/Shared/PageFormStyle.swift", [
    ("""        if UIDevice.current.userInterfaceIdiom == .pad {
            content
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        } else {
            content.formStyle(.grouped)
        }""",
     """        content
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(SkinBackdrop())"""),
    ("content.listRowBackground(Color(uiColor: .secondarySystemBackground))",
     "content.listRowBackground(SkinStore.shared.current.surfaceColor(dark: false).opacity(0.85))"),
])
print("skins full-effect patch done")

# 8. v3 真机反馈优化
# 8a. 标题栏断层：页面背景统一皮肤渐变并铺满安全区（原浅色实色只铺安全区内，顶部露深色）
patch("Sources/Coda/Features/Detail/DetailArtworkBackground.swift", [
    ("""                } else {
                    Theme.LikedMusic.background(systemScheme)
                }""",
     """                } else {
                    SkinBackdrop()
                }"""),
])
# 探索页同样铺皮肤背景
patch("Sources/Coda/Features/Pages/SearchView.swift", [
    ("""                PlayerClearanceSpacer()
            }
            .appTabRootTitleLift()""",
     """                PlayerClearanceSpacer()
            }
            .background(SkinBackdrop())
            .appTabRootTitleLift()"""),
    # 探索顶部加爱听直达
    ("""                } else {
                    // 探索 has no separate 精选 page in any layout: browse here.
                    ExploreShelves()
                }""",
     """                } else {
                    SkinQuickRow()
                    // 探索 has no separate 精选 page in any layout: browse here.
                    ExploreShelves()
                }"""),
])
# 首页顶部加爱听直达（精选推荐之前）；锚点插入后仍存在，二次运行靠守卫防重复
_home = src / "Sources/Coda/Features/Home/AggregateHomeView.swift"
if "SkinGreetingHeader" not in _home.read_text():
    patch("Sources/Coda/Features/Home/AggregateHomeView.swift", [
    ("""                        AggregateFeaturedRow(slots: slots, resetKey: providerKey)""",
     """                        SkinGreetingHeader()
                            .pageSection(kind: "home-greeting", estimatedHeight: 116)
                        SkinQuickRow()
                            .pageSection(kind: "home-quick", estimatedHeight: 196)
                        AggregateFeaturedRow(slots: slots, resetKey: providerKey)"""),
])
# 8b. 歌单卡平台标识：徽章带平台名，标题下加平台行
patch("Sources/Coda/DesignSystem/Components.swift", [
    ("""        CoverBadge {
            PlatformMark(provider: provider, size: 11)
        } text: {
            Text(text)
        }""",
     """        CoverBadge {
            PlatformMark(provider: provider, size: 11)
        } text: {
            Text("\\(provider.shortName) · \\(text)")
        }"""),
])
patch("Sources/Coda/Features/Home/HomeView.swift", [
    ("""                    } else if let badge {
                        CoverPlatformMarks(providers: [badge])
                    }""",
     """                    } else if let badge {
                        CoverInfoBadge(provider: badge, text: "")
                            .padding(Theme.Spacing.small)
                    }"""),
    ("""            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(Theme.Typography.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .modifier(CoverCardWidth(size: flexibleWidth ? nil : size))
            }""",
     """            if let badge {
                HStack(spacing: 4) {
                    PlatformMark(provider: badge, size: 12)
                    Text(badge.name)
                        .font(Theme.Typography.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(SkinStore.shared.current.accent)
                .modifier(CoverCardWidth(size: flexibleWidth ? nil : size))
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(Theme.Typography.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .modifier(CoverCardWidth(size: flexibleWidth ? nil : size))
            }"""),
])
# 徽章空文本时不显示多余分隔符
patch("Sources/Coda/DesignSystem/Components.swift", [
    ('Text("\\(provider.shortName) · \\(text)")',
     'Text(text.isEmpty ? provider.shortName : "\\(provider.shortName) · \\(text)")'),
])
print("v3 patch part1 done")

# 8c. 头像叠放可点切换账号（旋转动画 + 账号菜单）
patch("Sources/Coda/Features/Pages/LibraryAccountHeader.swift", [
    ("""    @State private var width: CGFloat = 0""",
     """    @State private var width: CGFloat = 0
    @ObservedObject private var accountManager = MusicAccountManager.shared
    @State private var avatarSpin: Double = 0"""),
    ("""            LibraryAvatarStack(entries: entries, side: Self.height, fansOut: isWide)""",
     """            accountSwitcher"""),
    ("""    @ViewBuilder
    private var platformLine: some View {""",
     """    /// 叠放头像可点：旋转一下，弹出账号菜单切换主账号。
    private var accountSwitcher: some View {
        Menu {
            if accountManager.accounts.isEmpty {
                Button(action: onLogin) { Label("登录账号", systemImage: "person.crop.circle.badge.plus") }
            } else {
                ForEach(accountManager.accounts) { item in
                    Button {
                        avatarSpin += 360
                        Task { try? await accountManager.makeBase(item) }
                    } label: {
                        Label("\\(item.nickname) · \\(item.provider.name)",
                              systemImage: item.id == accountManager.currentID ? "checkmark.circle.fill" : "person.circle")
                    }
                }
                Divider()
                Button(action: onLogin) { Label("添加账号", systemImage: "plus.circle") }
            }
        } label: {
            LibraryAvatarStack(entries: entries, side: Self.height, fansOut: isWide)
                .rotationEffect(.degrees(avatarSpin))
                .animation(.spring(response: 0.55, dampingFraction: 0.7), value: avatarSpin)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(SkinStore.shared.current.accent, in: Circle())
                        .overlay(Circle().strokeBorder(.background, lineWidth: 2))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("切换账号")
    }

    @ViewBuilder
    private var platformLine: some View {"""),
])
print("v3 patch done")
