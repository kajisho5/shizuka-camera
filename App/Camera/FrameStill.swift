import AVFoundation
import CoreImage
import Foundation
import Metal

/// 無音の備え（F69。SilentFallback.framesOnly のときだけセッションにつなぐ）。
/// いまのカメラのコマを AVCaptureVideoDataOutput で受け取り、頼まれたら次に届いたコマを HEIF にする。
/// 写真の出力（AVCapturePhotoOutput）は使わないので、シャッターの音の経路を通らない。
///
/// 頼まれていないあいだはコマを受け取ってすぐ返す（写さない・持たない）。
/// コマの大きさはフォーマットのまま（写真・書類ではプリセットの約 12MP の 4:3。ビデオでは録っている大きさ）。長い辺は 4032 まで
final class FrameStill: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 保存の長い辺の上限（12MP の 4:3 の長い辺）
    static let maxLongSide = 4032
    /// 向きを変えた直後に前の向きのコマが届くとき、合う向きのコマを待つ秒数（過ぎたら届いたコマで撮る）
    static let orientationWait = 0.5
    /// コマが届かないときにあきらめる秒数
    static let timeout = 2.0

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.framestill", qos: .userInitiated, autoreleaseFrequency: .workItem)
    /// HEIF に書くキュー（コマを受け取るキューで書くと、そのあいだのコマが落ちる。C13）
    private let encodeQueue = DispatchQueue(label: "shizuka.framestill.encode", qos: .userInitiated, autoreleaseFrequency: .workItem)

    private let context: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: [.cacheIntermediates: false]) }
        return CIContext(options: [.cacheIntermediates: false])
    }()
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    /// 頼まれている 1 枚（queue の上だけで触る）
    private struct Request {
        let id: Int
        /// 縦の向きで撮るか（コマの縦横で確かめる）。向きを決められないときは nil
        let portrait: Bool?
        let asked: TimeInterval
        let willCapture: () -> Void
        let finished: (Data?) -> Void
    }
    private var requests: [Request] = []
    private var nextID = 0

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // 元の大きさのコマを受け取る（ベストショットと同じ。自動のままだと画面の大きさに縮めて届くことがある）
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = false
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// フォーマットの寸法から、保存する大きさ（長い辺 4032 まで）
    static func capped(width: Int, height: Int) -> (width: Int, height: Int) {
        let long = max(width, height)
        guard long > maxLongSide, long > 0 else { return (width, height) }
        let s = Double(maxLongSide) / Double(long)
        return (Int((Double(width) * s).rounded()), Int((Double(height) * s).rounded()))
    }

    /// 次に届いたコマで 1 枚撮る。willCapture はコマを決めたとき（queue の上）、finished は HEIF ができたとき（撮れなければ nil。書くキューか queue の上）
    func capture(portrait: Bool?, willCapture: @escaping () -> Void, finished: @escaping (Data?) -> Void) {
        queue.async {
            let id = self.nextID
            self.nextID &+= 1
            self.requests.append(Request(id: id, portrait: portrait, asked: ProcessInfo.processInfo.systemUptime,
                                         willCapture: willCapture, finished: finished))
            self.queue.asyncAfter(deadline: .now() + Self.timeout) {
                guard let i = self.requests.firstIndex(where: { $0.id == id }) else { return }
                self.requests.remove(at: i).finished(nil)
            }
        }
    }

    /// 頼まれている分をやめる（出力を外したとき）
    func cancel() {
        queue.async {
            let pending = self.requests
            self.requests.removeAll()
            pending.forEach { $0.finished(nil) }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !requests.isEmpty, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let now = ProcessInfo.processInfo.systemUptime
        let ready = requests.filter { r in
            guard let p = r.portrait, w != h else { return true }
            return (h > w) == p || now - r.asked > Self.orientationWait
        }
        guard !ready.isEmpty else { return }
        let ids = Set(ready.map(\.id))
        requests.removeAll { ids.contains($0.id) }
        ready.forEach { $0.willCapture() }
        // 書くのは別のキューで（このコマのバッファは書き終えるまで持つ。1 枚だけ）
        encodeQueue.async {
            let data = self.heif(pb)
            ready.forEach { $0.finished(data) }
        }
    }

    /// コマを HEIF にする（色は Display P3。長い辺 4032 まで）
    private func heif(_ pb: CVPixelBuffer) -> Data? {
        var image = CIImage(cvPixelBuffer: pb)
        let long = max(image.extent.width, image.extent.height)
        if long > CGFloat(Self.maxLongSide) {
            guard let scaled = LookRender.scaled(image, by: Double(CGFloat(Self.maxLongSide) / long)) else { return nil }
            image = scaled
        }
        // アルファの面を持たない画像で書く（A10）。撮ってすぐにアプリを離れて GPU で描けないときは、CPU で描く
        guard let cg = OpaqueImage.cgImage(image, from: image.extent.integral, context: context, colorSpace: Self.displayP3, orOnCPU: true) else { return nil }
        return NightStacker.heif(cg)
    }
}
