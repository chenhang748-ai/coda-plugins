import ActivityKit
import Foundation
import UIKit

/// 退出 Coda 时同步收起所有实时活动。
/// 原来的实现只排了一个异步 Task，进程退出时来不及执行；
/// 这里用 detached Task 发起 end，并短暂驱动主 RunLoop 等待 ActivityKit 完成。
@_cdecl("CodaLiveActivityTerminateInstall")
public func CodaLiveActivityTerminateInstall() {
    NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
        if #available(iOS 16.2, *) {
            let acts = Activity<CodaPluginsActivityAttributesV2>.activities
            if acts.isEmpty { return }
            for act in acts {
                Task.detached {
                    await act.end(nil, dismissalPolicy: .immediate)
                }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        }
    }
}
