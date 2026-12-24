import AVFoundation

/// タイムラプス（F33）。プレビューのコマを AVCaptureVideoDataOutput で受け取り、決めた間隔ごとに 1 コマを
/// AVAssetWriter で 30fps のビデオに書く。写真の出力は使わない（シャッターの音の経路を通らない）。
/// AVAssetWriter の録画が無音なのは Phase 0 の T4b。タイムラプスそのものの無音は実機で未確認（docs/03 の P23）
final class TimelapseRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.timelapse", qos: .userInitiated, autoreleaseFrequency: .workItem)

    /// 撮ったコマの数（メインスレッドで呼ぶ）
    var onFrame: (@MainActor (Int) -> Void)?

    // 録画中の状態（queue の上だけで触る）
    private var recording = false
    private var url: URL?
    private var interval: Double = 2
    private var maxFrames: Int?
    private var rotation: CGFloat = 90
    private var started: (() -> Void)?
    private var finished: ((RecordingResult) -> Void)?
    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput.PixelBufferReceiver?
    private var nextAt: CMTime?
    private var frames = 0
    private var finishing = false
    /// 書き手が大きさを決める前に捨てるコマの残り（向きを変えた直後のコマが前の向きで届くことがある。C3）
    private var warmup = 0
    /// 届くはずのコマの形（縦長なら true。分からなければ nil）
    private var portrait: Bool?

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// 撮り始める。interval は 1 コマの間隔（秒）、maxFrames は撮る長さに当たるコマ数（nil は止めるまで）。
    /// rotation は記録の向き（RotationCoordinator の水平の角度）。portrait は届くはずのコマが縦長か（つながりで回すとき。分からなければ nil）。
    /// started は最初のコマを書いたとき、finished は閉じたとき
    func start(to url: URL, interval: Double, maxFrames: Int?, rotation: CGFloat, portrait: Bool?,
               started: @escaping () -> Void, finished: @escaping (RecordingResult) -> Void) {
        queue.async {
            guard !self.recording else {
                finished(.failure("タイムラプスはもう撮っています"))
                return
            }
            self.recording = true
            self.finishing = false
            self.url = url
            self.interval = interval
            self.maxFrames = maxFrames
            self.rotation = rotation
            self.started = started
            self.finished = finished
            self.writer = nil
            self.video = nil
            self.nextAt = nil
            self.frames = 0
            self.warmup = 2
            self.portrait = portrait
            self.report()
        }
    }

    /// 止める（そこまでを保存する）。note は止めた理由（利用者が止めたのでなければ。保存したあとで知らせる）
    func stop(note: String? = nil) {
        queue.async { self.finish(note: note) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard recording, !finishing, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if let nextAt, CMTimeCompare(pts, nextAt) < 0 { return }
        if writer == nil {
            let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
            // 書き手はこのコマの大きさで決まる。始めた直後の 2 コマと、向きの合わないコマでは決めない（C3）
            if warmup > 0 {
                warmup -= 1
                return
            }
            if let portrait, w != h, (h > w) != portrait { return }
            begin(width: w, height: h)
        }
        guard let w = writer, let video else { return }
        if w.status == .failed {
            AppLog.error("タイムラプスの書き手が止まった", w.error)
            fail(Self.stoppedText)
            return
        }
        let time = CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(VideoSpec.timelapseFps))
        do {
            // 受け口が詰まっているときは、次のコマで書き直す（間隔は進めない）
            guard try video.appendImmediately(CVReadOnlyPixelBuffer(unsafeBuffer: pb), with: time) else { return }
        } catch {
            AppLog.error("タイムラプスのコマを書く", w.error ?? error)
            fail(Self.stoppedText)
            return
        }
        frames += 1
        nextAt = CMTimeAdd(pts, CMTime(seconds: interval, preferredTimescale: 1000))
        report()
        if let maxFrames, frames >= maxFrames {
            finish(note: nil)
        }
    }

    private func begin(width: Int, height: Int) {
        guard let url else { return }
        do {
            let w = try AVAssetWriter(outputURL: url, fileType: .mov)
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
            ]
            let v = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            v.transform = CGAffineTransform(rotationAngle: rotation * .pi / 180)
            guard w.canAdd(v) else {
                AppLog.note("タイムラプスの書き手にコマの入り口を足せなかった")
                return fail("タイムラプスを始められませんでした。")
            }
            video = w.inputPixelBufferReceiver(for: v, pixelBufferAttributes: nil)
            // 2 秒ごとに断片を書く（途中で止まっても、書いた所までは読める。L2）
            w.movieFragmentInterval = PartialMovie.fragmentInterval
            try w.start()
            w.startSession(atSourceTime: .zero)
            writer = w
            started?()
        } catch {
            AppLog.error("タイムラプスを始める", error)
            fail("タイムラプスを始められませんでした。")
        }
    }

    private func report() {
        let n = frames
        let cb = onFrame
        Task { @MainActor in cb?(n) }
    }

    /// 途中で止まったときの知らせ（保存できたら「録画を保存しました」の題で出る）
    static let stoppedText = "タイムラプスが途中で止まりました。"

    /// 閉じる。note は止めた理由（中断など。保存できたときに添える）。failure は書き手が失敗したときの知らせ
    private func finish(note: String?, failure: String? = nil) {
        guard recording, !finishing else { return }
        finishing = true
        let done = finished
        let n = frames
        if let w = writer, w.status == .failed, n > 0, let url {
            // 書き手が失敗した：断片を書いた所までは読めることがあるので、確かめてから消す（L2）。
            // コマは撮れているので「1 コマも撮らないうちに」とは言わない
            reset()
            if let done { PartialMovie.salvage(url, message: failure ?? Self.stoppedText, finished: done) }
            return
        }
        guard let w = writer, w.status == .writing, n > 0, let url else {
            writer?.cancelWriting()
            if let url { try? FileManager.default.removeItem(at: url) }
            reset()
            // 1 コマも書いていない：失敗ならその知らせ、中断などで止めたならその理由で「始められなかった」と伝える
            let empty = failure.map { $0 == Self.stoppedText ? "タイムラプスを始められませんでした。" : $0 }
                ?? (note == nil ? "1 コマも撮らないうちに止めました。" : CaptureEngine.notStartedText(note))
            done?(.failure(empty))
            return
        }
        w.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(VideoSpec.timelapseFps)))
        video?.finish()
        w.finishWriting { [weak self] in
            let ok = w.status == .completed
            let error = w.error
            self?.queue.async { self?.reset() }
            if ok {
                done?(.recorded(url, note: failure ?? note))
            } else if let done {
                AppLog.error("タイムラプスを閉じる", error)
                PartialMovie.salvage(url, message: failure ?? Self.stoppedText, finished: done)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func fail(_ message: String) {
        // 途中まで書けていれば、そこまでを残す（黙って捨てない。「保存した」は保存できたあとで出す）
        finish(note: nil, failure: message)
    }

    private func reset() {
        recording = false
        writer = nil
        video = nil
        started = nil
        finished = nil
        nextAt = nil
    }
}
