import SwiftUI
import Combine
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// 主题皮肤系统（chenhang748-ai 定制，AGPL-3.0）
struct CodaSkin: Identifiable {
    let id: String; let name: String; let emoji: String
    let accent: Color; let deep: Color; let gradient: [Color]
    let glassFace: Double; let glassHighlight: Double
    let coverRadius: CGFloat; let panelRadius: CGFloat; let largeRadius: CGFloat
    let barMaterial: Material
}
enum CodaSkins {
    static let all: [CodaSkin] = [
        .init(id:"liquid", name:"紫粉橙液态玻璃", emoji:"🫧", accent:Color(red:0.62,green:0.36,blue:0.98), deep:Color(red:0.98,green:0.36,blue:0.62), gradient:[Color(red:0.55,green:0.35,blue:1.0),Color(red:0.98,green:0.40,blue:0.65),Color(red:1.0,green:0.62,blue:0.35)], glassFace:0.20, glassHighlight:0.45, coverRadius:28, panelRadius:26, largeRadius:16, barMaterial:.ultraThin),
        .init(id:"ocean", name:"海洋蓝", emoji:"🌊", accent:Color(red:0.10,green:0.55,blue:0.95), deep:Color(red:0.05,green:0.35,blue:0.80), gradient:[Color(red:0.20,green:0.75,blue:0.95),Color(red:0.10,green:0.45,blue:0.95),Color(red:0.35,green:0.30,blue:0.90)], glassFace:0.16, glassHighlight:0.40, coverRadius:24, panelRadius:22, largeRadius:14, barMaterial:.thin),
        .init(id:"forest", name:"森林绿", emoji:"🌲", accent:Color(red:0.16,green:0.72,blue:0.42), deep:Color(red:0.08,green:0.50,blue:0.30), gradient:[Color(red:0.45,green:0.85,blue:0.45),Color(red:0.15,green:0.70,blue:0.45),Color(red:0.10,green:0.45,blue:0.55)], glassFace:0.15, glassHighlight:0.38, coverRadius:22, panelRadius:20, largeRadius:12, barMaterial:.regular),
        .init(id:"sunset", name:"落日红", emoji:"🌇", accent:Color(red:0.96,green:0.38,blue:0.30), deep:Color(red:0.85,green:0.20,blue:0.25), gradient:[Color(red:1.0,green:0.55,blue:0.30),Color(red:0.96,green:0.35,blue:0.40),Color(red:0.75,green:0.25,blue:0.55)], glassFace:0.17, glassHighlight:0.42, coverRadius:24, panelRadius:22, largeRadius:14, barMaterial:.thin),
        .init(id:"mono", name:"极简黑", emoji:"🖤", accent:Color(red:0.85,green:0.85,blue:0.88), deep:Color(red:0.45,green:0.45,blue:0.50), gradient:[Color(red:0.35,green:0.35,blue:0.40),Color(red:0.12,green:0.12,blue:0.15)], glassFace:0.10, glassHighlight:0.30, coverRadius:16, panelRadius:16, largeRadius:10, barMaterial:.regular),
        .init(id:"sakura", name:"樱花粉", emoji:"🌸", accent:Color(red:0.98,green:0.55,blue:0.75), deep:Color(red:0.95,green:0.40,blue:0.60), gradient:[Color(red:1.0,green:0.80,blue:0.88),Color(red:0.98,green:0.55,blue:0.75),Color(red:0.85,green:0.55,blue:0.95)], glassFace:0.22, glassHighlight:0.55, coverRadius:30, panelRadius:28, largeRadius:18, barMaterial:.ultraThin),
        .init(id:"cartoon", name:"卡通糖果", emoji:"🍭", accent:Color(red:1.0,green:0.55,blue:0.20), deep:Color(red:0.95,green:0.35,blue:0.55), gradient:[Color(red:1.0,green:0.85,blue:0.30),Color(red:1.0,green:0.55,blue:0.35),Color(red:0.40,green:0.85,blue:0.95)], glassFace:0.26, glassHighlight:0.65, coverRadius:34, panelRadius:32, largeRadius:22, barMaterial:.ultraThin),
        .init(id:"anime", name:"动漫星空", emoji:"✨", accent:Color(red:0.45,green:0.65,blue:1.0), deep:Color(red:0.65,green:0.40,blue:0.98), gradient:[Color(red:0.25,green:0.35,blue:0.95),Color(red:0.60,green:0.40,blue:1.0),Color(red:1.0,green:0.60,blue:0.85)], glassFace:0.18, glassHighlight:0.50, coverRadius:26, panelRadius:24, largeRadius:16, barMaterial:.ultraThin),
        .init(id:"mint", name:"薄荷奶绿", emoji:"🍃", accent:Color(red:0.35,green:0.85,blue:0.70), deep:Color(red:0.20,green:0.65,blue:0.55), gradient:[Color(red:0.65,green:0.95,blue:0.80),Color(red:0.35,green:0.85,blue:0.70),Color(red:0.45,green:0.75,blue:0.95)], glassFace:0.20, glassHighlight:0.50, coverRadius:28, panelRadius:26, largeRadius:16, barMaterial:.ultraThin),
        .init(id:"grape", name:"葡萄汽水", emoji:"🍇", accent:Color(red:0.58,green:0.35,blue:0.95), deep:Color(red:0.42,green:0.22,blue:0.80), gradient:[Color(red:0.75,green:0.55,blue:1.0),Color(red:0.58,green:0.35,blue:0.95),Color(red:0.95,green:0.45,blue:0.80)], glassFace:0.19, glassHighlight:0.48, coverRadius:27, panelRadius:25, largeRadius:15, barMaterial:.ultraThin),
    ]
    static func by(id: String) -> CodaSkin { all.first { $0.id == id } ?? all[0] }
}
enum SkinSection: String, CaseIterable { case home="首页", player="播放页", lyrics="歌词页", island="灵动岛" }
final class SkinStore: ObservableObject {
    static let shared = SkinStore()
    @Published var version = 0
    private let d = UserDefaults.standard
    func skinID(_ s: SkinSection) -> String { d.string(forKey: "coda.skin.\(s.rawValue)") ?? d.string(forKey: "coda.skin.all") ?? "liquid" }
    func skin(_ s: SkinSection) -> CodaSkin { CodaSkins.by(id: skinID(s)) }
    var current: CodaSkin { skin(.home) }
    func set(_ id: String, for s: SkinSection) { d.set(id, forKey: "coda.skin.\(s.rawValue)"); version += 1 }
    func setAll(_ id: String) { d.set(id, forKey: "coda.skin.all"); for s in SkinSection.allCases { d.removeObject(forKey: "coda.skin.\(s.rawValue)") }; version += 1 }
}
struct SkinSettingsPage: View {
    @ObservedObject private var store = SkinStore.shared
    @State private var section: SkinSection? = nil
    var body: some View {
        List {
            Section("一键全 App 统一") { skinRows { store.setAll($0) } }
            ForEach(SkinSection.allCases, id: \.self) { s in
                Section("\(s.rawValue)单独选（当前：\(store.skin(s).name)）") {
                    skinRows { store.set($0, for: s) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkinBackdrop())
        .navigationTitle("主题皮肤")
    }
    @ViewBuilder private func skinRows(_ pick: @escaping (String) -> Void) -> some View {
        ForEach(CodaSkins.all) { skin in
            Button { pick(skin.id) } label: {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: skin.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 44, height: 44)
                    Text("\(skin.emoji) \(skin.name)").foregroundStyle(.primary)
                    Spacer()
                    if store.current.id == skin.id { Image(systemName: "checkmark").foregroundStyle(skin.accent) }
                }
            }
        }
    }
}

/// 皮肤完整生效：背景渐变 + 混色工具（修复只有字体色变的问题）
extension CodaSkin {
    private func rgb(_ c: Color) -> (Double, Double, Double) {
        #if os(iOS)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
        #else
        let ns = NSColor(c).usingColorSpace(.sRGB) ?? .black
        return (Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent))
        #endif
    }
    private func mix(_ c: Color, toward t: (Double, Double, Double), _ f: Double) -> Color {
        let s = rgb(c)
        return Color(red: s.0 + (t.0 - s.0) * f, green: s.1 + (t.1 - s.1) * f, blue: s.2 + (t.2 - s.2) * f)
    }
    func pageColor(dark: Bool) -> Color { dark ? mix(deep, toward: (0.02, 0.02, 0.05), 0.78) : mix(accent, toward: (1, 1, 1), 0.86) }
    func groupedColor(dark: Bool) -> Color { dark ? mix(deep, toward: (0.02, 0.02, 0.05), 0.70) : mix(accent, toward: (1, 1, 1), 0.80) }
    func surfaceColor(dark: Bool) -> Color { dark ? mix(accent, toward: (0.05, 0.05, 0.08), 0.72) : mix(accent, toward: (1, 1, 1), 0.90) }
    func selectionColor(dark: Bool) -> Color { dark ? mix(accent, toward: (0, 0, 0), 0.55) : mix(accent, toward: (1, 1, 1), 0.78) }
}

