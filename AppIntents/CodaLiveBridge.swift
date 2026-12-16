import AVKit
import Foundation
import MediaPlayer
import UIKit

/// 实时活动卡片按钮在宿主 Coda 进程里执行时用到的桥。
///
/// 这个文件会被 CI 拷进 Coda 0.1.7 的 Sources/Coda/Core/AppIntents/ 一起编译进
/// 主程序，所以能直接碰到 PlayerService / AccountStore / NowPlayingManager。
/// 插件 dylib 和扩展通过 ObjC runtime 按类名 CodaLiveBridge 调它。
@objc(CodaLiveBridge)
public final class CodaLiveBridge: NSObject {
    /// 当前歌曲是否已收藏（返回 NSNumber，方便跨模块 perform 取值）。
    @objc public static func likeState() -> NSNumber {
        if Thread.isMainThread {
            return NSNumber(value: currentLiked())
        }
        var liked = false
        DispatchQueue.main.sync { liked = currentLiked() }
        return NSNumber(value: liked)
    }

    private static func currentLiked() -> Bool {
        guard let track = PlayerService.shared.currentTrack else { return false }
        return AccountStore.shared.isLiked(track.id)
    }

    /// 真正调用 Coda 的收藏逻辑（写平台曲库，不是本地假开关）。
    @objc public static func toggleLike() -> NSNumber {
        DispatchQueue.main.async {
            Task { @MainActor in
                guard let track = PlayerService.shared.currentTrack else { return }
                await AccountStore.shared.toggleLike(trackID: track.id)
                NowPlayingManager.shared.refreshLikeState()
            }
        }
        return NSNumber(value: true)
    }

    /// 弹出系统播放设备（AirPlay / 隔空播放）选择面板。
    @objc public static func presentAirPlay() -> NSNumber {
        DispatchQueue.main.async {
            CodaLiveAirPlayPresenter.shared.present()
        }
        return NSNumber(value: true)
    }
}

/// 所有调用都从主线程进来，内部不再加 @MainActor，避免 Swift 5 下闭包隔离报错。
final class CodaLiveAirPlayPresenter: NSObject {
    static let shared = CodaLiveAirPlayPresenter()

    private var controls: NSObject?
    private weak var anchor: UIView?
    private var picker: AVRoutePickerView?

    private func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let key = scene.windows.first(where: { $0.isKeyWindow }) { return key }
        }
        return scenes.flatMap { $0.windows }.first
    }

    func present() {
        guard let window = keyWindow() else { return }
        if controls != nil {
            dismiss()
            return
        }

        let box = UIView(frame: CGRect(x: window.bounds.midX - 22,
                                       y: window.bounds.midY - 22,
                                       width: 44, height: 44))
        box.backgroundColor = .clear
        box.alpha = 0.01
        box.isUserInteractionEnabled = false
        window.addSubview(box)
        anchor = box

        // Coda 自己在 PlaybackDeviceButton.swift 里用的也是 MPMediaControls，
        // 优先走它；类不存在时退回 AVRoutePickerView 的内部按钮。
        if let controlsType = NSClassFromString("MPMediaControls") as? NSObject.Type {
            let panel = controlsType.init()
            let selectors = ["setSourceView:", "setPreferredWidth:",
                             "setDismissHandler:", "present", "dismiss"]
            if selectors.allSatisfy({ panel.responds(to: NSSelectorFromString($0)) }) {
                panel.setValue(box, forKey: "sourceView")
                panel.setValue(294.0, forKey: "preferredWidth")
                let dismissHandler: @convention(block) () -> Void = { [weak self] in
                    DispatchQueue.main.async { self?.dismiss() }
                }
                panel.setValue(dismissHandler, forKey: "dismissHandler")
                controls = panel
                panel.perform(NSSelectorFromString("present"))
                return
            }
        }

        let fallback = AVRoutePickerView(frame: box.bounds)
        fallback.prioritizesVideoDevices = false
        fallback.tintColor = .clear
        fallback.activeTintColor = .clear
        box.addSubview(fallback)
        picker = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            if let button = self.routePickerButton(in: fallback) {
                button.sendActions(for: .touchUpInside)
            } else {
                self.dismiss()
            }
        }
    }

    private func routePickerButton(in view: UIView) -> UIButton? {
        if let button = view as? UIButton { return button }
        for sub in view.subviews {
            if let found = routePickerButton(in: sub) { return found }
        }
        return nil
    }

    private func dismiss() {
        controls?.perform(NSSelectorFromString("dismiss"))
        controls = nil
        picker?.removeFromSuperview()
        picker = nil
        anchor?.removeFromSuperview()
        anchor = nil
    }
}