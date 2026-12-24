import AVFoundation
import CoreImage
import os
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
    let queue = DispatchQueue(label: "shizuka.lut", qos: .userInitiated, autoreleaseFrequency: .workItem)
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
    private var writer: LUTMovieWriter? {
        didSet {
            let w = writer
            lock.withLock { activeWriter = w }
        }
    }
    /// writer の写し（lock で守る。確認の表示が、録画中か・GPU で当てている途中かを知るのに使う）
    private var activeWriter: LUTMovieWriter?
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
    /// heldFrame のもとのコマの時刻（書き終えたコマに置き換えるときに、同じコマか確かめる）
    private var heldTime: CMTime?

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
    /// 顔を探すキュー。コマを描くキューで探すと、そのあいだプレビューが 1〜2 コマ止まる
    private let faceQueue = DispatchQueue(label: "shizuka.lut.face", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private var faceSearching = false
    /// 奥行きをつなぎ直した回数（前のカメラの顔の位置を使わないため）
    private var liveRound = 0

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
            self.liveRound &+= 1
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
            if !faceSearching, !faceChecked.isValid || abs((pts - faceChecked).seconds) > Self.faceInterval {
                faceChecked = pts
                faceSearching = true
                let round = liveRound
                faceQueue.async { [weak self] in
                    let found = LookBokeh.faceCenter(in: pb, upright: upright)
                    self?.queue.async {
                        guard let self else { return }
                        self.faceSearching = false
                        if self.liveRound == round { self.faceFocus = found }
                    }
                }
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
            if halfRate {
                heldFrame = (image, shown)
                heldTime = pts
            }
        }
        if let writer {
            // 記録したコマをそのまま画面にも出す（同じ計算を 2 回しない。画面と記録が同じ画素になる）。
            // ただし日付が裏返る・隠れる所に出るときは、画面用のコマを別に描く
            let showWritten = !(previewMirrored || dateOnScreen)
            // GPU で当てる処理を始めるだけで、このキューは待たない。当て終わって書く列に並んだら、書き手のキューの上で written が呼ばれる（P241〜・P255〜）
            let submitted = writer.appendVideo(image, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), at: pts,
                                               context: context) { [weak self] written, time in
                guard let self else { return }
                if showWritten {
                    self.presenter.present(CIImage(cvPixelBuffer: written, options: [.colorSpace: LUTMovieWriter.colorSpace]), detach: true)
                }
                self.queue.async {
                    // 次の録画が始まっていたら、前の録画のコマは使わない
                    guard self.writer === writer else { return }
                    self.lastWritten = written
                    // ガラケー風（15fps 相当）で次に出し直すコマも、カメラのバッファではなく書いたコマを持つ（A6）
                    if halfRate, showWritten, self.heldTime == time {
                        let w = CIImage(cvPixelBuffer: written, options: [.colorSpace: LUTMovieWriter.colorSpace])
                        self.heldFrame = (w, w)
                    }
                }
            }
            if submitted {
                if !showWritten { presenter.present(shown, detach: true) }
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
        writer?.cameraDropped(sampleBuffer)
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
            self.heldTime = nil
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
            // アルファの面を持たない HEIF にする（A10）。もう当て終えたコマなので、GPU で描けないときは CPU で描ける
            done(OpaqueImage.heif(image, context: self.context, colorSpace: LUTApply.colorSpace, orOnCPU: true))
        }
    }

    /// 録画中か、GPU で当てている途中のコマがあるか（どのスレッドからでもよい）
    var recordingLoad: (recording: Bool, busy: Bool) {
        let w = lock.withLock { activeWriter }
        return (w != nil, w?.isBusy ?? false)
    }

    func progress(_ done: @escaping (Int64, Double) -> Void) {
        queue.async {
            guard let w = self.writer else { return done(0, 0) }
            done(w.fileSize, w.seconds)
        }
    }
}

