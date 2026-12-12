import AVFoundation
import CoreImage
import ImageIO
import Metal
import SwiftUI
import UIKit

/// LUT を当てたプレビューと録画（F15）。
/// カメラのフレームを AVCaptureVideoDataOutput で受け取り、Core Image で LUT を当てて
/// ・プレビュー：Metal の層に Core Image で描く（カメラのプレビューの上に同じ大きさで重ねる）
/// ・録画：AVAssetWriter で 1 コマずつ書く（MovieFileOutput は色を加工できないため。AVAssetWriter の録画が無音なのは Phase 0 の T4b）
/// フレームは縦持ちの向き（回転 90 度）で受け取る。
final class LUTPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate,
                         AVCaptureDepthDataOutputDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "shizuka.lut", qos: .userInitiated)
    let videoOutput = AVCaptureVideoDataOutput()
    let audioOutput = AVCaptureAudioDataOutput()

    private let lock = NSLock()
    private var cube: LUTCube?
    private var strength: Double = 1
    /// 写り（F19）。LUT の手前で当てる
    private var look = LookSelection()
    /// 写真の縦横比（その枠に合わせて四隅の暗さなどを掛ける）。ビデオは nil（コマの全体に掛ける）
    private var aspect: AspectRatio?
    /// 端末が熱いあいだ、写りの重い効果を外す
    private var light = false
    /// コマ（縦持ちの向きで届く）を、見たときの向きにする回し方。光の筋を「見た向きの横」に伸ばすのに使う
    private var upright = CGImagePropertyOrientation.up
    /// プレビューを描く（メインスレッドで LUTPreview につなぐ）
    let presenter = FramePresenter()
    private var context: CIContext { presenter.context }
    /// 録画中（このキューの上だけで触る）
    private var writer: LUTMovieWriter?
    /// 録画を始めたときの「軽くする」と向き。録画中は写りを変えない（1 本の中で見た目が変わらないように。docs/02 F19）
    private var recordingLight = false
    private var recordingUpright = CGImagePropertyOrientation.up
    /// 録画中に最後に書いたコマ（録画中の静止画に使う。画面のまま撮る）
    private var lastWritten: CVPixelBuffer?
    // 年代の写り（F20。このキューの上だけで触る）
    /// 乱数のもと（プレビューは動かし始めたときに、録画は録画ごとに決める）
    private var eraSeed = EraClock.newSeed()
    /// コマの番号（録画を始めたら 0 から数え直す）
    private var eraFrame = 0
    /// 録画の最初のコマの時刻（年代の写りの動きを録画の始めから数える）
    private var eraStart: CMTime?
    /// 録画を始めた日の日付（日をまたいでも替えない）
    private var recordingDate: String?
    /// 15fps 相当に見せるときに、2 回目に出す前のコマ（ガラケー風）。記録するコマと画面に出すコマ（前面で日付の向きが違う）
    private var heldFrame: (record: CIImage, shown: CIImage)?

    // プレビューの背景のボケ（F19。ポートレート）
    /// CaptureEngine が決める設定（lock で守る）
    private struct LiveSettings {
        /// 粗い奥行き（AVCaptureDepthDataOutput）をつないでいる
        var on = false
        /// 奥行きが横向きのまま届く（時計回りに 90 度回して読む）
        var rotate = false
        /// タップで合わせたピントの点（コマの 0〜1 の座標、左上が原点）。無ければ顔、顔も無ければ中央
        var focus: CGPoint?
        /// 35mm 判に換算した、いまの画角の焦点距離（mm）
        var focal35 = 24.0
    }
    private var liveSettings = LiveSettings()
    /// 状態が変わったとき（このキューの上で呼ぶ）
    var onBokehPreview: ((BokehPreview) -> Void)?
    // ここから下は、このキューの上だけで触る
    private var liveDepth: (map: LookBokeh.DepthMap, time: CMTime)?
    private var liveFocus: Double?
    private var liveStage: LookBokeh.Stage?
    private var liveState = BokehPreview.none
    private var liveFrames = 0
    private var liveLatency = 0.0
    private var liveFailures = 0
    /// ボケを出したいのに使える奥行きが無い状態が始まった時刻
    private var liveWaiting: CMTime?
    private var faceFocus: CGPoint?
    private var faceChecked = CMTime.invalid

    /// コマを受け取ってから画面に出るまでの平均がこれを超えたら、プレビューのボケをやめる（秒。仮の値：1 秒に 10 コマを下回る）
    static let liveSlowLimit = 0.1
    /// 最初のコマは準備で遅いので数えない。そのあと、この数だけ測ってから判定する
    static let liveWarmup = 15
    static let liveSamples = 30
    /// 奥行きが届かないまま、この秒数たったら「奥行きを取れていない」とする
    static let liveDepthWait = 1.0
    /// 顔を探し直す間隔（秒）
    static let faceInterval = 0.5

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

    /// 写りと、写真の縦横比（その枠に合わせて四隅の暗さなどを掛ける。ビデオは nil）
    func set(look: LookSelection, aspect: AspectRatio?) {
        lock.lock()
        self.look = look
        self.aspect = aspect
        lock.unlock()
    }

    /// 端末の向き（録る向きの角度。縦持ちで 90）
    func set(captureAngle: CGFloat) {
        lock.lock()
        upright = Self.orientation(rotation: captureAngle - 90)
        lock.unlock()
    }

    /// 縦持ちの向きのコマを時計回りに rotation 度回すと見たときの向きになる、というときの回し方
    static func orientation(rotation: CGFloat) -> CGImagePropertyOrientation {
        switch ((Int(rotation.rounded()) % 360) + 360) % 360 {
        case 90: return .right
        case 180: return .down
        case 270: return .left
        default: return .up
        }
    }

    func set(light: Bool) {
        lock.lock()
        self.light = light
        lock.unlock()
    }

    private func current() -> (LUTCube?, Double, LookSelection, AspectRatio?, Bool, CGImagePropertyOrientation) {
        lock.lock()
        defer { lock.unlock() }
        return (cube, strength, look, aspect, light, upright)
    }

    // MARK: - プレビューの背景のボケ（F19。ポートレート）

    /// 粗い奥行きをつないだ・外した（CaptureEngine から）。rotate は、奥行きが横向きのまま届くとき true
    func setLive(on: Bool, rotate: Bool = false) {
        lock.lock()
        liveSettings.on = on
        liveSettings.rotate = rotate
        lock.unlock()
        queue.async {
            self.liveDepth = nil
            self.liveFocus = nil
            self.liveState = .none
            self.liveFrames = 0
            self.liveFailures = 0
            self.liveWaiting = nil
            self.faceFocus = nil
            self.faceChecked = .invalid
            if !on { self.liveStage = nil }
        }
    }

    /// タップで合わせたピントの点（コマの 0〜1 の座標、左上が原点。中央の自動に戻ったら nil）と、いまの画角
    func setLive(focus: CGPoint?) {
        lock.lock()
        liveSettings.focus = focus
        lock.unlock()
    }

    func setLive(focal35: Double) {
        lock.lock()
        liveSettings.focal35 = focal35
        lock.unlock()
    }

    func depthDataOutput(_ output: AVCaptureDepthDataOutput, didOutput depthData: AVDepthData, timestamp: CMTime, connection: AVCaptureConnection) {
        lock.lock()
        let s = liveSettings
        lock.unlock()
        guard s.on else { return }
        // 写しを作って持つ（届いた奥行きそのものは持ち続けない）。測れた所が少ない奥行きは使わない
        liveDepth = LookBokeh.DepthMap(depthData, rotate: s.rotate).map { (map: $0, time: timestamp) }
    }

    private func report(_ state: BokehPreview) {
        guard liveState != state else { return }
        liveState = state
        onBokehPreview?(state)
    }

    private func stage(_ size: CGSize) -> LookBokeh.Stage? {
        if let s = liveStage, s.size == size { return s }
        liveStage = LookBokeh.Stage(size: size, context: LookPhoto.context)
        return liveStage
    }

    /// このコマに当てる、プレビューのボケの材料。出さない・出せないときは nil（理由は状態で知らせる）
    private func liveInput(for pb: CVPixelBuffer, at pts: CMTime, upright: CGImagePropertyOrientation, light: Bool) -> LookBokeh.Live? {
        lock.lock()
        let s = liveSettings
        lock.unlock()
        // 重くてやめた・作れなくてやめたあとは、つなぎ直すまで出さない
        guard s.on, liveState != .slow, liveState != .failed else { return nil }
        if light {
            // 熱いあいだは出さない（重いので）。注意の帯が出ている
            report(.hot)
            return nil
        }
        guard let d = liveDepth, abs((pts - d.time).seconds) < 0.5 else {
            let since = liveWaiting ?? pts
            liveWaiting = since
            if (pts - since).seconds > Self.liveDepthWait { report(.noDepth) }
            return nil
        }
        liveWaiting = nil
        // ピントの位置：タップした点 → いちばん大きい顔（ときどき探し直す）→ 中央。写真と同じ順
        var point = s.focus
        if point == nil {
            if !faceChecked.isValid || abs((pts - faceChecked).seconds) > Self.faceInterval {
                faceChecked = pts
                faceFocus = LookBokeh.faceCenter(in: pb, upright: upright)
            }
            point = faceFocus
        }
        guard let target = point.flatMap({ d.map.median(around: $0, half: 0.04) })
                ?? d.map.median(around: CGPoint(x: 0.5, y: 0.5), half: 0.05) else {
            report(.noDepth)
            return nil
        }
        // ピントの位置が奥行きの揺れでちらつかないよう、少しずつ寄せる
        let focus = liveFocus.map { $0 + (target - $0) * 0.35 } ?? target
        liveFocus = focus
        return LookBokeh.Live(depth: d.map, focus: focus, focal35: s.focal35, stage: { [weak self] in self?.stage($0) })
    }

    /// ボケを当てたコマが画面に出るまでにかかった時間（秒）。平均が上限を超えたら、重すぎるとしてやめる
    private func liveMeasured(_ seconds: Double) {
        guard liveState == .on else { return }
        liveFrames += 1
        guard liveFrames > Self.liveWarmup else { return }
        liveLatency = liveFrames == Self.liveWarmup + 1 ? seconds : liveLatency * 0.9 + seconds * 0.1
        if liveFrames >= Self.liveWarmup + Self.liveSamples, liveLatency > Self.liveSlowLimit {
            report(.slow)
        }
    }

    // MARK: - フレーム

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            writer?.appendAudio(sampleBuffer)
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let began = CACurrentMediaTime()
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let (cube, strength, look, aspect, liveLight, liveUpright) = current()
        let light = writer != nil ? recordingLight : liveLight
        let upright = writer != nil ? recordingUpright : liveUpright
        var input = CIImage(cvPixelBuffer: pb)
        // 録画していないときは、画面の大きさに縮めてから当てる（48MP の写真のフォーマットでもプレビューを軽くする）
        if writer == nil {
            let s = presenter.fillScale(for: input.extent)
            if s < 1 { input = input.transformed(by: CGAffineTransform(scaleX: s, y: s)) }
        }
        // 年代の写り（F20）の時刻：録画は始めからの秒、プレビューはコマの時刻
        if writer != nil, eraStart == nil { eraStart = pts }
        let seconds = writer != nil ? (pts - (eraStart ?? pts)).seconds : pts.seconds
        let clock = EraClock(seconds: seconds.isFinite ? seconds : 0, frame: eraFrame, seed: eraSeed)
        eraFrame += 1
        // ガラケー風のビデオは同じコマを 2 回ずつ出して 15fps 相当に見せる（記録は 30fps のまま）
        let halfRate = aspect == nil && look.body?.era?.halfRate == true
        if !halfRate { heldFrame = nil }
        // 前面カメラで画面だけ左右を反転して描くとき、日付（F20）は反転させずに右下に読める向きで出す（design-spec F20）。
        // 記録・保存には反転しない日付を入れ、画面にはその分を別に重ねる
        let previewMirrored = look.date && presenter.isMirrored
        // ビデオの日付は画面では別に重ねる（下の dateOnScreen）
        let dateOnScreen = look.date && aspect == nil
        var bokehShown = false
        var image: CIImage
        var shown: CIImage
        if halfRate, clock.frame % 2 == 1, let held = heldFrame {
            image = held.record
            shown = held.shown
        } else {
            // 写り（F19）：レンズ → 本体 → LUT の順。このコマに当てられなかったら、当てる前のコマを出す
            if !look.isEmpty, let k = LookKernels.shared {
                // ポートレートでレンズを選んでいるとき、粗い奥行きで背景のボケの軽い近似を出す
                let live = look.lens != nil && writer == nil ? liveInput(for: pb, at: pts, upright: upright, light: light) : nil
                if let out = LookRender.preview(input, look: look, aspect: aspect, upright: upright, light: light, live: live, clock: clock, k: k) {
                    input = out.image
                    if live != nil {
                        if out.bokehFailed {
                            // 続けて作れないときは、黙って続けずにやめて知らせる
                            liveFailures += 1
                            if liveFailures >= 5 { report(.failed) }
                        } else {
                            liveFailures = 0
                            bokehShown = true
                            report(.on)
                        }
                    }
                }
            }
            let base = cube.map { LUTApply.apply($0, strength: strength, to: input) } ?? input
            image = base
            shown = base
            // 日付（F20）は LUT のあと。録画中は録画を始めた日の日付
            if look.date {
                let text = recordingDate ?? EraDate.text(for: Date())
                if let stamped = LookRender.stampDate(base, text: text, aspect: aspect, upright: upright) {
                    image = stamped
                    // ビデオ（aspect が nil）は、コマの右下がシャッターの列に隠れるので、画面には日付を入れずに
                    // カメラの画面が下の行の上に重ねる（design-spec F20。記録には右下に入る）
                    if !dateOnScreen { shown = stamped }
                }
                // 画面が左右を反転するので、反転したコマに日付を入れてから戻す（画面で反転されると読める向きで右下に出る）
                if previewMirrored, !dateOnScreen, let stamped = LookRender.stampDate(Self.mirrorX(base), text: text, aspect: aspect, upright: upright) {
                    shown = Self.mirrorX(stamped)
                }
            }
            if halfRate { heldFrame = (image, shown) }
        }
        if let writer {
            if let written = writer.appendVideo(image, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), at: pts, context: context) {
                lastWritten = written
                if previewMirrored || dateOnScreen {
                    // 記録したコマを画面に出すと、日付が裏返る・隠れる所に出るので、画面用のコマを描く
                    presenter.present(shown, detach: true)
                } else {
                    // 記録に書いたコマをそのまま画面にも出す（同じ計算を 2 回しない。画面と記録が同じ画素になる）
                    presenter.present(CIImage(cvPixelBuffer: written, options: [.colorSpace: LUTMovieWriter.colorSpace]), detach: true)
                }
                // ガラケー風（15fps 相当）で次に出し直すコマも、カメラのバッファではなく書いたコマを持つ（A6）
                if halfRate, !(previewMirrored || dateOnScreen) {
                    let w = CIImage(cvPixelBuffer: written, options: [.colorSpace: LUTMovieWriter.colorSpace])
                    heldFrame = (w, w)
                }
                return
            }
        }
        if bokehShown {
            presenter.present(shown) { [weak self] in
                let seconds = CACurrentMediaTime() - began
                self?.queue.async { self?.liveMeasured(seconds) }
            }
        } else {
            // 録画中（書き手の準備中など）は、カメラのバッファをすぐ返せるように写しを作ってから描く（A6）
            presenter.present(shown, detach: writer != nil)
        }
    }

    /// カメラの出力が、加工が遅れたコマを捨てたとき（alwaysDiscardsLateVideoFrames）。録画中なら記録から抜けたコマとして数える（F37）
    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard output === videoOutput else { return }
        writer?.frameDropped(at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    /// 左右を反転する（範囲は同じまま）
    private static func mirrorX(_ image: CIImage) -> CIImage {
        let e = image.extent
        return image.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: e.minX + e.maxX, ty: 0))
    }

    // MARK: - 録画

    /// 録画を始める。angle は録る向き（RotationCoordinator の水平の角度）。結果は finished で返す（キューの上）
    func startRecording(to url: URL, captureAngle: CGFloat, withAudio: Bool, dropAction: DropAction, onDrop: @escaping () -> Void,
                        onAudioChanged: @escaping () -> Void,
                        started: @escaping () -> Void, finished: @escaping (RecordingResult) -> Void) {
        queue.async {
            let audio = withAudio ? self.audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) : nil
            let (cube, _, look, _, light, _) = self.current()
            self.recordingLight = light
            self.recordingUpright = Self.orientation(rotation: captureAngle - 90)
            self.lastWritten = nil
            // 年代の写り（F20）：動きの規則と日付を録画ごとに決める
            self.eraSeed = EraClock.newSeed()
            self.eraFrame = 0
            self.eraStart = nil
            self.heldFrame = nil
            self.recordingDate = look.date ? EraDate.text(for: Date()) : nil
            let effect = look.isEmpty ? "LUT" : cube == nil ? "写り" : "写りと LUT"
            self.writer = LUTMovieWriter(url: url, rotation: captureAngle - 90, audioSettings: audio, effect: effect,
                                         dropAction: dropAction, onDrop: onDrop, onAudioChanged: onAudioChanged,
                                         started: started, finished: { result in
                self.queue.async {
                    self.writer = nil
                    self.lastWritten = nil
                    self.eraStart = nil
                    self.recordingDate = nil
                }
                finished(result)
            })
        }
    }

    /// 録画を止める。note は止めた理由（端末が熱くなった、など。利用者に知らせる）
    func stopRecording(note: String? = nil) {
        queue.async { self.writer?.finish(note: note) }
    }

    /// まだ最初のコマを書いていない録画だけを閉じる（始まらないときの見張り用）。
    /// 始まったかは書き込みと同じキューの上で見るので、始まった直後の録画を止めることはない
    func stopIfNotStarted() {
        queue.async {
            guard let w = self.writer, !w.hasStarted else { return }
            w.finish()
        }
    }

    /// 録画中の静止画（F19）：いま記録しているコマ（写り・LUT を当てた画面のまま）を HEIF にする。録画中でなければ nil
    func snapshot(_ done: @escaping (Data?) -> Void) {
        queue.async {
            guard self.writer != nil, let pb = self.lastWritten else { return done(nil) }
            let image = CIImage(cvPixelBuffer: pb, options: [.colorSpace: LUTMovieWriter.colorSpace]).oriented(self.recordingUpright)
            // アルファの面を持たない HEIF にする（A10）
            done(OpaqueImage.heif(image, context: self.context, colorSpace: LUTApply.colorSpace))
        }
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
    /// 当てているもの（コマを落としたときの知らせに使う。「LUT」「写り」など）
    private let effect: String
    private let started: () -> Void
    private let finished: (RecordingResult) -> Void

    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput.PixelBufferReceiver?
    private var audio: AVAssetWriterInput.SampleBufferReceiver?
    private var pool: CVPixelBufferPool?
    private var startTime: CMTime?
    /// 最初のコマを書いて記録が始まったか
    var hasStarted: Bool { startTime != nil }
    private var lastTime: CMTime?
    /// 最後に書いたコマの 1 つ前の時刻（最後のコマの長さを決めるのに使う）
    private var prevTime: CMTime?
    private var finishing = false
    private var failed = false
    /// 書き込みが追いつかずに落としたコマの数（終わったら知らせる）
    private var dropped = 0
    /// 記録が始まる（最初のコマの時刻が決まる）前に届いた音。始まったら、その時刻より後の分を書く（A4）。
    /// 書き手の準備のあいだに届いた音を捨てると、録画の最初の音が欠ける。持ちすぎないよう、新しい方から 1 秒分だけ持つ
    private var pendingAudio: [CMSampleBuffer] = []
    static let pendingAudioSeconds = 1.0

    /// 記録の色（SDR、BT.709）
    static let colorSpace = CGColorSpace(name: CGColorSpace.itur_709)!

    /// コマが落ちたときの動き（F37）と、録画中に知らせるとき 1 回だけ呼ぶもの（書き込みのキューの上で呼ぶ）
    private let dropAction: DropAction
    private let onDrop: (() -> Void)?
    /// 録画の途中でマイクの音の形式（サンプルレート・チャンネル数）が変わったとき、1 回だけ呼ぶ（L5）
    private let onAudioChanged: (() -> Void)?
    /// 最初に届いた音の形式。違う形式の音を書くと書き手が失敗するので、変わったらそこからの音は書かない（L5）
    private var audioFormat: (rate: Double, channels: UInt32)?
    private var audioChanged = false

    init(url: URL, rotation: CGFloat, audioSettings: [String: Any]?, effect: String = "LUT",
         dropAction: DropAction = .notify, onDrop: (() -> Void)? = nil, onAudioChanged: (() -> Void)? = nil,
         started: @escaping () -> Void, finished: @escaping (RecordingResult) -> Void) {
        self.url = url
        self.rotation = rotation
        self.audioSettings = audioSettings
        self.effect = effect
        self.dropAction = dropAction
        self.onDrop = onDrop
        self.onAudioChanged = onAudioChanged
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
            // 書き手の準備（数十〜数百ミリ秒）のあいだにカメラが捨てたコマは、記録の始まりより前なので数えない。
            // そのため記録は、準備が終わったあとの次のコマから始める（appendVideo）
            // 2 秒ごとに断片を書く。アプリや拡張が途中で終わっても、書いた所までは読めるファイルが残る（L2・L6）
            w.movieFragmentInterval = PartialMovie.fragmentInterval
            try w.start()
            writer = w
        } catch {
            fail("録画を始められませんでした（\(error.localizedDescription)）")
        }
    }

    /// 1 コマ書く。書けたら、書いたコマ（加工した画素）を返す
    @discardableResult
    func appendVideo(_ image: CIImage, width: Int, height: Int, at time: CMTime, context: CIContext) -> CVPixelBuffer? {
        guard !finishing, !failed else { return nil }
        if writer == nil {
            begin(width: width, height: height, at: time)
            return nil
        }
        guard let w = writer, let video, let pool else { return nil }
        if w.status == .failed {
            fail(stoppedMessage(w.error))
            return nil
        }
        if startTime == nil {
            w.startSession(atSourceTime: time)
            startTime = time
            started()
            // 始まる前に届いていた音のうち、記録の始まりより後の分を書く（A4）
            let waiting = pendingAudio
            pendingAudio = []
            for sb in waiting { appendAudio(sb) }
        }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else {
            frameDropped()
            return nil
        }
        context.render(image, to: pb, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                       colorSpace: Self.colorSpace)
        do {
            // 受け口が詰まっているときは false（そのコマは落とす。カメラのコマは待たせられない）
            if try video.appendImmediately(CVReadOnlyPixelBuffer(unsafeBuffer: pb), with: time) {
                prevTime = lastTime
                lastTime = time
                return pb
            }
            frameDropped()
        } catch {
            fail(stoppedMessage(w.error ?? error))
        }
        return nil
    }

    /// コマが 1 つ落ちた（書き込みが詰まった、またはカメラの出力が遅れたコマを捨てた）。設定（F37）に合わせて止める・知らせる
    /// time は捨てたコマの時刻（分かるとき）。記録の始まりより前のコマは記録から抜けていないので数えない
    func frameDropped(at time: CMTime? = nil) {
        guard !finishing, !failed, hasStarted else { return }
        if let time, let s = startTime, time.isValid, time < s { return }
        dropped += 1
        switch dropAction {
        case .stop:
            finish(note: "\(effect) を当てる処理が追いつかず、コマが落ちたので録画を止めました。そこまでを保存しました。")
        case .notify:
            if dropped == 1 { onDrop?() }
        case .ignore:
            break
        }
    }

    func appendAudio(_ sb: CMSampleBuffer) {
        guard !finishing, !failed, !audioChanged else { return }
        // AirPods をつないだ・外したなどで音の形式が変わったら、書き手を失敗させずに、そこからの音を書かない（L5）
        if let desc = CMSampleBufferGetFormatDescription(sb),
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
            if let first = audioFormat {
                if first.rate != asbd.mSampleRate || first.channels != asbd.mChannelsPerFrame {
                    audioChanged = true
                    pendingAudio = []
                    onAudioChanged?()
                    return
                }
            } else {
                audioFormat = (asbd.mSampleRate, asbd.mChannelsPerFrame)
            }
        }
        guard let s = startTime else {
            // まだ記録が始まっていない：始まるまで持っておく（古い分から捨てて 1 秒分まで）
            let pts = CMSampleBufferGetPresentationTimeStamp(sb)
            pendingAudio.append(sb)
            if pts.isValid {
                pendingAudio.removeAll { (pts - CMSampleBufferGetPresentationTimeStamp($0)).seconds > Self.pendingAudioSeconds }
            }
            return
        }
        guard let w = writer, w.status == .writing, let audio, CMSampleBufferGetPresentationTimeStamp(sb) >= s else { return }
        do {
            // 詰まっているときに落とした音は戻せないが、映像の時刻は保たれる
            _ = try audio.appendImmediately(CMReadySampleBuffer(unsafeBuffer: sb))
        } catch {
            fail(stoppedMessage(w.error ?? error))
        }
    }

    /// 録画を閉じる。note は止めた理由（利用者が止めたのでなければ。保存したあとで知らせる）
    func finish(note: String? = nil) {
        guard !finishing, !failed else { return }
        if let w = writer, w.status == .failed {
            // 書き手がもう失敗している：理由をそのまま伝える（「コマを書く前に止まった」ではない）
            fail(stoppedMessage(w.error))
            return
        }
        finishing = true
        pendingAudio = []
        guard let w = writer, w.status == .writing, let last = lastTime else {
            writer?.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            finished(.failure("録画できませんでした（コマを書く前に止まりました）"))
            return
        }
        close(w, at: last) { [url, finished, dropped, effect, dropAction] ok, error in
            if ok {
                var notes = note.map { [$0] } ?? []
                // 「何もしない」を選んでいるときは、落ちた数も知らせない（F37）
                if dropped > 0, dropAction != .ignore { notes.append("\(effect) を当てる処理が追いつかず、\(dropped) コマを落としました。") }
                finished(.recorded(url, note: notes.isEmpty ? nil : notes.joined(separator: "\n")))
            } else {
                // 閉じられなくても、断片を書いた所までは読めることがある（L2）
                PartialMovie.salvage(url, message: "録画を閉じられませんでした（\(error?.localizedDescription ?? "")）。", finished: finished)
            }
        }
    }

    private func close(_ w: AVAssetWriter, at last: CMTime, done: @escaping (Bool, Error?) -> Void) {
        // 最後のコマにも 1 コマ分の長さを持たせる（最後の時刻で閉じると、そのコマの長さが 0 になり、あとの音も切れる）
        var end = last
        if let prev = prevTime, last > prev { end = last + (last - prev) }
        w.endSession(atSourceTime: end)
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
        pendingAudio = []
        // 途中まで書けていれば、そこまでを残す（黙って捨てない）
        if let w = writer, w.status == .writing, let last = lastTime {
            close(w, at: last) { [url, finished] ok, _ in
                if ok {
                    finished(.recorded(url, note: message + "そこまでを保存しました。"))
                } else {
                    PartialMovie.salvage(url, message: message, finished: finished)
                }
            }
            return
        }
        if let w = writer, w.status == .failed {
            // 書き手が失敗した：断片を書いた所までは読めることがあるので、確かめてから消す（L2）
            PartialMovie.salvage(url, message: message, finished: finished)
            return
        }
        writer?.cancelWriting()
        try? FileManager.default.removeItem(at: url)
        finished(.failure(message))
    }
}