/// 全屏皮肤背景：渐变 + 光晕，铺在根视图和各页面背后
struct SkinBackdrop: View {
    var section: SkinSection = .home
    @ObservedObject private var store = SkinStore.shared
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let skin = store.skin(section)
        let dark = scheme == .dark
        ZStack {
            (dark ? Color.black : Color.white)
            // 整体简洁：背景只留淡淡皮肤色，白卡和留白唱主角。
            LinearGradient(colors: skin.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(dark ? 0.55 : 0.32)
            Circle().fill(skin.accent.opacity(0.28)).frame(width: 340, height: 340)
                .blur(radius: 70).offset(x: -130, y: -260)
            Circle().fill(skin.deep.opacity(0.24)).frame(width: 300, height: 300)
                .blur(radius: 70).offset(x: 140, y: 300)
            (dark ? Color.black.opacity(0.42) : Color.white.opacity(0.58))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// 简洁版首页（用户确认效果图）：问候+搜索入口、4 个白卡 2x2、一行精选、一行歌曲。
struct SkinGreetingHeader: View {
    @ObservedObject private var accounts = MusicAccountManager.shared
    @Environment(\.openDestination) private var openDestination
    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<9: return "早上好"
        case 9..<12: return "上午好"
        case 12..<14: return "中午好"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
        }
    }
    private var nickname: String? {
        accounts.accounts.first { $0.id == accounts.currentID }?.nickname
            ?? accounts.accounts.first?.nickname
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(String((nickname ?? "歌").prefix(1)))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(LinearGradient(colors: SkinStore.shared.current.gradient,
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(nickname.map { "\(greeting)，\($0)" } ?? greeting)
                        .font(.system(size: 19, weight: .bold)).lineLimit(1)
                    Text("今天想听点什么？")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Button { openDestination(.sidebar(.search)) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text("搜索歌曲、歌手、专辑、歌单").lineLimit(1)
                    Spacer()
                }
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color.white.opacity(0.75),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("搜索")
            .aboveHorizontalScroller()
        }
        .padding(.horizontal, Theme.Layout.contentInset)
    }
}

/// 简洁版：只留 4 个白卡入口 2x2，彩色大卡堆叠删掉。
struct SkinQuickRow: View {
    @ObservedObject private var mode = AggregateMode.shared
    @Environment(\.openDestination) private var openDestination
    private var liked: (playlist: PlaylistSummary, provider: MusicProvider)? {
        for provider in mode.providers {
            if let p = mode.orderedPlaylists(of: provider, likedID: nil).first(where: { $0.isLikedSongsList }) {
                return (p, provider)
            }
        }
        return nil
    }
    // 不用 LazyVGrid：探索页父容器是普通 VStack，懒网格嵌套有布局风险；
    // 固定 2x2 用普通栈，首页/探索都稳。
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) { likedCard; dailyCard }
            HStack(spacing: 12) { fmCard; recentsCard }
        }
        .padding(.horizontal, Theme.Layout.contentInset)
    }
    @ViewBuilder private var likedCard: some View {
        if let liked {
            whiteCard(icon: "heart.fill", title: "我的喜欢",
                      subtitle: "\(liked.playlist.trackCount) 首",
                      play: { CoverFlowPlayback.shared.play(.playlist(liked.playlist.id, name: liked.playlist.name)) },
                      open: { openDestination(.playlist(liked.playlist.id)) })
        } else {
            whiteCard(icon: "heart.fill", title: "我的喜欢", subtitle: "登录后同步",
                      play: nil, open: { openDestination(.collections) })
        }
    }
    private var dailyCard: some View {
        whiteCard(icon: "calendar", title: "每日推荐", subtitle: "今天为你挑的",
                  play: nil, open: { openDestination(.daily) })
    }
    @ViewBuilder private var fmCard: some View {
        if let fmProvider = mode.providers.first {
            whiteCard(icon: "radio", title: "私人电台", subtitle: "一首接一首",
                      play: { PlayerService.shared.startFM(provider: fmProvider) },
                      open: { PlayerService.shared.startFM(provider: fmProvider) })
        } else {
            whiteCard(icon: "radio", title: "私人电台", subtitle: "按你的口味",
                      play: nil, open: { openDestination(.daily) })
        }
    }
    private var recentsCard: some View {
        whiteCard(icon: "clock.arrow.circlepath", title: "最近播放", subtitle: "接着听",
                  play: nil, open: { openDestination(.recents) })
    }
    private func whiteCard(icon: String, title: String, subtitle: String,
                           play: (() -> Void)?, open: @escaping () -> Void) -> some View {
        let skin = SkinStore.shared.current
        return ZStack(alignment: .topTrailing) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(skin.accent)
                        .frame(width: 36, height: 36)
                        .background(skin.accent.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(.primary)
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.white.opacity(0.82),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("\(title)，\(subtitle)")
            if let play {
                Button(action: play) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(skin.accent, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.pressable)
                .padding(10)
                .accessibilityLabel("播放\(title)")
            }
        }
    }
}