/// AVAssetWriter で LUT を当てたコマを書く。iOS 27 の書き込みの受け口（inputPixelBufferReceiver・inputReceiver）を使う。
/// 呼ぶのは持ち主のコマのキュー（LUTPipeline・DualCamera）。持ち主のキューでは GPU の処理を始めて、書く順番に並べるだけで待たない。
/// 1. 当て終わるのを待つのは、自前のキュー（writeQueue。順番どおり）。当て終わったらカメラのバッファを放し、書く列（videoFeed）に並べる。
/// 2. 書くのは、コマ・音それぞれ 1 つずつのタスク（順番どおり）。受け口が受け取れるようになるまで待ってから書く（append）。
///    待つあいだに並んだコマは、時間（maxPendingSeconds）と数（メモリ）で決めた上限まで持ち、超えた新しいコマだけを落として数える。
/// カメラのキューは書き手を待たない（ビルド 70・72 の実機の報告。docs/03 P241〜・P255〜）
final class LUTMovieWriter: @unchecked Sendable {
    /// GPU で当てている途中のコマの上限。超えたコマは落として数える（当て終わるまでカメラのバッファを持つので、持ちすぎない）
    static let maxInFlight = 3
    /// 書く順番を待てるコマの時間（最も古いものから新しいものまで。秒）。受け口がしばらく受け取らないとき
    /// （2 秒ごとの断片の書き出しなど）の揺れを吸う。0.35 秒ではビルド 73 の 4K 30 で 294 コマが「順番待ち」で落ちた
    /// ビルド 75（0.8 秒）では 4K 30・確認の表示を全部で 1 コマだけ「順番待ち」で落ちたので、1.2 秒にした
    static let maxPendingSeconds = 1.2
    /// 書く順番を待つコマに使ってよいメモリ（バイト）。コマは YUV 4:2:0（1 画素 1.5 バイト）なので、4K（1 枚 12MB ほど）で最大 36 枚（1.2 秒分）
    /// 上限は 480MB。ただし、そのときアプリが使える残りのメモリの 4 分の 1 まで（メモリの少ない機種で落ちないように）
    /// https://developer.apple.com/documentation/os/os_proc_available_memory
    static var pendingBudget: Int {
        let cap = 480 * 1024 * 1024
        let available = Int(os_proc_available_memory())
        return available > 0 ? min(cap, available / 4) : 320 * 1024 * 1024
    }
    /// 書く順番を待てる音のかたまりの数（1 つが 20 ミリ秒ほどなので 2〜3 秒分）。超えたら落として数える（黙って捨てない）
    static let maxPendingAudio = 128

    /// コマの大きさから決める、書く順番を待てるコマの数（GPU で当てている途中の分を含む。4〜36）
    static func maxPending(width: Int, height: Int) -> Int {
        let bytes = max(1, width * height * 3 / 2)
        return min(36, max(4, pendingBudget / bytes))
    }

    /// 書くコマの画素の形式。HEVC の符号化器がそのまま受け取れる YUV 4:2:0（ビデオの範囲）にする。
    /// BGRA で渡すと、4K では符号化の前の色の変換が重く、書き込みが 30fps に追いつかないことがあった（ビルド 73）
    static let pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

    private let url: URL
    private let rotation: CGFloat
    private let audioSettings: [String: Any]?
    /// 当てているもの（コマを落としたときの知らせに使う。「LUT」「写り」など）
    private let effect: String
    private let started: () -> Void
    private let finished: (RecordingResult) -> Void
    /// コマが落ちたときの動き（F37）と、録画中に知らせるとき 1 回だけ呼ぶもの（持ち主のキュー・当て終わりを待つキュー・書くタスクのどれかから呼ぶ）
    private let dropAction: DropAction
    private let onDrop: (() -> Void)?
    /// 録画の途中でマイクの音の形式（サンプルレート・チャンネル数）が変わったとき、1 回だけ呼ぶ（L5。持ち主のキューの上で呼ぶ）
    private let onAudioChanged: (() -> Void)?

    /// GPU で当て終わるのを待って、書く列に並べるキュー（順番どおり）
    private let writeQueue = DispatchQueue(label: "shizuka.lut.write", qos: .userInitiated, autoreleaseFrequency: .workItem)

    /// 当て終わったコマ（書くタスクの上でだけ中身を触る）
    private struct VideoItem: @unchecked Sendable {
        let buffer: CVPixelBuffer
        let time: CMTime
    }
    /// 書く音（書くタスクの上でだけ中身を触る）
    private struct AudioItem: @unchecked Sendable {
        let buffer: CMSampleBuffer
    }
    /// 書く列。コマは writeQueue から、音は持ち主のキューから並べ、それぞれのタスクが順番どおりに書く
    private let videoFeed: AsyncStream<VideoItem>
    private let videoInput: AsyncStream<VideoItem>.Continuation
    private let audioFeed: AsyncStream<AudioItem>
    private let audioInput: AsyncStream<AudioItem>.Continuation

    // 持ち主のキューで最初のコマのときに作り、そのあとは変えない（書くタスクは、作ったあとに始めるので読むだけ）
    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput.PixelBufferReceiver?
    private var audio: AVAssetWriterInput.SampleBufferReceiver?
    private var pool: CVPixelBufferPool?
    /// 書く順番を待てるコマの数（begin で決める）
    private var maxPending = 4

    // 持ち主のキューの上だけで触る
    /// 記録が始まる（最初のコマの時刻が決まる）前に届いた音。始まったら、その時刻より後の分を書く（A4）。
    /// 書き手の準備のあいだに届いた音を捨てると、録画の最初の音が欠ける。持ちすぎないよう、新しい方から 1 秒分だけ持つ
    private var pendingAudio: [CMSampleBuffer] = []
    static let pendingAudioSeconds = 1.0
    /// 最初に届いた音の形式。違う形式の音を書くと書き手が失敗するので、変わったらそこからの音は書かない（L5）
    private var audioFormat: (rate: Double, channels: UInt32)?

