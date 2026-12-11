import AVFoundation
import CoreImage
import Metal
import SwiftUI
import UIKit

/// LUT を当てたプレビューと録画（F15）。
/// カメラのフレームを AVCaptureVideoDataOutput で受け取り、Core Image で LUT を当てて
/// ・プレビュー：Metal の層に Core Image で描く（カメラのプレビューの上に同じ大きさで重ねる）
/// ・録画：AVAssetWriter で 1 コマずつ書く（MovieFileOutput は色を加工できないため。AVAssetWriter の録画が無音なのは Phase 0 の T4b）
/// フレームは縦持ちの向き（回転 90 度）で受け取る。
final class LUTPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "shizuka.lut", qos: .userInitiated)
    let videoOutput = AVCaptureVideoDataOutput()
    let audioOutput = AVCaptureAudioDataOutput()

    private let lock = NSLock()
    private var cube: LUTCube?
    private var strength: Double = 1
    /// 写り（F19）。LUT の手前で当てる
    private var look = LookSelection()
    private var aspect = AspectRatio.r4x3
    /// 端末が熱いあいだ、写りの重い効果を外す
    private var light = false
    /// プレビューを描く（メインスレッドで LUTPreview につなぐ）
    let presenter = FramePresenter()
    private var context: CIContext { presenter.context }
    /// 録画中（このキューの上だけで触る）
    private var writer: LUTMovieWriter?

    override init() {
        super.init()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
    }

    func set(cube: LUTCube?, strength: Double) {
        lock.lock()
        self.cube = cube
        self.strength = strength
        lock.unlock()
    }

    /// 写りと、写真の縦横比（その枠に合わせて四隅の暗さなどを掛ける）
    func set(look: LookSelection, aspect: AspectRatio) {
        lock.lock()
        self.look = look
        self.aspect = aspect
        lock.unlock()
    }

    func set(light: Bool) {
        lock.lock()
        self.light = light
        lock.unlock()
    }

    private func current() -> (LUTCube?, Double, LookSelection, AspectRatio, Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (cube, strength, look, aspect, light)
    }

    // MARK: - フレーム

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            writer?.appendAudio(sampleBuffer)
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let (cube, strength, look, aspect, light) = current()
        var input = CIImage(cvPixelBuffer: pb)
        // 録画していないときは、画面の大きさに縮めてから当てる（48MP の写真のフォーマットでもプレビューを軽くする）
        if writer == nil {
            let s = presenter.fillScale(for: input.extent)
            if s < 1 { input = input.transformed(by: CGAffineTransform(scaleX: s, y: s)) }
        }
        // 写り（F19）：レンズ → 本体 → LUT の順。このコマに当てられなかったら、当てる前のコマを出す
        if !look.isEmpty, let k = LookKernels.shared,
           let out = LookRender.preview(input, look: look, aspect: aspect, light: light, k: k) {
            input = out
        }
        let image = cube.map { LUTApply.apply($0, strength: strength, to: input) } ?? input
        if let writer {
            writer.appendVideo(image, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), at: pts, context: context)
        }
        presenter.present(image)
    }

    // MARK: - 録画

    /// 録画を始める。angle は録る向き（RotationCoordinator の水平の角度）。結果は finished で返す（キューの上）
    func startRecording(to url: URL, captureAngle: CGFloat, withAudio: Bool,
                        started: @escaping () -> Void, finished: @escaping (RecordingResult) -> Void) {
        queue.async {
            let audio = withAudio ? self.audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) : nil
            self.writer = LUTMovieWriter(url: url, rotation: captureAngle - 90, audioSettings: audio,
                                         started: started, finished: { result in
                self.queue.async { self.writer = nil }
                finished(result)
            })
        }
    }

    func stopRecording() {
        queue.async { self.writer?.finish() }
    }

    func progress(_ done: @escaping (Int64, Double) -> Void) {
        queue.async {
            guard let w = self.writer else { return done(0, 0) }
            done(w.fileSize, w.seconds)
        }
    }
}

