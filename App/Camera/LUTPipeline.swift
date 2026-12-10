import AVFoundation
import CoreImage
import SwiftUI
import UIKit

/// LUT を当てたプレビューと録画（F15）。
/// カメラのフレームを AVCaptureVideoDataOutput で受け取り、Core Image で LUT を当てて
/// ・プレビュー：縮めて AVSampleBufferDisplayLayer に出す（カメラのプレビューの上に同じ大きさで重ねる）
/// ・録画：AVAssetWriter で 1 コマずつ書く（MovieFileOutput は色を加工できないため。AVAssetWriter の録画が無音なのは Phase 0 の T4b）
/// フレームは縦持ちの向き（回転 90 度）で受け取る。
final class LUTPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "shizuka.lut", qos: .userInitiated)
    let videoOutput = AVCaptureVideoDataOutput()
    let audioOutput = AVCaptureAudioDataOutput()

    private let lock = NSLock()
    private var cube: LUTCube?
    private var strength: Double = 1
    private weak var display: AVSampleBufferDisplayLayer?
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var previewPool: CVPixelBufferPool?
    private var previewSize: CGSize = .zero
    private var formatDescription: CMVideoFormatDescription?
    /// 録画中（このキューの上だけで触る）
    private var writer: LUTMovieWriter?

    /// プレビューの長い辺の上限（画面に出すだけなので縮めて軽くする）
    private static let previewLongSide: CGFloat = 1920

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

    func attach(display layer: AVSampleBufferDisplayLayer) {
        queue.async { self.display = layer }
    }

    /// LUT をやめたときなどに、前のコマを消す
    func clearPreview() {
        queue.async { self.display?.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil) }
    }

    private func current() -> (LUTCube?, Double) {
        lock.lock()
        defer { lock.unlock() }
        return (cube, strength)
    }

    // MARK: - フレーム

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            writer?.appendAudio(sampleBuffer)
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let (cube, strength) = current()
        let input = CIImage(cvPixelBuffer: pb)
        let image = cube.map { LUTApply.apply($0, strength: strength, to: input) } ?? input
        if let writer {
            writer.appendVideo(image, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), at: pts, context: context)
        }
        showPreview(image, at: pts)
    }

    private func showPreview(_ image: CIImage, at pts: CMTime) {
        guard let display else { return }
        let ext = image.extent
        let scale = min(1, Self.previewLongSide / max(ext.width, ext.height))
        let size = CGSize(width: (ext.width * scale).rounded(), height: (ext.height * scale).rounded())
        if size != previewSize || previewPool == nil {
            previewSize = size
            formatDescription = nil
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var pool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool)
            previewPool = pool
        }
        guard let pool = previewPool else { return }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return }
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        context.render(scaled, to: out, bounds: CGRect(origin: .zero, size: size), colorSpace: LUTApply.colorSpace)
        if formatDescription == nil {
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: out, formatDescriptionOut: &formatDescription)
        }
        guard let fd = formatDescription else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: out, formatDescription: fd,
                                                       sampleTiming: &timing, sampleBufferOut: &sb) == noErr, let sb else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        let renderer = display.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sb)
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

/// AVAssetWriter で LUT を当てたコマを書く（LUTPipeline のキューの上だけで使う）
final class LUTMovieWriter {
    private let url: URL
    private let rotation: CGFloat
    private let audioSettings: [String: Any]?
    private let started: () -> Void
    private let finished: (RecordingResult) -> Void

    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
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
            v.expectsMediaDataInRealTime = true
            v.transform = CGAffineTransform(rotationAngle: rotation * .pi / 180)
            let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])
            guard w.canAdd(v) else { return fail("録画の準備ができませんでした") }
            w.add(v)
            if let audioSettings {
                let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                ai.expectsMediaDataInRealTime = true
                if w.canAdd(ai) {
                    w.add(ai)
                    audioInput = ai
                }
            }
            guard w.startWriting() else { return fail("録画を始められませんでした（\(w.error?.localizedDescription ?? "")）") }
            w.startSession(atSourceTime: time)
            writer = w
            videoInput = v
            adaptor = a
            startTime = time
            started()
        } catch {
            fail("録画を始められませんでした（\(error.localizedDescription)）")
        }
    }

    func appendVideo(_ image: CIImage, width: Int, height: Int, at time: CMTime, context: CIContext) {
        guard !finishing, !failed else { return }
        if writer == nil { begin(width: width, height: height, at: time) }
        guard let w = writer, let v = videoInput, let a = adaptor else { return }
        if w.status == .failed { return fail(stoppedMessage(w.error)) }
        guard v.isReadyForMoreMediaData, let pool = a.pixelBufferPool else {
            dropped += 1
            return
        }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else {
            dropped += 1
            return
        }
        context.render(image, to: pb, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                       colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
        if a.append(pb, withPresentationTime: time) {
            lastTime = time
        } else if w.status == .failed {
            fail(stoppedMessage(w.error))
        }
    }

    func appendAudio(_ sb: CMSampleBuffer) {
        guard !finishing, !failed, let w = writer, w.status == .writing, let ai = audioInput, ai.isReadyForMoreMediaData,
              let s = startTime, CMSampleBufferGetPresentationTimeStamp(sb) >= s else { return }
        ai.append(sb)
    }

    func finish() {
        guard !finishing, !failed else { return }
        finishing = true
        guard let w = writer, w.status == .writing else {
            // まだ 1 コマも書いていない
            try? FileManager.default.removeItem(at: url)
            finished(.failure("録画できませんでした（コマを受け取る前に止まりました）"))
            return
        }
        if let l = lastTime { w.endSession(atSourceTime: l) }
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        let dropped = dropped
        w.finishWriting { [url, finished] in
            if w.status == .completed {
                finished(.recorded(url, note: dropped > 0 ? "LUT を当てる処理が追いつかず、\(dropped) コマを落としました。" : nil))
            } else {
                try? FileManager.default.removeItem(at: url)
                finished(.failure("録画を保存できませんでした（\(w.error?.localizedDescription ?? "")）"))
            }
        }
    }

    private func stoppedMessage(_ error: Error?) -> String {
        "録画が止まりました（\(error?.localizedDescription ?? "")）"
    }

    private func fail(_ message: String) {
        guard !failed else { return }
        failed = true
        // 途中まで書けていれば、そこまでを残す
        if let w = writer, w.status == .writing, lastTime != nil {
            videoInput?.markAsFinished()
            audioInput?.markAsFinished()
            w.finishWriting { [url, finished] in
                if w.status == .completed {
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

/// LUT を当てたプレビュー。カメラのプレビューと同じ大きさ・同じ切り取り（aspect fill）で上に重ねる
struct LUTPreview: UIViewRepresentable {
    let pipeline: LUTPipeline

    func makeUIView(context: Context) -> LUTDisplayView {
        let v = LUTDisplayView()
        v.displayLayer.videoGravity = .resizeAspectFill
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        pipeline.attach(display: v.displayLayer)
        return v
    }

    func updateUIView(_ uiView: LUTDisplayView, context: Context) {}
}

final class LUTDisplayView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer {
        // layerClass で必ずこの型になる
        layer as! AVSampleBufferDisplayLayer
    }
}