    // lock で守る（どこからでも触る）
    private let lock = NSLock()
    private var startTime: CMTime?
    private var lastTime: CMTime?
    /// 最後に書いたコマの 1 つ前の時刻（最後のコマの長さを決めるのに使う）
    private var prevTime: CMTime?
    /// 閉じる（止める・失敗した）と決めた。このあとのコマ・音は受け付けない
    private var stopping = false
    /// 書き手が失敗した。並んでいるコマ・音は書かずに捨てる（書けないため）
    private var failed = false
    /// GPU で当てている途中のコマの数
    private var inFlight = 0
    /// 受け付けてまだ書いていないコマの時刻（古い順。GPU で当てている途中の分も含む）
    private var pendingTimes: [CMTime] = []
    /// 並んでいてまだ書いていない音の数
    private var audioPending = 0
    /// コマ・音を書くタスク（記録が始まったときに作る）
    private var videoTask: Task<Void, Never>?
    private var audioTask: Task<Void, Never>?
    /// 落ちたコマの数（カメラ側・書き込み側に分けて。終わったら知らせる）
    private var drops = DropCounts()
    private var dropNotified = false
    /// コマが抜けたので止めた（F37 の「止める」）。閉じたときの知らせを 1 つにまとめる
    private var stoppedForDrops = false
    /// 録画の途中でマイクの音の形式が変わり、そこからの音を書いていない（L5）
    private var audioChanged = false