/// AVAssetWriter で LUT を当てたコマを書く（LUTPipeline のキューの上だけで使う）。
/// iOS 27 の書き込みの受け口（inputPixelBufferReceiver・inputReceiver）を使う
final class LUTMovieWriter {
    private let url: URL
    private let rotation: CGFloat
    private let audioSettings: [String: Any]?
    private let started: () -> Void
    private let finished: (RecordingResult) -> Void

    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput.PixelBufferReceiver?
    private var audio: AVAssetWriterInput.SampleBufferReceiver?
    private var pool: CVPixelBufferPool?
    private var startTime: CMTime?
    private var lastTime: CMTime?
    private var finishing = false
    private var failed = false
    /// 書き込みが追いつかずに落としたコマの数（終わったら知らせる）
    private var dropped = 0

    init(url: URL, rotation: CGFloat, audioSettings: [String: Any]?, started: @escaping () -> Void, finished: @escaping (RecordingResult) -> Void) {
        self.url = url
        self.rotation = rotation
        self.audioSettings = audioSettings
        self.started = started
        self.finished = finished
    }

    var seconds: Double {
        guard let s = startTime, let l = lastTime else { return 0 }
        let v = (l - s).seconds
        return v.isFinite ? v : 0
    }

    var fileSize: Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
    }

    private func begin(width: Int, height: Int, at time: CMTime) {
        do {
            let w = try AVAssetWriter(outputURL: url, fileType: .mov)
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ]
            let v = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            v.transform = CGAffineTransform(rotationAngle: rotation * .pi / 180)
            guard w.canAdd(v) else { return fail("録画の準備ができませんでした") }
            video = w.inputPixelBufferReceiver(for: v, pixelBufferAttributes: nil)
            if let audioSettings {
                let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                if w.canAdd(ai) { audio = w.inputReceiver(for: ai) }
            }
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var p: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p) == kCVReturnSuccess, let p else {
                return fail("録画の準備ができませんでした")
            }
            pool = p
            try w.start()
            w.startSession(atSourceTime: time)
            writer = w
            startTime = time
            started()
        } catch {
            fail("録画を始められませんでした（\(error.localizedDescription)）")
        }
    }

    func appendVideo(_ image: CIImage, width: Int, height: Int, at time: CMTime, context: CIContext) {
        guard !finishing, !failed else { return }
        if writer == nil { begin(width: width, height: height, at: time) }
        guard let w = writer, let video, let pool else { return }
        if w.status == .failed { return fail(stoppedMessage(w.error)) }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else {
            dropped += 1
            return
        }
        context.render(image, to: pb, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                       colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
        do {
            // 受け口が詰まっているときは false（そのコマは落とす。カメラのコマは待たせられない）
            if try video.appendImmediately(CVReadOnlyPixelBuffer(unsafeBuffer: pb), with: time) {
                lastTime = time
            } else {
                dropped += 1
            }
        } catch {
            fail(stoppedMessage(w.error ?? error))
        }
    }

    func appendAudio(_ sb: CMSampleBuffer) {
        guard !finishing, !failed, let w = writer, w.status == .writing, let audio,
              let s = startTime, CMSampleBufferGetPresentationTimeStamp(sb) >= s else { return }
        do {
            // 詰まっているときに落とした音は戻せないが、映像の時刻は保たれる
            _ = try audio.appendImmediately(CMReadySampleBuffer(unsafeBuffer: sb))
        } catch {
            fail(stoppedMessage(w.error ?? error))
        }
    }

    func finish() {
        guard !finishing, !failed else { return }
        finishing = true
        guard let w = writer, w.status == .writing, let last = lastTime else {
            writer?.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            finished(.failure("録画できませんでした（コマを書く前に止まりました）"))
            return
        }
        close(w, at: last) { [url, finished, dropped] ok, error in
            if ok {
                finished(.recorded(url, note: dropped > 0 ? "LUT を当てる処理が追いつかず、\(dropped) コマを落としました。" : nil))
            } else {
                try? FileManager.default.removeItem(at: url)
                finished(.failure("録画を保存できませんでした（\(error?.localizedDescription ?? "")）"))
            }
        }
    }

    private func close(_ w: AVAssetWriter, at last: CMTime, done: @escaping (Bool, Error?) -> Void) {
        w.endSession(atSourceTime: last)
        video?.finish()
        audio?.finish()
        w.finishWriting {
            done(w.status == .completed, w.error)
        }
    }

    private func stoppedMessage(_ error: Error?) -> String {
        "録画が止まりました（\(error?.localizedDescription ?? "")）"
    }

    private func fail(_ message: String) {
        guard !failed else { return }
        failed = true
        // 途中まで書けていれば、そこまでを残す（黙って捨てない）
        if let w = writer, w.status == .writing, let last = lastTime {
            close(w, at: last) { [url, finished] ok, _ in
                if ok {
                    finished(.recorded(url, note: message + "そこまでを保存しました。"))
                } else {
                    try? FileManager.default.removeItem(at: url)
                    finished(.failure(message))
                }
            }
            return
        }
        writer?.cancelWriting()
        try? FileManager.default.removeItem(at: url)
        finished(.failure(message))
    }
}

