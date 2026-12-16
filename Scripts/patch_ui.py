#!/usr/bin/env python3
import pathlib, sys

OLD_SHAPE = """    private var shape: RoundedRectangle {
        // Keep small portrait covers visibly rounded while scaling larger covers.
        let radius = style == .detail
            ? min(18, max(6, size * 18 / 340))
            : max(4, size * 5 / 40)
        return RoundedRectangle(cornerRadius: cornerRadius ?? radius, style: .continuous)
    }"""
NEW_SHAPE = """    private var shape: AnyShape {
        if style == .dock {
            return AnyShape(Circle())
        }
        let radius = min(18, max(6, size * 18 / 340))
        return AnyShape(RoundedRectangle(cornerRadius: cornerRadius ?? radius, style: .continuous))
    }"""
OLD_DOCK_PAD = """            .padding(.horizontal, 16)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""
NEW_DOCK_PAD = """            .padding(.horizontal, 12)
            .frame(width: proxy.size.width, height: Theme.Layout.playerBarHeight)"""
OLD_MINI_CLIP = """                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)"""
NEW_MINI_CLIP = """                .clipShape(Circle())
                .mask(Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)"""
OLD_OPEN = """            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .loginSheet(isPresented: $showLogin)"""
NEW_OPEN = """            .sheet(isPresented: $updater.showSheet) {
                IOSUpdaterSheet()
            }
            .loginSheet(isPresented: $showLogin)
            .onOpenURL { url in
                let scheme = url.scheme?.lowercased() ?? ""
                let host = url.host?.lowercased() ?? ""
                if scheme == "coda-plugins-x" || scheme == "coda-plugins" {
                    if host == "airplay" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                            _ = CodaLiveBridge.presentAirPlay()
                        }
                        return
                    }
                    if host == "like" {
                        _ = CodaLiveBridge.toggleLike()
                        return
                    }
                    if host == "open" || host.isEmpty { return }
                }
            }"""
OLD_MINI_PAD = """        .padding(.horizontal, presentation.isInline ? 8 : 12)
        .padding(.vertical, presentation.isInline ? 3 : 6)"""
NEW_MINI_PAD = """        .padding(.horizontal, presentation.isInline ? 3 : 3.5)
        .padding(.vertical, presentation.isInline ? 3 : 6)"""


def patch(path: pathlib.Path, old: str, new: str, label: str) -> None:
    text = path.read_text()
    if new in text:
        print(f"  {label}: 已存在，跳过")
        return
    if old not in text:
        raise SystemExit(f"{label}: 找不到要替换的代码，先检查 {path}")
    path.write_text(text.replace(old, new, 1))
    print(f"  {label}: 已替换")


def patch_audio_bridge(root: pathlib.Path) -> None:
    spectrum = root / "Sources/Coda/Core/Player/AudioSpectrum.swift"
    service = root / "Sources/Coda/Core/Player/PlayerService.swift"
    app = root / "Sources/iOS&iPadOS/CodaIOSApp.swift"
    text = spectrum.read_text()
    if "public final class AudioSpectrum" not in text:
        text = text.replace("final class AudioSpectrum {", "public final class AudioSpectrum {", 1)
        text = text.replace("    static let shared = AudioSpectrum()", "    public static let shared = AudioSpectrum()", 1)
        text = text.replace("    nonisolated static let bandCount = 4", "    public nonisolated static let bandCount = 4", 1)
        text = text.replace("    nonisolated static let backgroundBandCount = 6", "    public nonisolated static let backgroundBandCount = 6", 1)
        text = text.replace("    var isLive: Bool { store.isLive }", "    public var isLive: Bool { store.isLive }", 1)
        text = text.replace("    func level(at index: Int) -> Float {", "    public func level(at index: Int) -> Float {", 1)
        text = text.replace("    func backgroundLevel(at index: Int) -> Float {", "    public func backgroundLevel(at index: Int) -> Float {", 1)
        text = text.replace("let hopMultiplier = sampleRate > 60_000 ? max(1, Int((sampleRate / 48_000).rounded())) : 1",
                            "let hopMultiplier = max(2, sampleRate > 60_000 ? Int((sampleRate / 48_000).rounded()) : 1)")
        spectrum.write_text(text)
        print("  AudioSpectrum: 已开放读取并降低 FFT 频率")
    service_text = service.read_text()
    old_sync = """        if AudioSpectrum.isSamplingEnabled != visible {
            AudioSpectrum.isSamplingEnabled = visible
        }"""
    new_sync = """        let keepSampling = visible || isPlaying
        if AudioSpectrum.isSamplingEnabled != keepSampling {
            AudioSpectrum.isSamplingEnabled = keepSampling
        }"""
    if new_sync not in service_text:
        if old_sync not in service_text:
            raise SystemExit("AudioSpectrum 后台采样开关结构变了")
        service.write_text(service_text.replace(old_sync, new_sync, 1))
        print("  PlayerService: 播放时后台保持采样")
    app_text = app.read_text()
    if "@objc(CodaSpectrumBridge)" not in app_text:
        app_text += """

@objc(CodaSpectrumBridge)
public final class CodaSpectrumBridge: NSObject {
    @MainActor @objc public static func levels() -> [NSNumber] {
        let spectrum = AudioSpectrum.shared
        guard spectrum.isLive else { return [] }
        var result: [NSNumber] = []
        for index in 0..<AudioSpectrum.bandCount {
            result.append(NSNumber(value: spectrum.level(at: index)))
        }
        result.append(NSNumber(value: spectrum.backgroundLevel(at: AudioSpectrum.backgroundBandCount - 1)))
        return result
    }
}
"""
        app.write_text(app_text)
        print("  CodaIOSApp: 已追加 CodaSpectrumBridge")


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法: patch_ui.py <Coda 源码根目录>")
    root = pathlib.Path(sys.argv[1])
    components = root / "Sources/Coda/DesignSystem/Components.swift"
    player_bar = root / "Sources/Coda/Features/Player/PlayerBar.swift"
    glass_tab = root / "Sources/Coda/Features/GlassTabBar.swift"
    main_window = root / "Sources/Coda/Features/IOSMainWindow.swift"
    for path in (components, player_bar, glass_tab, main_window):
        if not path.exists():
            raise SystemExit(f"找不到源码文件: {path}")
    patch(components, OLD_SHAPE, NEW_SHAPE, "dock 封面改正圆")
    patch(player_bar, OLD_DOCK_PAD, NEW_DOCK_PAD, "底栏内边距")
    patch(glass_tab, OLD_MINI_CLIP, NEW_MINI_CLIP, "迷你条封面改正圆")
    patch(glass_tab, OLD_MINI_PAD, NEW_MINI_PAD, "迷你条内边距")
    patch(main_window, OLD_OPEN, NEW_OPEN, "深链打开正在播放/隔空播放")
    patch_audio_bridge(root)
    print("完成")


if __name__ == "__main__":
    main()