    /// 記録の色（SDR、BT.709）
    static let colorSpace = CGColorSpace(name: CGColorSpace.itur_709)!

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
        let v = AsyncStream.makeStream(of: VideoItem.self)
        videoFeed = v.stream
        videoInput = v.continuation
        let a = AsyncStream.makeStream(of: AudioItem.self)
        audioFeed = a.stream
        audioInput = a.continuation
    }

    /// 最初のコマを書いて記録が始まったか（どのスレッドからでもよい）
    var hasStarted: Bool { lock.withLock { startTime != nil } }

    /// GPU で当てている途中のコマがあるか（どのスレッドからでもよい。確認の表示がこのあいだ GPU を使わないように）
    var isBusy: Bool { lock.withLock { inFlight > 0 } }

    var seconds: Double {
        let (s, l) = lock.withLock { (startTime, lastTime) }
        guard let s, let l else { return 0 }
        let v = (l - s).seconds
        return v.isFinite ? v : 0
    }

    var fileSize: Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
    }

    private func begin(width: Int, height: Int) {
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
            // 実時間の印（expectsMediaDataInRealTime）は iOS 27 で非推奨。印が無いと書き手は音とコマを交互に並べるため、
            // コマの受け口は音が追いつくまで受け取らないことがある。その分は書くタスクで待つ（append。P255〜）
            guard w.canAdd(v) else { return fail("録画の準備ができませんでした") }
            video = w.inputPixelBufferReceiver(for: v, pixelBufferAttributes: nil)
            if let audioSettings {
                let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                if w.canAdd(ai) { audio = w.inputReceiver(for: ai) }
            }
            // YUV にするときの式（BT.709）をバッファに付けておく。Core Image はこの印に合わせて描き、読み戻す
            // https://developer.apple.com/documentation/corevideo/kcvbufferpropagatedattachmentskey
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Self.pixelFormat,
                kCVBufferPropagatedAttachmentsKey as String: [
                    kCVImageBufferYCbCrMatrixKey as String: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
                    kCVImageBufferColorPrimariesKey as String: kCVImageBufferColorPrimaries_ITU_R_709_2,
                    kCVImageBufferTransferFunctionKey as String: kCVImageBufferTransferFunction_ITU_R_709_2,
                ] as [String: Any],
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ]
            // 書く順番を待つコマ（GPU で当てている途中の分を含む）＋最後に書いたコマ（録画中の静止画）＋出し直すコマ（ガラケー風）
            // ＋画面の写しを作っている途中のコマ。使い終わっても手放さずに持っておく
            // （既定では 1 秒使わないバッファは捨てられ、次に要るときに 4K で 30MB ほどを作り直す）。足りない分は録画中に作る
            // https://developer.apple.com/documentation/corevideo/kcvpixelbufferpoolminimumbuffercountkey
            let pending = Self.maxPending(width: width, height: height)
            let minimum = pending + 3
            let poolAttrs: [String: Any] = [kCVPixelBufferPoolMinimumBufferCountKey as String: minimum]
            var p: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, poolAttrs as CFDictionary, attrs as CFDictionary, &p) == kCVReturnSuccess, let p else {
                return fail("録画の準備ができませんでした")
            }
            // 録画の最中に作らないよう、準備のあいだに作っておく（作れなかった分は録画中に作る）
            var warm: [CVPixelBuffer] = []
            for _ in 0..<minimum {
                var b: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, p, &b) == kCVReturnSuccess, let b else { break }
                warm.append(b)
            }
            warm.removeAll()
            pool = p
            maxPending = pending
            // 書き手の準備（数十〜数百ミリ秒）のあいだにカメラが捨てたコマは、記録の始まりより前なので数えない。
            // そのため記録は、準備が終わったあとの次のコマから始める（appendVideo）
            // 2 秒ごとに断片を書く。アプリや拡張が途中で終わっても、書いた所までは読めるファイルが残る（L2・L6）
            w.movieFragmentInterval = PartialMovie.fragmentInterval
            try w.start()
            writer = w
        } catch {
            AppLog.error("LUT の録画を始める", error)
            fail("録画を始められませんでした。")
        }
    }

    /// 記録を始める（持ち主のキューの上、最初に書くコマのとき）。まだ何も書いていないので、ここで記録の始まりを決めてから書くタスクを作る
    private func startSession(_ w: AVAssetWriter, at time: CMTime) {
        w.startSession(atSourceTime: time)
        lock.withLock {
            startTime = time
            videoTask = Task.detached(priority: .userInitiated) { [self] in
                for await item in videoFeed { await write(item) }
            }
            if audio != nil {
                audioTask = Task.detached(priority: .userInitiated) { [self] in
                    for await item in audioFeed { await write(item) }
                    // 音をもう書かない（閉じる・マイクが変わった）。書き手が音を待ってコマを止めないよう、音の受け口を閉じる
                    finishAudioInput()
                }
            }
        }
        started()
        // 始まる前に届いていた音のうち、記録の始まりより後の分を書く（A4）
        let waiting = pendingAudio
        pendingAudio = []
        for sb in waiting { appendAudio(sb) }
    }

    /// 1 コマ当てて書く（持ち主のキューから）。GPU で当てる処理を始めて並べるだけで、終わるのも書けるのも待たない。
    /// 当て終わって書く列に並んだら、written を writeQueue の上で呼ぶ（そのコマの画素と時刻。画面に出す・録画中の静止画に使う。
    /// 並んだコマは、書き手が失敗しない限り順番どおりにすべて書く）。
    /// 当て始めたら true（画面に出すのは written に任せる）。書き手の準備に使ったコマ・落としたコマは false
    @discardableResult
    func appendVideo(_ image: CIImage, width: Int, height: Int, at time: CMTime, context: CIContext,
                     written: ((CVPixelBuffer, CMTime) -> Void)? = nil) -> Bool {
        if lock.withLock({ stopping }) { return false }
        if writer == nil {
            begin(width: width, height: height)
            return false
        }
        guard let w = writer, video != nil, let pool else { return false }
        if w.status == .failed {
            fail(stoppedMessage(w.error))
            return false
        }
        if !hasStarted { startSession(w, at: time) }
        enum Admit { case ok, stopped, gpuBusy, backlog }
        let admit = lock.withLock { () -> Admit in
            if stopping { return .stopped }
            if inFlight >= Self.maxInFlight { return .gpuBusy }
            // 書く順番を待つコマが上限（数か時間）を超えたら、新しいこのコマを落とす（並んでいるコマは順番どおりに書く）
            if pendingTimes.count >= maxPending { return .backlog }
            if let oldest = pendingTimes.first, (time - oldest).seconds > Self.maxPendingSeconds { return .backlog }
            inFlight += 1
            pendingTimes.append(time)
            return .ok
        }
        switch admit {
        case .ok: break
        case .stopped: return false
        case .gpuBusy:
            frameDropped(.gpuBusy)
            return false
        case .backlog:
            frameDropped(.backlog)
            return false
        }
        var made: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let pb = made else {
            lock.withLock { inFlight -= 1 }
            release(time)
            frameDropped(.noBuffer)
            return false
        }
        // GPU に積むだけ（待たない）。https://developer.apple.com/documentation/coreimage/cicontext/starttask(torender:from:to:at:)
        let dest = CIRenderDestination(pixelBuffer: pb)
        dest.colorSpace = Self.colorSpace
        let task: CIRenderTask
        do {
            task = try context.startTask(toRender: image, from: CGRect(x: 0, y: 0, width: width, height: height), to: dest, at: .zero)
        } catch {
            lock.withLock { inFlight -= 1 }
            release(time)
            frameDropped(.renderFailed)
            return false
        }
        writeQueue.async {
            let rendered: Bool
            do {
                // 当て終わるまで、もとのコマ（カメラのバッファ）を持つ。当て終われば放す（書く順番を待つあいだは持たない）
                // https://developer.apple.com/documentation/coreimage/cirendertask/waituntilcompleted()
                _ = try withExtendedLifetime(image) { try task.waitUntilCompleted() }
                rendered = true
            } catch {
                rendered = false
            }
            self.lock.withLock { self.inFlight -= 1 }
            guard rendered else {
                self.release(time)
                self.frameDropped(.renderFailed)
                return
            }
            // 書く列に並べる。閉じ始めたあと（止めたあとに届いたコマ）は並ばないので書かない
            guard case .enqueued(_) = self.videoInput.yield(VideoItem(buffer: pb, time: time)) else {
                self.release(time)
                return
            }
            written?(pb, time)
        }
        return true
    }

    /// 受け付けたコマを、書いた・書かなかったので列から外す
    private func release(_ time: CMTime) {
        lock.withLock {
            if let i = pendingTimes.firstIndex(of: time) { pendingTimes.remove(at: i) }
        }
    }

    /// コマを書く（コマを書くタスクの上で、順番どおり）。受け口が受け取れるようになるまで待つ
    /// https://developer.apple.com/documentation/avfoundation/avassetwriterinput/pixelbufferreceiver/append(_:with:)
    private func write(_ item: VideoItem) async {
        defer { release(item.time) }
        guard !lock.withLock({ failed }), let w = writer, let video else { return }
        guard w.status == .writing else {
            if w.status == .failed { fail(stoppedMessage(w.error)) }
            return
        }
        do {
            try await video.append(CVReadOnlyPixelBuffer(unsafeBuffer: item.buffer), with: item.time)
            lock.withLock {
                prevTime = lastTime
                lastTime = item.time
            }
        } catch {
            fail(stoppedMessage(w.error ?? error))
        }
    }

    /// 音を書く（音を書くタスクの上で、順番どおり）。受け口が受け取れるようになるまで待つ
    /// https://developer.apple.com/documentation/avfoundation/avassetwriterinput/samplebufferreceiver/append(_:)
    private func write(_ item: AudioItem) async {
        defer { lock.withLock { audioPending -= 1 } }
        guard !lock.withLock({ failed }), let w = writer, let audio else { return }
        guard w.status == .writing else {
            if w.status == .failed { fail(stoppedMessage(w.error)) }
            return
        }
        do {
            try await audio.append(CMReadySampleBuffer(unsafeBuffer: item.buffer))
        } catch {
            fail(stoppedMessage(w.error ?? error))
        }
    }

    /// 音の受け口を閉じる（音を書くタスクの終わりに。1 回だけ）。書き手がもう書いていなければ何もしない
    private func finishAudioInput() {
        guard let w = writer, w.status == .writing, let audio else { return }
        audio.finish()
    }

    /// 書き込み側でコマを落とした理由
    enum WriterDrop {
        /// GPU で当てている途中のコマが上限（maxInFlight）
        case gpuBusy
        /// 書く順番を待つコマが上限（maxPending・maxPendingSeconds）
        case backlog
        /// 書くバッファを作れなかった
        case noBuffer
        /// GPU で当てられなかった
        case renderFailed
    }

    /// カメラの出力が捨てたコマ（captureOutput(_:didDrop:)。持ち主のキューから）。捨てた理由ごとに数える
    /// https://developer.apple.com/documentation/coremedia/kcmsamplebufferattachmentkey_droppedframereason
    func cameraDropped(_ sb: CMSampleBuffer) {
        let reason = CMGetAttachment(sb, key: kCMSampleBufferAttachmentKey_DroppedFrameReason, attachmentModeOut: nil) as? String
        count(at: CMSampleBufferGetPresentationTimeStamp(sb)) { d, hasWritten in
            if reason == kCMSampleBufferDroppedFrameReason_FrameWasLate as String {
                d.late += 1
            } else if reason == kCMSampleBufferDroppedFrameReason_OutOfBuffers as String {
                d.outOfBuffers += 1
            } else if reason == kCMSampleBufferDroppedFrameReason_Discontinuity as String {
                // 最初のコマを書く前の切れ目（始めたときにカメラの流れが切り替わる）は、記録から抜けたコマではない
                guard hasWritten else { return false }
                d.discontinuity += 1
            } else {
                d.cameraOther += 1
            }
            return true
        }
    }

    /// 書き込み側でコマが 1 つ落ちた
    private func frameDropped(_ kind: WriterDrop) {
        count(at: nil) { d, _ in
            switch kind {
            case .gpuBusy: d.gpuBusy += 1
            case .backlog: d.backlog += 1
            case .noBuffer: d.noBuffer += 1
            case .renderFailed: d.renderFailed += 1
            }
            return true
        }
    }

    /// 落ちたコマを数え、設定（F37）に合わせて止める・知らせる。add が false を返したら数えない。
    /// time は落ちたコマの時刻（分かるとき）。記録の始まりより前のコマは記録から抜けていないので数えない
    private func count(at time: CMTime?, _ add: (inout DropCounts, _ hasWritten: Bool) -> Bool) {
        let first: Bool? = lock.withLock {
            guard !stopping, let s = startTime else { return nil }
            if let time, time.isValid, time < s { return nil }
            guard add(&drops, lastTime != nil) else { return nil }
            defer { dropNotified = true }
            return !dropNotified
        }
        guard let first else { return }
        switch dropAction {
        case .stop:
            // 止めた理由は、閉じたときの知らせ（closingNotes）に 1 つだけ書く
            lock.withLock { stoppedForDrops = true }
            finish()
        case .notify:
            if first { onDrop?() }
        case .ignore:
            break
        }
    }

    /// 音を書く（持ち主のキューから）。書くのは音を書くタスク（記録の始まりのあと、届いた順）
    func appendAudio(_ sb: CMSampleBuffer) {
        if lock.withLock({ stopping || audioChanged }) {
            pendingAudio = []
            return
        }
        // AirPods をつないだ・外したなどで音の形式が変わったら、書き手を失敗させずに、そこからの音を書かない（L5）
        if let desc = CMSampleBufferGetFormatDescription(sb),
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
            if let first = audioFormat {
                if first.rate != asbd.mSampleRate || first.channels != asbd.mChannelsPerFrame {
                    lock.withLock {
                        audioChanged = true
                        // 並んでいる音を書き終えたら、音を書くタスクが音の受け口を閉じる（コマが音を待って止まらないように）
                        audioInput.finish()
                    }
                    pendingAudio = []
                    onAudioChanged?()
                    return
                }
            } else {
                audioFormat = (asbd.mSampleRate, asbd.mChannelsPerFrame)
            }
        }
        guard let s = lock.withLock({ startTime }) else {
            // まだ記録が始まっていない：始まるまで持っておく（古い分から捨てて 1 秒分まで）
            let pts = CMSampleBufferGetPresentationTimeStamp(sb)
            pendingAudio.append(sb)
            if pts.isValid {
                pendingAudio.removeAll { (pts - CMSampleBufferGetPresentationTimeStamp($0)).seconds > Self.pendingAudioSeconds }
            }
            return
        }
        guard audio != nil, CMSampleBufferGetPresentationTimeStamp(sb) >= s else { return }
        // 止める・マイクが変わったと決めるのと同じ lock の中で並べる（閉じた列に並べて黙って捨てることがないように）
        lock.withLock {
            guard !stopping, !audioChanged else { return }
            guard audioPending < Self.maxPendingAudio else {
                // 書くのが追いつかない：この音は落として数える（閉じたときに知らせる）
                drops.audio += 1
                return
            }
            audioPending += 1
            if case .enqueued(_) = audioInput.yield(AudioItem(buffer: sb)) { return }
            audioPending -= 1
        }
    }

    /// 閉じ始める（並べるのをやめる）。もう閉じ始めていたら false
    private func beginStopping(failed: Bool) -> Bool {
        let go = lock.withLock { () -> Bool in
            if failed { self.failed = true }
            guard !stopping else { return false }
            stopping = true
            // 音はここで列を閉じる（並べるのと同じ lock の中）
            audioInput.finish()
            return true
        }
        guard go else { return false }
        // コマは、GPU で当て終わるのを待っている分を並べ終えてから列を閉じる
        writeQueue.async { self.videoInput.finish() }
        return true
    }

    /// 並んでいる音とコマを書き終えるまで待つ。音を先に終えて音の受け口を閉じる（書き手が音を待ってコマを止めないように）
    private func drain() async {
        let (a, v) = lock.withLock { (audioTask, videoTask) }
        await a?.value
        await v?.value
    }

    /// 録画を閉じる（どのスレッドからでもよい）。note は止めた理由（利用者が止めたのでなければ。保存したあとで知らせる）。
    /// 並んでいるコマ・音を書き終えてから閉じる
    func finish(note: String? = nil) {
        guard beginStopping(failed: false) else { return }
        Task.detached(priority: .userInitiated) { [self] in
            await drain()
            closeFinished(note: note)
        }
    }

    /// 並んでいたコマ・音を書き終えたあとで
    private func closeFinished(note: String?) {
        let last = lock.withLock { lastTime }
        if let w = writer, w.status == .failed {
            // 書き手がもう失敗している：理由をそのまま伝える（「コマを書く前に止まった」ではない）。断片を書いた所までは読めることがある（L2）
            PartialMovie.salvage(url, message: stoppedMessage(w.error), extra: closingNotes(), finished: finished)
            return
        }
        guard let w = writer, w.status == .writing, let last else {
            writer?.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            // 1 コマも書く前に止まった（中断などで止めたときは、その理由で）
            finished(.failure(CaptureEngine.notStartedText(note)))
            return
        }
        let extra = closingNotes()
        close(w, at: last) { [url, finished] ok, error in
            if ok {
                let notes = (note.map { [$0] } ?? []) + extra
                finished(.recorded(url, note: notes.isEmpty ? nil : notes.joined(separator: "\n")))
            } else {
                // 閉じられなくても、断片を書いた所までは読めることがある（L2）
                AppLog.error("LUT の録画を閉じる", error)
                PartialMovie.salvage(url, message: "録画が途中で止まりました。", extra: extra, finished: finished)
            }
        }
    }

    /// 閉じたときに添える知らせ：抜けたコマ（F37）・落とした音と、途中から音が無いこと（L5）。内訳は記録にだけ残す
    private func closingNotes() -> [String] {
        let (counts, stopped, noAudio) = lock.withLock { (drops, stoppedForDrops, audioChanged) }
        var notes: [String] = []
        if counts.total > 0 || counts.audio > 0 {
            AppLog.note("録画で抜けたコマ（\(effect)）：\(counts.total)。\(counts.summary)")
        }
        // 「何もしない」を選んでいるときは、抜けた数も知らせない（F37）
        if counts.total > 0, dropAction != .ignore {
            if counts.camera > 0 {
                // カメラ側で抜けたコマは、当てる処理のせいとは限らない
                notes.append(stopped ? "録画中に \(counts.total) コマが欠けたため、録画を止めました。"
                                     : "録画中に \(counts.total) コマが欠けたため、動きが飛ぶ所があります。")
            } else {
                let label = effect.hasSuffix("LUT") ? effect + " " : effect
                notes.append(stopped ? "\(label)の処理が追いつかず \(counts.total) コマが欠けたため、録画を止めました。"
                                     : "\(label)の処理が追いつかず、\(counts.total) コマが欠けました。")
            }
        }
        // 音を落としたときは、設定（F37 はコマのこと）にかかわらず知らせる（黙って欠けさせない）
        if counts.audio > 0 { notes.append("書き込みが追いつかず、音が途切れた所があります。") }
        // TestFlight で試しているあいだ（Experimental.enabled）は、内訳も知らせに添える。
        // 利用者は Mac を持っておらず、ログ（Console.app）を読めないので、画面で書き写せるようにする。提出用では出さない
        if Experimental.enabled, (counts.total > 0 && dropAction != .ignore) || counts.audio > 0 {
            notes.append("（試験中の内訳：\(counts.summary)）")
        }
        if noAudio { notes.append(audioMissingNote) }
        return notes
    }

    /// 並んでいたコマ・音を書き終えたあとで。音の受け口は音を書くタスクが閉じている
    private func close(_ w: AVAssetWriter, at last: CMTime, done: @escaping (Bool, Error?) -> Void) {
        // 最後のコマにも 1 コマ分の長さを持たせる（最後の時刻で閉じると、そのコマの長さが 0 になり、あとの音も切れる）
        var end = last
        if let prev = lock.withLock({ prevTime }), last > prev { end = last + (last - prev) }
        w.endSession(atSourceTime: end)
        video?.finish()
        w.finishWriting {
            done(w.status == .completed, w.error)
        }
    }

    /// 書き手が途中で止まったときの知らせ。システムの文は記録にだけ残す
    private func stoppedMessage(_ error: Error?) -> String {
        AppLog.error("LUT の録画が止まった", error)
        return "録画が途中で止まりました。"
    }

    /// 失敗した（どのスレッドからでもよい）。並んでいるコマ・音は書かずに捨ててから閉じる
    private func fail(_ message: String) {
        guard beginStopping(failed: true) else { return }
        Task.detached(priority: .userInitiated) { [self] in
            await drain()
            closeFailed(message)
        }
    }

    /// 並んでいたコマ・音を捨て終えたあとで
    private func closeFailed(_ message: String) {
        let last = lock.withLock { lastTime }
        // 途中まで書けていれば、そこまでを残す（黙って捨てない）
        let extra = closingNotes()
        if let w = writer, w.status == .writing, let last {
            close(w, at: last) { [url, finished] ok, error in
                if ok {
                    finished(.recorded(url, note: ([message] + extra).joined(separator: "\n")))
                } else {
                    AppLog.error("止まった LUT の録画を閉じる", error)
                    PartialMovie.salvage(url, message: message, extra: extra, finished: finished)
                }
            }
            return
        }
        if let w = writer, w.status == .failed {
            // 書き手が失敗した：断片を書いた所までは読めることがあるので、確かめてから消す（L2）
            PartialMovie.salvage(url, message: message, extra: extra, finished: finished)
            return
        }
        writer?.cancelWriting()
        try? FileManager.default.removeItem(at: url)
        finished(.failure(message))
    }
}