/// マイクが変わって、そこからの音を書かなかったときの知らせ（L5）
let audioChangedNote = "マイクが変わったため、ここからの音は入っていません"

/// 途中で止まった録画のファイル（L2）。AVAssetWriter に断片を書かせておき、失敗したときは読める所まで残す
enum PartialMovie {
    /// 断片を書く間隔
    static let fragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

    /// 失敗した書き手のファイルに長さがあれば、message を添えて保存に回す。無ければ消して失敗を伝える
    static func salvage(_ url: URL, message: String, finished: @escaping (RecordingResult) -> Void) {
        Task.detached {
            let seconds = (try? await AVURLAsset(url: url).load(.duration))?.seconds ?? 0
            if seconds.isFinite, seconds > 0 {
                finished(.recorded(url, note: message + "そこまでを保存しました。"))
            } else {
                try? FileManager.default.removeItem(at: url)
                finished(.failure(message))
            }
        }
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
    /// 左右を反転して描く（前面カメラ：カメラのプレビューは鏡のように映るが、受け取るコマは反転していないため）
    private var mirrored = false
    /// GPU に渡したまま終わっていないコマの数の上限（超えたらそのコマは描かない）
    private let inFlight = DispatchSemaphore(value: 3)
    /// 描く処理のキュー。nextDrawable() は画面の切り替わりまで待つことがあるので、録画（コマを書く）キューでは呼ばない（C9）
    private let drawQueue = DispatchQueue(label: "shizuka.frame.draw", qos: .userInitiated)
    /// 描く処理を積んだまま、まだ始まっていない（lock で守る）。積んであれば次のコマは描かずに捨てる
    private var drawPending = false
    /// 画面に出す色（Display P3。sRGB の外の色を切らない。A7）
    static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    /// 画面の大きさに縮めた写しを置くバッファ（detach。lock で守る）
    private var detachPool: CVPixelBufferPool?
    private var detachSize: CGSize = .zero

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
        layer.colorspace = Self.displayP3
        lock.lock()
        self.layer = layer
        lock.unlock()
    }

