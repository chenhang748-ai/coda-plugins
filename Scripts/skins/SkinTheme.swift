import SwiftUI
import Combine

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
        .navigationTitle("主题皮肤")
    }
    @ViewBuilder private func skinRows(_ pick: @escaping (String) -> Void) -> some View {
        ForEach(CodaSkins.all) { skin in
            Button { pick(skin.id) } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: skin.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 44, height: 44)
                    Text("\(skin.emoji) \(skin.name)").foregroundStyle(.primary)
                    Spacer()
                    if store.current.id == skin.id { Image(systemName: "checkmark").foregroundStyle(skin.accent) }
                }
            }
        }
    }
}