/// 録画で落ちたコマの数。カメラ側（カメラの出力が捨てた。理由は kCMSampleBufferAttachmentKey_DroppedFrameReason）と
/// 書き込み側（GPU で当てる・書く順番を待つ所で落とした）に分けて数える（P241〜・P255〜）。落とした音は別に数える
struct DropCounts {
    /// カメラ側：コマを受け取る処理が遅れた（FrameWasLate）
    var late = 0
    /// カメラ側：カメラのバッファを持ちすぎて、新しいコマを入れる所がなかった（OutOfBuffers）
    var outOfBuffers = 0
    /// カメラ側：カメラの流れの切れ目（Discontinuity。最初のコマを書く前の分は数えない）
    var discontinuity = 0
    /// カメラ側：理由が付いていない・ほかの理由
    var cameraOther = 0
    /// 書き込み側：GPU で当てている途中のコマが上限だった
    var gpuBusy = 0
    /// 書き込み側：書く順番を待つコマが上限だった（受け口がしばらく受け取らなかった）
    var backlog = 0
    /// 書き込み側：書くバッファを作れなかった
    var noBuffer = 0
    /// 書き込み側：GPU で当てられなかった
    var renderFailed = 0
    /// 音：書く順番を待つ音が上限だった（コマの数には入れない）
    var audio = 0