    func set(mirrored: Bool) {
        lock.lock()
        self.mirrored = mirrored
        lock.unlock()
    }

    /// 左右を反転して描いているか（どのスレッドからでもよい）
    var isMirrored: Bool {
        lock.lock()
        defer { lock.unlock() }
        return mirrored
    }

    /// 層の画素の大きさ（メインスレッドから）
    func resized(_ size: CGSize) {
        lock.lock()
        self.size = size
        lock.unlock()
    }

    /// 層の画素の大きさ（どのスレッドからでもよい）。まだ分からなければ zero（カメラごとの同時撮影の並べたプレビューを画面の形で作るのに使う。F68）
    var layerSize: CGSize {
        lock.lock()
        defer { lock.unlock() }
        return size
    }

    /// 画像を層いっぱい（aspect fill）に描くときの倍率。層の大きさがまだ分からなければ 1
    func fillScale(for ext: CGRect) -> CGFloat {
        lock.lock()
        let size = self.size
        lock.unlock()
        guard size.width > 0, size.height > 0, ext.width > 0, ext.height > 0 else { return 1 }
        return max(size.width / ext.width, size.height / ext.height)
    }

    /// 1 コマ描く（どのスレッドからでもよい）。done は、描き終わったとき（描かなかったコマでは呼ばない）
    /// 描くのは drawQueue の上（呼んだキューは待たせない）。前のコマをまだ描き始めていなければ、このコマは描かない。
    /// detach が true のとき（録画中など、カメラのバッファを早く返したいとき）は、画面の大きさに縮めた写しを自前のバッファに作ってから描く。
    /// 描く順番待ち（nextDrawable）と GPU に渡したコマ（最大 3）がカメラのバッファを持ち続けると、カメラのバッファが足りなくなりコマが落ちる（A6）
    func present(_ image: CIImage, detach: Bool = false, done: (@Sendable () -> Void)? = nil) {
        lock.lock()
        if drawPending {
            lock.unlock()
            return
        }
        drawPending = true
        lock.unlock()
        let copy = detach ? detached(image) : nil
        if detach, copy == nil {
            lock.lock()
            drawPending = false
            lock.unlock()
            return
        }
        let shown = copy?.image ?? image
        let copying = copy?.task
        drawQueue.async {
            self.lock.lock()
            self.drawPending = false
            self.lock.unlock()
            if let copying {
                // 写しを作り終えてから描く（作る処理と描く処理は別の GPU の列に積まれるので、順番を待つ）
                do {
                    _ = try copying.waitUntilCompleted()
                } catch {
                    // このコマは写せなかった（次のコマで描き直す）
                    return
                }
            }
            self.draw(shown, done: done)
        }
    }

