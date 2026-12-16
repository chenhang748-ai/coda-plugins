import AVKit
import AVFAudio
import Foundation
import MediaPlayer
import UIKit

@objc(CodaLiveBridge)
public final class CodaLiveBridge: NSObject {
    @MainActor @objc public static func likeState() -> NSNumber {
        return NSNumber(value: currentLiked())
    }

    @MainActor @objc public static func isCodaPlaying() -> NSNumber {
        return NSNumber(value: PlayerService.shared.isPlaying)
    }

    @objc public static func isOtherAudioPlaying() -> NSNumber {
        return NSNumber(value: AVAudioSession.sharedInstance().isOtherAudioPlaying)
    }

    @MainActor private static func currentLiked() -> Bool {
        guard let track = PlayerService.shared.currentTrack else { return false }
        return AccountStore.shared.isLiked(track.id)
    }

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

    @objc public static func presentAirPlay() -> NSNumber {
        DispatchQueue.main.async {
            CodaLiveAirPlayPresenter.shared.present()
        }
        return NSNumber(value: true)
    }
}

final class CodaLiveAirPlayPresenter: NSObject {
    static let shared = CodaLiveAirPlayPresenter()
    private var controls: NSObject?
    private weak var anchor: UIView?
    private var picker: AVRoutePickerView?

    private func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let key = scene.windows.first(where: { $0.isKeyWindow }) { return key }
        }
        return scenes.flatMap { $0.windows }.first
    }

    func present() {
        guard let window = keyWindow() else { return }
        if controls != nil { dismiss(); return }
        let box = UIView(frame: CGRect(x: window.bounds.midX - 22, y: window.bounds.midY - 22, width: 44, height: 44))
        box.backgroundColor = .clear
        box.alpha = 0.01
        box.isUserInteractionEnabled = false
        window.addSubview(box)
        anchor = box
        if let controlsType = NSClassFromString("MPMediaControls") as? NSObject.Type {
            let panel = controlsType.init()
            let selectors = ["setSourceView:", "setPreferredWidth:", "setDismissHandler:", "present", "dismiss"]
            if selectors.allSatisfy({ panel.responds(to: NSSelectorFromString($0)) }) {
                panel.setValue(box, forKey: "sourceView")
                panel.setValue(294.0, forKey: "preferredWidth")
                let dismissHandler: @convention(block) () -> Void = { [weak self] in DispatchQueue.main.async { self?.dismiss() } }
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
            if let button = self.routePickerButton(in: fallback) { button.sendActions(for: .touchUpInside) } else { self.dismiss() }
        }
    }

    private func routePickerButton(in view: UIView) -> UIButton? {
        if let button = view as? UIButton { return button }
        for sub in view.subviews { if let found = routePickerButton(in: sub) { return found } }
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