    var camera: Int { late + outOfBuffers + discontinuity + cameraOther }
    var writer: Int { gpuBusy + backlog + noBuffer + renderFailed }
    var total: Int { camera + writer }

    /// 内訳（「カメラ側 200・書き込み側 50。カメラ側は遅れ 180・バッファ不足 20、書き込み側は順番待ち 50、音は順番待ち 3」）
    var summary: String {
        func items(_ list: [(String, Int)]) -> String {
            list.filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: "・")
        }
        var parts = ["カメラ側 \(camera)・書き込み側 \(writer)"]
        let c = items([("遅れ", late), ("バッファ不足", outOfBuffers), ("切れ目", discontinuity), ("ほか", cameraOther)])
        let w = items([("GPU 待ち", gpuBusy), ("順番待ち", backlog), ("バッファ不足", noBuffer), ("GPU", renderFailed)])
        if !c.isEmpty { parts.append("カメラ側は\(c)") }
        if !w.isEmpty { parts.append("書き込み側は\(w)") }
        if audio > 0 { parts.append("音は順番待ち \(audio)") }
        return parts.count == 1 ? parts[0] : parts[0] + "。" + parts.dropFirst().joined(separator: "、")
    }
}

/// マイクが変わって、そこからの音を書かなかったときの知らせ（L5。録画中に出す）
let audioChangedNote = "マイクが変わったため、ここからの音は入っていません"
/// 同じことを、録画を保存したあとの知らせに添える文（L5）
let audioMissingNote = "途中から音が入っていません（マイクが変わったため）。"