    /// 画面いっぱいに出す大きさに縮めた写しを、自前のバッファに作り始める（呼んだキューは待たせない）。
    /// カメラのバッファは、この GPU の処理が終われば返る。層の大きさがまだ分からないときなどは nil（そのコマは描かない）
    private func detached(_ image: CIImage) -> (image: CIImage, task: CIRenderTask)? {
        lock.lock()
        let size = self.size
        lock.unlock()
        let ext = image.extent
        guard size.width > 0, size.height > 0, ext.width > 0, ext.height > 0 else { return nil }
        // 層いっぱいに出すときの倍率（大きくはしない）で縮めた大きさ
        let scale = min(1, max(size.width / ext.width, size.height / ext.height))
        let w = Int((ext.width * scale).rounded(.up)), h = Int((ext.height * scale).rounded(.up))
        guard let pool = detachPool(width: w, height: h) else { return nil }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { return nil }
        let placed = image.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale)))
        let dest = CIRenderDestination(pixelBuffer: pb)
        dest.colorSpace = Self.displayP3
        guard let task = try? context.startTask(toRender: placed, from: CGRect(x: 0, y: 0, width: w, height: h), to: dest, at: .zero) else {
            return nil
        }
        return (CIImage(cvPixelBuffer: pb, options: [.colorSpace: Self.displayP3]), task)
    }

    private func detachPool(width: Int, height: Int) -> CVPixelBufferPool? {
        lock.lock()
        defer { lock.unlock() }
        let want = CGSize(width: width, height: height)
        if let p = detachPool, detachSize == want { return p }
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var p: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p) == kCVReturnSuccess, let p else { return nil }
        detachPool = p
        detachSize = want
        return p
    }

    private func draw(_ image: CIImage, done: (@Sendable () -> Void)?) {
        lock.lock()
        let layer = self.layer
        let mirrored = self.mirrored
        lock.unlock()
        guard let layer, let commandQueue else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let drawable = layer.nextDrawable(), let cb = commandQueue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        // 描く大きさは、受け取った drawable の画素の大きさ（層の大きさが変わった直後でも合う。A8）
        let size = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        guard size.width > 0, size.height > 0 else {
            inFlight.signal()
            return
        }
        let sem = inFlight
        cb.addCompletedHandler { _ in
            sem.signal()
            done?()
        }
        let ext = image.extent
        let scale = max(size.width / ext.width, size.height / ext.height)
        let tx = (size.width - ext.width * scale) / 2 - ext.minX * scale
        let ty = (size.height - ext.height * scale) / 2 - ext.minY * scale
        var placed = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: tx, y: ty)))
        if mirrored {
            // x → 幅 − x
            placed = placed.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0))
        }
        let dest = CIRenderDestination(width: Int(size.width), height: Int(size.height), pixelFormat: layer.pixelFormat,
                                       commandBuffer: cb, mtlTextureProvider: { drawable.texture })
        // 層の色（Display P3）と同じ色で書く（A7）
        dest.colorSpace = Self.displayP3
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
