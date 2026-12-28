import CoreGraphics
import Foundation

@MainActor
final class CursorHold: NSObject {
    private var timeout: Timer?
    private var lastFrameTime: TimeInterval?

    func update(active: Bool, frameTime: TimeInterval) {
        guard active else {
            release()
            return
        }

        if lastFrameTime == nil {
            guard CGAssociateMouseAndMouseCursorPosition(0) == .success else { return }

            let watchdog = Timer(timeInterval: 0.08, target: self,
                                 selector: #selector(checkForMissingFrames(_:)), userInfo: nil, repeats: true)
            timeout = watchdog
            RunLoop.main.add(watchdog, forMode: .common)
        }
        lastFrameTime = frameTime
    }

    func release() {
        guard lastFrameTime != nil else { return }
        _ = CGAssociateMouseAndMouseCursorPosition(1)
        lastFrameTime = nil
        timeout?.invalidate()
        timeout = nil
    }

    @objc private func checkForMissingFrames(_ timer: Timer) {
        if let lastFrameTime, ProcessInfo.processInfo.systemUptime - lastFrameTime > EdgeGesture.frameTimeout {
            release()
        }
    }
}
