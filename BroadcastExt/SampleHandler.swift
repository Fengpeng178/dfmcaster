import ReplayKit
import CoreImage
import CoreMedia
import UIKit

/// ReplayKit 广播扩展：每帧降采样成 JPEG 后 UDP 广播出去。
/// 所有重活都在画面缩略之后，CPU 占用对游戏影响很小。
final class SampleHandler: RPBroadcastSampleHandler {

    // ============ 可调参数 ============
    /// 缩略后的宽度。320 时 iPhone 16 Pro Max 约为 320x695。
    /// 太小会漏检小目标，太大热点带宽吃紧。240 / 320 / 400 三档够用。
    private let targetWidth: CGFloat = 320

    /// JPEG 质量。0.42 在 320 宽下约 25~35KB/帧。
    private let jpegQuality: CGFloat = 0.42

    /// 最小帧间隔（秒）。0.085 ≈ 12fps。卡就抬到 0.12。
    private let minInterval: CFTimeInterval = 0.085

    /// 只在这些应用上前台时推流，避免平时耗电（留空 = 始终推流）
    private let packageHints: [String] = []

    // ============ 内部状态 ============
    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])
    private lazy var sender = UDPFrameSender()
    private var lastSent: CFTimeInterval = 0
    private var frameCounter: Int = 0

    // ============ 生命周期 ============

    override func broadcastStarted(withSetupInfo: [String: NSObject]?) {
        sender.start()
        lastSent = 0
        frameCounter = 0
    }

    override func broadcastPaused() {
        // 系统暂停时不做事，保持 socket
    }

    override func broadcastResumed() {
        lastSent = 0
    }

    override func broadcastFinished() {
        sender.stop()
    }

    // ============ 每帧 ============

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }

        let now = CACurrentMediaTime()
        if lastSent > 0 && now - lastSent < minInterval { return }
        lastSent = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let src = CIImage(cvPixelBuffer: pixelBuffer)
        let srcW = src.extent.width
        let srcH = src.extent.height
        guard srcW > 1, srcH > 1 else { return }

        let k = targetWidth / srcW
        let outW = floor(srcW * k)
        let outH = floor(srcH * k)
        guard outW >= 16, outH >= 16 else { return }

        let scaled = src.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let rect = CGRect(x: 0, y: 0, width: outW, height: outH)

        guard let cg = ciContext.createCGImage(scaled, from: rect) else { return }
        guard let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: jpegQuality) else { return }

        sender.send(jpg)
        frameCounter += 1
    }
}
