import AVFoundation
import Foundation
import ImageIO
import QuartzCore
import Vision

/// 構図のアドバイス（F47）で見た場面。座標は持ち方に合わせて立てた画の 0〜1（原点は左下。Vision と同じ）
struct CoachObservation: Equatable, Sendable {
    /// いちばん目立つ物の枠（目立つ所が無ければ nil）
    var subject: CGRect?
    /// 目立つ物の数
    var subjectCount: Int
    /// 顔の枠
    var faces: [CGRect]
}

/// 構図のアドバイス（F47）。写真のプレビューと同じ流れの小さいコマ（画面の大きさ）を受け取り、0.5 秒に 1 回だけ
/// Vision で目立つ物（注目の度合いの地図）と顔の位置を求める。どれも端末の中だけで計算する（通信しない）。
/// 熱い（熱の状態が serious 以上）ときは計算しない
final class CompositionCoach: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 計算の間隔（秒）
    static let interval = 0.5

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.coach", qos: .utility, autoreleaseFrequency: .workItem)

    /// 見た場面を渡す（queue の上で呼ぶ）
    var onObservation: ((CoachObservation) -> Void)?

    private let lock = NSLock()
    /// コマ（縦持ちの向きで届く）を、持ち方に合わせて立てる向き
    private var orientationValue: CGImagePropertyOrientation = .up
    private var last = -Double.infinity

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // 画面の大きさのコマで足りる（目立つ物と顔の位置だけを見る。大きいコマは計算も電池も重い）
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = true
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// 出力をセッションにつないだあと（組み直しの中）で呼ぶ
    func configureFormat() {
        let available = output.availableVideoPixelFormatTypes
        if let t = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange].first(where: available.contains) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: t]
        }
    }

    /// 記録の向き（90 が縦持ち）。コマは縦持ちの向き（90 度）で受け取るので、そこから持ち方の向きに立てる向きを決める
    func set(captureAngle angle: CGFloat) {
        let a = (Int(angle.rounded()) % 360 + 360) % 360
        let o: CGImagePropertyOrientation
        switch a {
        // 横持ち：縦持ちのコマを左へ 90 度回すと立つ
        case 0: o = .left
        case 180: o = .right
        case 270: o = .down
        default: o = .up
        }
        lock.withLock { orientationValue = o }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - last >= Self.interval, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // 熱いときは計算しない（写真とプレビューを優先する）
        let thermal = ProcessInfo.processInfo.thermalState
        guard thermal != .serious, thermal != .critical else { return }
        last = now
        let orientation = lock.withLock { orientationValue }
        // 注目の度合いの地図から目立つ物の枠（VNGenerateAttentionBasedSaliencyImageRequest。iOS 13〜）
        // https://developer.apple.com/documentation/vision/vngenerateattentionbasedsaliencyimagerequest
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: orientation, options: [:])
        do {
            try handler.perform([saliency, faces])
        } catch {
            // このコマは見られなかった。アドバイスは出さないまま次のコマ（0.5 秒後）で見直す
            return
        }
        let objects = saliency.results?.first?.salientObjects ?? []
        let main = objects.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
        let observation = CoachObservation(subject: main?.boundingBox, subjectCount: objects.count,
                                           faces: (faces.results ?? []).map(\.boundingBox))
        onObservation?(observation)
    }
}
