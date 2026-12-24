import AVFoundation
import Vision

/// 手の形でタイマー（F65）：プレビューと同じ流れの小さいコマで手を探し、開いた手のひら（指 5 本を伸ばした形）を
/// 0.5 秒続けて見せたら 1 回知らせる。知らせたあとは、手が見えなくなるまで次を出さない（同じ手で何度も始めない）。
/// コマは画面の大きさ（deliversPreviewSizedOutputBuffers）で、0.15 秒に 1 回だけ見る。記録には使わない。
/// https://developer.apple.com/documentation/vision/vndetecthumanhandposerequest
final class HandSignal: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 見る間隔（秒）
    static let interval = 0.15
    /// 手のひらを見せ続ける長さ（秒）
    static let hold = 0.5
    /// 関節を使う確からしさの下限
    private static let minConfidence: Float = 0.5

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.hand", qos: .utility, autoreleaseFrequency: .workItem)

    /// 開いた手のひらを続けて見せたとき（queue の上で呼ぶ）
    var onOpenPalm: (() -> Void)?

    // ここから下は queue だけで使う
    private var last = -Double.infinity
    private var palmSince: CFTimeInterval?
    /// 知らせたあと、手が見えなくなるまで待っている
    private var fired = false

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // 手の形を見るだけなので画面の大きさのコマで足りる（大きいコマは計算も電池も重い）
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

    /// 出力を外したとき・撮り方が変わったときに、途中まで数えた分を捨てる
    func reset() {
        queue.async {
            self.palmSince = nil
            self.fired = false
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - last >= Self.interval, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // 熱いときは見ない（写真とプレビューを優先する）
        let thermal = ProcessInfo.processInfo.thermalState
        guard thermal != .serious, thermal != .critical else { return }
        last = now
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        // 指の長さの比べ方は向きに関係しないので、コマの向きのまま見る
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            // このコマは見られなかった。数えた途中は捨てて、次のコマから数え直す
            palmSince = nil
            return
        }
        let hands = request.results ?? []
        if hands.isEmpty {
            palmSince = nil
            fired = false
            return
        }
        guard !fired, hands.contains(where: Self.isOpenPalm) else {
            palmSince = nil
            return
        }
        let since = palmSince ?? now
        palmSince = since
        if now - since >= Self.hold {
            fired = true
            palmSince = nil
            onOpenPalm?()
        }
    }

    /// 指 5 本を伸ばしているか：それぞれの指先が、その指の途中の関節より手首から十分遠い
    private static func isOpenPalm(_ hand: VNHumanHandPoseObservation) -> Bool {
        let fingers: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] = [
            (.thumbTip, .thumbIP), (.indexTip, .indexPIP), (.middleTip, .middlePIP), (.ringTip, .ringPIP), (.littleTip, .littlePIP),
        ]
        // 関節が見つからない（recognizedPoint が throw する）・確からしさが低いときは、手のひらと見なさない
        guard let wrist = try? hand.recognizedPoint(.wrist), wrist.confidence >= minConfidence else { return false }
        for (tipName, midName) in fingers {
            guard let tip = try? hand.recognizedPoint(tipName), let mid = try? hand.recognizedPoint(midName),
                  tip.confidence >= minConfidence, mid.confidence >= minConfidence else { return false }
            if distance(tip, wrist) < distance(mid, wrist) * 1.15 { return false }
        }
        return true
    }

    private static func distance(_ a: VNRecognizedPoint, _ b: VNRecognizedPoint) -> Double {
        hypot(a.location.x - b.location.x, a.location.y - b.location.y)
    }
}