/// 途中で止まった録画のファイル（L2）。AVAssetWriter に断片を書かせておき、失敗したときは読める所まで残す
enum PartialMovie {
    /// 断片を書く間隔
    static let fragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

    /// 失敗した書き手のファイルに長さがあれば、message（止まった理由）と extra を添えて保存に回す。
    /// 「保存した」とは書かない（保存できたあとで、受け手が「録画を保存しました」の題で出す）。
    /// 長さが無ければ消して、残っていないことを伝える
    static func salvage(_ url: URL, message: String, extra: [String] = [], finished: @escaping (RecordingResult) -> Void) {
        Task.detached {
            let seconds = (try? await AVURLAsset(url: url).load(.duration))?.seconds ?? 0
            if seconds.isFinite, seconds > 0 {
                finished(.recorded(url, note: ([message] + extra).joined(separator: "\n")))
            } else {
                try? FileManager.default.removeItem(at: url)
                finished(.failure(message + "録画は残っていません。"))
            }
        }
    }
}

/// CIImage を Metal の層に、層いっぱい（aspect fill）に描く。LUT のプレビューと前後同時撮影で使う
final class FramePresenter: @unchecked Sendable {
    // 描く仕組みは作るのが重いので、初めて使うときに 1 組だけ作り、どの画面（LUT と写り・小窓・カメラごと）でも同じものを使う。
    // CIContext はどのスレッドから使ってもよい（Apple の説明）
    // https://developer.apple.com/documentation/coreimage/cicontext
    private static let device = MTLCreateSystemDefaultDevice()
    private static let commandQueue = device?.makeCommandQueue()
    private static let context = device.map { CIContext(mtlDevice: $0, options: [.cacheIntermediates: false]) }
        ?? CIContext(options: [.cacheIntermediates: false])
    var context: CIContext { Self.context }
    private let lock = NSLock()
    private weak var layer: CAMetalLayer?
    private var size: CGSize = .zero
    /// 左右を反転して描く（前面カメラ：カメラのプレビューは鏡のように映るが、受け取るコマは反転していないため）
    private var mirrored = false
    /// GPU に渡したまま終わっていないコマの数の上限（超えたらそのコマは描かない）
    private let inFlight = DispatchSemaphore(value: 3)
    /// 描く処理のキュー。nextDrawable() は画面の切り替わりまで待つことがあるので、録画（コマを書く）キューでは呼ばない（C9）
    private let drawQueue = DispatchQueue(label: "shizuka.frame.draw", qos: .userInitiated, autoreleaseFrequency: .workItem)
    /// 描く処理を積んだまま、まだ始まっていない（lock で守る）。積んであれば次のコマは描かずに捨てる
    private var drawPending = false
    /// 画面に出す色（Display P3。sRGB の外の色を切らない。A7）
    static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    /// 次の 1 コマを画面に出したときに 1 回だけ呼ぶもの（lock で守る）
    private var onDrawn: (@Sendable () -> Void)?
    /// 画面の大きさに縮めた写しを置くバッファ（detach。lock で守る）
    private var detachPool: CVPixelBufferPool?
    private var detachSize: CGSize = .zero

    /// 描く層を受け取る（メインスレッドから）
    func attach(_ layer: CAMetalLayer) {
        layer.device = Self.device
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

    /// 次の 1 コマを画面に出したら 1 回だけ呼ぶ（切り替えのぼかしを、新しい画が出てから外すのに使う）
    func whenDrawn(_ f: @escaping @Sendable () -> Void) {
        lock.lock()
        onDrawn = f
        lock.unlock()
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
        guard let layer, let commandQueue = Self.commandQueue else { return }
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
            lock.lock()
            let drawn = onDrawn
            onDrawn = nil
            lock.unlock()
            if let drawn { cb.addCompletedHandler { _ in drawn() } }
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