/// CIImage を Metal の層に、層いっぱい（aspect fill）に描く。LUT のプレビューと前後同時撮影で使う
final class FramePresenter: @unchecked Sendable {
    private let device = MTLCreateSystemDefaultDevice()
    private let commandQueue: MTLCommandQueue?
    let context: CIContext
    private let lock = NSLock()
    private weak var layer: CAMetalLayer?
    private var size: CGSize = .zero
    /// GPU に渡したまま終わっていないコマの数の上限（超えたらそのコマは描かない）
    private let inFlight = DispatchSemaphore(value: 3)

    init() {
        commandQueue = device?.makeCommandQueue()
        context = device.map { CIContext(mtlDevice: $0, options: [.cacheIntermediates: false]) }
            ?? CIContext(options: [.cacheIntermediates: false])
    }

    /// 描く層を受け取る（メインスレッドから）
    func attach(_ layer: CAMetalLayer) {
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = false
        layer.colorspace = LUTApply.colorSpace
        lock.lock()
        self.layer = layer
        lock.unlock()
    }

    /// 層の画素の大きさ（メインスレッドから）
    func resized(_ size: CGSize) {
        lock.lock()
        self.size = size
        lock.unlock()
    }

    /// 画像を層いっぱい（aspect fill）に描くときの倍率。層の大きさがまだ分からなければ 1
    func fillScale(for ext: CGRect) -> CGFloat {
        lock.lock()
        let size = self.size
        lock.unlock()
        guard size.width > 0, size.height > 0, ext.width > 0, ext.height > 0 else { return 1 }
        return max(size.width / ext.width, size.height / ext.height)
    }

    /// 1 コマ描く（どのスレッドからでもよい）
    func present(_ image: CIImage) {
        lock.lock()
        let layer = self.layer
        let size = self.size
        lock.unlock()
        guard let layer, size.width > 0, size.height > 0, let commandQueue else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let drawable = layer.nextDrawable(), let cb = commandQueue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let sem = inFlight
        cb.addCompletedHandler { _ in sem.signal() }
        let ext = image.extent
        let scale = max(size.width / ext.width, size.height / ext.height)
        let tx = (size.width - ext.width * scale) / 2 - ext.minX * scale
        let ty = (size.height - ext.height * scale) / 2 - ext.minY * scale
        let placed = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: tx, y: ty)))
        let dest = CIRenderDestination(width: Int(size.width), height: Int(size.height), pixelFormat: layer.pixelFormat,
                                       commandBuffer: cb, mtlTextureProvider: { drawable.texture })
        do {
            _ = try context.startTask(toRender: placed, from: CGRect(origin: .zero, size: size), to: dest, at: .zero)
            cb.present(drawable)
        } catch {
            // このコマは描けなかった（次のコマで描き直す）
        }
        cb.commit()
    }
}

/// FramePresenter で描くプレビュー。カメラのプレビューと同じ大きさ・同じ切り取り（aspect fill）
struct FramePreview: UIViewRepresentable {
    let presenter: FramePresenter

    func makeUIView(context: Context) -> FrameDisplayView {
        let v = FrameDisplayView()
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        v.isOpaque = false
        presenter.attach(v.metalLayer)
        v.onSize = { [presenter] in presenter.resized($0) }
        return v
    }

    func updateUIView(_ uiView: FrameDisplayView, context: Context) {}
}

final class FrameDisplayView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var metalLayer: CAMetalLayer {
        // layerClass で必ずこの型になる
        layer as! CAMetalLayer
    }
    var onSize: ((CGSize) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        metalLayer.drawableSize = size
        onSize?(size)
    }
}
