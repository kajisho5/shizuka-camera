import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// 小窓の置き場所の 4 つの角（F16）。ボタンと読み上げで選ぶ。ドラッグではどこにでも置ける（PiPSpot）
enum PiPCorner: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: String { rawValue }

    var name: String {
        switch self {
        case .topLeft: return "左上"
        case .topRight: return "右上"
        case .bottomLeft: return "左下"
        case .bottomRight: return "右下"
        }
    }

    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }

    /// 画面（縦長のプレビュー）に対する小窓の位置と大きさ。原点は左上、値は幅・高さに対する割合。
    /// design-spec §2：128×170pt、左右は端から 24pt、上は 20pt、下は倍率・LUT のボタンの上（約 14%）。幅 393pt の画面を基準にした比率
    /// scale は大きさ（1 が標準）
    func rect(width w: CGFloat, height h: CGFloat, scale: CGFloat = 1) -> CGRect {
        let pw = w * 128 / 393 * scale
        let ph = pw * 170 / 128
        let mx = w * 24 / 393
        let x = isLeft ? mx : w - mx - pw
        // 1:1 で大きくしたときも、枠の上にはみ出さない
        let y = isTop ? w * 20 / 393 : max(h - h * 0.14 - ph, 0)
        return CGRect(x: x, y: y, width: pw, height: ph)
    }
}

/// 小窓の置き場所と大きさ。角か、ドラッグで置いた好きな場所。設定には文字で残す
/// （「topLeft」「0.1,0.2」、大きさを変えていれば「topLeft*1.5」。角の名前は前のバージョンと同じなので、そのまま読める）
struct PiPSpot: RawRepresentable, Equatable, Sendable {
    /// 角に置いているとき
    let corner: PiPCorner?
    /// 好きな場所のとき：小窓の左上の、枠の幅・高さに対する割合
    private let x: Double
    private let y: Double
    /// 大きさ（1 が標準。幅が画面の約 3 分の 1）
    let scale: Double

    static let topLeft = PiPSpot(.topLeft)
    static let scales: ClosedRange<Double> = 0.6...2

    init(_ corner: PiPCorner, scale: Double = 1) {
        self.corner = corner
        x = 0
        y = 0
        self.scale = Self.fit(scale)
    }

    /// 枠（原点は左上）の中の小窓の左上から作る
    init(origin: CGPoint, scale: Double, width: CGFloat, height: CGFloat) {
        corner = nil
        x = width > 0 ? Double(origin.x / width) : 0
        y = height > 0 ? Double(origin.y / height) : 0
        self.scale = Self.fit(scale)
    }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: "*")
        guard let place = parts.first, parts.count <= 2 else { return nil }
        let size = parts.count == 2 ? Double(parts[1]) : 1
        guard let size, size.isFinite else { return nil }
        if let c = PiPCorner(rawValue: String(place)) {
            corner = c
            x = 0
            y = 0
            scale = Self.fit(size)
            return
        }
        let v = place.split(separator: ",").compactMap { Double($0) }
        guard v.count == 2, v.allSatisfy({ (0...1).contains($0) }) else { return nil }
        corner = nil
        x = v[0]
        y = v[1]
        scale = Self.fit(size)
    }

    private static func fit(_ s: Double) -> Double { min(max(s, scales.lowerBound), scales.upperBound) }

    var rawValue: String { (corner?.rawValue ?? "\(x),\(y)") + (scale == 1 ? "" : "*\(scale)") }

    /// 読み上げ用
    var name: String { corner?.name ?? "好きな場所" }

    /// 小窓の位置と大きさ（原点は左上）。縦横比の違う枠に替わっても、枠の外に出ないように収める
    func rect(width w: CGFloat, height h: CGFloat) -> CGRect {
        if let corner { return corner.rect(width: w, height: h, scale: scale) }
        let size = PiPCorner.topLeft.rect(width: w, height: h, scale: scale).size
        return CGRect(x: min(max(w * x, 0), max(w - size.width, 0)), y: min(max(h * y, 0), max(h - size.height, 0)),
                      width: size.width, height: size.height)
    }
}

/// 前と後ろのカメラで同時に録る（F16）。AVCaptureMultiCamSession で 2 つのカメラのコマを受け取り、
/// 大きい画面に小窓を重ねた 1 本のビデオにする（Core Image で合成し、AVAssetWriter で記録）。
/// 記録は 1080p・30fps・SDR の HEVC、縦向き。LUT を当てているときは合成した画面に当てる。
/// 写真（F48）でも使う。写真では後ろのカメラを大きい形式（1200 万画素まで）にし、シャッターで合成のコマを 1 枚の HEIF にする
/// （写真の出力は使わないので、シャッターの音の決まりに関わらない）。
/// 無音かどうかは実機で未確認（F16 の確かめること）。
final class DualCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 機種で決まるので、1 回だけ調べる（画面を描き直すたびに読まれる）
    /// 画面の見た目を確かめる場面（シミュレータだけ）では、ボタンの並びを実機とそろえるために使えることにする（動かしはしない）
    static let isSupported = StoreDemo.review
        || (AVCaptureMultiCamSession.isMultiCamSupported
            && AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
            && AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil)

    static let spec = VideoSpec(resolution: .hd, fps: 30, hdr: false)
    /// 録るフレームレート（形式に当てる値）
    static let specFps = Int32(spec.fps)

    let session = AVCaptureMultiCamSession()
    let presenter = FramePresenter()
    /// 状態が変わったとき（メインスレッド）
    var onState: (@MainActor (CameraState) -> Void)?
    /// 画面に 1 行の知らせを出したいとき（メインスレッド。F37 のコマ落ち・色の固定など）
    var onNotice: (@MainActor (String) -> Void)?

    private let sessionQueue = DispatchQueue(label: "shizuka.dual.session")
    private let queue = DispatchQueue(label: "shizuka.dual.frames", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private let backOut = AVCaptureVideoDataOutput()
    private let frontOut = AVCaptureVideoDataOutput()
    private let audioOut = AVCaptureAudioDataOutput()
    private var configured = false
    /// いまの後ろのカメラの形式が写真用（F48）か。形式を当てられなかったら nil（次に動かすときに当て直す）。sessionQueue の上で触る
    private var configuredPhoto: Bool?
    private var backDevice: AVCaptureDevice?
    private var micInput: AVCaptureDeviceInput?
    /// 風の音を減らす（F52）。内蔵マイクのときだけ true
    private var windNoise = false
    private var state = CameraState()

    private let lock = NSLock()
    private var swap = false
    private var corner: PiPSpot = .topLeft
    private var cube: LUTCube?
    private var strength: Double = 1
    /// 写り（F19）。同時撮影では本体だけ（合成した 1 枚に当てる。レンズは小窓ごとゆがむ・暗くなるので使わない）
    private var body: BodyLook?
    private var bodyStrength: Double = 1
    /// 日付の写し込み（F20）。合成した画の右下に入れる（小窓には入れない）
    private var date = false
    /// 端末が熱いあいだ、写りの重い効果（輪郭）を外す
    private var light = false
    /// 写真（F48）の縦横比。ビデオでは nil（lock で守る）
    private var photoAspect: AspectRatio?
    private var pressureObservation: NSKeyValueObservation?
    // F37（sessionQueue の上で触る）
    /// つないだ 2 つのカメラと、前のカメラのつながり
    private var devices: [AVCaptureDevice] = []
    private var frontConnection: AVCaptureConnection?
    /// 前のカメラを鏡のまま記録する・レンズの歪み補正
    private var mirrorFront = true
    private var distortionCorrection = true
    /// 録画を始めたら色を固定する。固定したカメラ（止めたら自動に戻す）
    private var lockWBOnRecord = false
    private var wbLockedByRecording: [AVCaptureDevice] = []
    /// コマが落ちたときの動き（lock で守る）
    private var dropAction: DropAction = .notify

    // コマ（queue の上で触る）
    private var latestBack: CIImage?
    private var latestFront: CIImage?
    /// 届いたコマの大きさと鏡。後ろは .wide、前は .front（queue の上で触る）
    private var raw: [QuadCamera.Lens: LensControl.Raw] = [:]
    private var latestComposite: CIImage?
    /// 後ろのカメラの最後のコマの時刻（写真の保存で年代の写りの時計に使う。F48）
    private var latestBackSeconds: Double = 0
    private var writer: LUTMovieWriter?
    private var recording = false
    /// 録画を始めたときの「軽くする」。録画中は写りを変えない
    private var recordingLight = false
    // 年代の写り（F20。queue の上で触る）。LUTPipeline と同じ
    private var eraSeed = EraClock.newSeed()
    private var eraFrame = 0
    private var eraStart: CMTime?
    private var recordingDate: String?
    private var heldFrame: CIImage?
    /// これより前の時刻のコマは使わない（止める前・形式を当て直す前のコマを写真にしない。C2。queue の上で触る）
    private var acceptFrom = CMTime.zero
    /// 前のカメラの最後のコマの時刻（queue の上で触る）
    private var latestFrontTime = CMTime.invalid
    /// 熱いときに下げたフレームレート（C15。sessionQueue の上で触る）。nil は下げていない
    private var heatFps: Int32?
    /// 後ろのカメラに当てる形式とフレームレートの組
    private struct Fit {
        let format: AVCaptureDevice.Format
        let fps: Int32

        /// 1 秒に受け取る画素の数（軽い順に試すときの目安）
        var load: Int {
            let d = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return Int(d.width) * Int(d.height) * Int(fps)
        }

        var text: String {
            let d = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return "\(d.width)×\(d.height)・\(fps)fps"
        }
    }

    /// いま後ろのカメラに当てているもの（写真で 15fps にしたときなどのフレームレートも。sessionQueue の上で触る）
    private var fit: Fit?
    /// 前に動いたもの（写真とビデオで別に覚える）。次からは探さずにこれを当てるので、すぐ始まる
    private var knownFits: [Bool: Fit] = [:]
    /// 写真の HEIF を書くキュー（コマのキューで書くと、そのあいだのコマが落ちる。C1）。撮った人が仕上がりを待っているので優先を高くする
    private let encodeQueue = DispatchQueue(label: "shizuka.dual.encode", qos: .userInitiated, autoreleaseFrequency: .workItem)

    override init() {
        super.init()
        for o in [backOut, frontOut] {
            o.alwaysDiscardsLateVideoFrames = true
            o.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            o.setSampleBufferDelegate(self, queue: queue)
        }
        // 後ろのカメラは形式の大きさのまま受け取る（写真（F48）の大きい形式が、画面の大きさに縮めて届かないように。夜と同じ）
        backOut.automaticallyConfiguresOutputBufferDimensions = false
        backOut.deliversPreviewSizedOutputBuffers = false
        audioOut.setSampleBufferDelegate(self, queue: queue)
        state.mode = .video
        state.dual = true
        state.zoomPresets = []
        state.videoOptions = [Self.spec]
        state.video = Self.spec
        observeSession()
        watchSubject()
    }

    /// アプリが同時撮影を使っている（start から stop まで）。中断・メディアの仕組みの作り直しのあとに動かし直すかに使う。sessionQueue の上で触る
    private var wantsRunning = false
    /// エラーのあとの動かし直しの上限。sessionQueue の上で触る
    private var restarts = RestartLimit()
    private var sessionObservers: [NSObjectProtocol] = []

    /// 中断・実行時のエラーを受けて、止まったことと理由を画面に伝え、必要なら動かし直す（B2。CaptureEngine と同じ）
    private func observeSession() {
        let center = NotificationCenter.default
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            self.setStartError(error)
            let reset = error?.code == .mediaServicesWereReset
            self.sessionQueue.async {
                // 止まったら録画を閉じてそこまでを保存し、止まる前のコマを捨てる（L1）
                if !self.session.isRunning { self.closeRecording(note: CaptureEngine.stoppedNote) }
                // アプリが同時撮影を使っているときは動かし直す（L4。続けて失敗するときは RestartLimit の回数まで）
                var gaveUp = false
                if self.wantsRunning, !self.session.isRunning {
                    if self.restarts.allow() {
                        self.session.startRunning()
                        self.restarts.done()
                    } else {
                        gaveUp = true
                    }
                }
                self.state.running = self.session.isRunning
                if !reset || gaveUp, self.wantsRunning, !self.session.isRunning { self.state.interruption = CaptureEngine.runtimeStopText }
                self.publish()
            }
        })
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let raw = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
            let why = raw.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:)).flatMap(CaptureEngine.interruptionText)
            self.sessionQueue.async {
                // コマが来なくなるだけで録画は閉じないので、ここで閉じてそこまでを保存する（L1。CaptureEngine と同じ）
                self.closeRecording(note: CaptureEngine.interruptedNote)
                self.state.running = false
                self.state.interruption = why
                self.publish()
            }
        })
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.sessionQueue.async {
                if !self.wantsRunning {
                    // 中断のあいだに使うのをやめた：システムが動かし直していても止める（ほかのセッションとカメラを取り合わない）
                    self.session.stopRunning()
                } else if !self.session.isRunning {
                    self.session.startRunning()
                }
                self.state.running = self.session.isRunning
                self.state.interruption = nil
                self.publish()
            }
        })
    }

    // MARK: - 設定

    func set(swap: Bool, corner: PiPSpot) {
        lock.lock()
        self.swap = swap
        self.corner = corner
        lock.unlock()
    }

    func setLUT(_ cube: LUTCube?, strength: Double) {
        lock.lock()
        self.cube = cube
        self.strength = strength
        lock.unlock()
    }

    /// aspect は写真（F48）の縦横比。ビデオでは nil（コマの全体に掛ける）
    func setLook(body: BodyLook?, strength: Double, date: Bool, aspect: AspectRatio?) {
        lock.lock()
        self.body = body
        bodyStrength = strength
        self.date = date
        photoAspect = aspect
        lock.unlock()
    }

    /// 前のカメラの左右と歪み補正（F37）。つないだあとなら、すぐ当て直す。
    /// 同時撮影のプレビューは記録する合成の画そのものなので、小窓の左右も記録と同じになる
    func setCaptureOptions(mirrorFront: Bool, distortionCorrection: Bool) {
        sessionQueue.async {
            self.mirrorFront = mirrorFront
            self.distortionCorrection = distortionCorrection
            if self.configured { self.applyCaptureOptions() }
        }
    }

    /// 録画の決まり（F37）：色の固定とコマ落ちの動き。録画を始める前に呼ぶ
    func setRecordOptions(lockWB: Bool, dropAction: DropAction) {
        lock.lock()
        self.dropAction = dropAction
        lock.unlock()
        sessionQueue.async { self.lockWBOnRecord = lockWB }
    }

    /// sessionQueue の上で
    private func applyCaptureOptions() {
        if let c = frontConnection, c.isVideoMirroringSupported, c.isVideoMirrored != mirrorFront {
            session.beginConfiguration()
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = mirrorFront
            session.commitConfiguration()
        }
        for d in devices where d.isGeometricDistortionCorrectionSupported && d.isGeometricDistortionCorrectionEnabled != distortionCorrection {
            do {
                try d.lockForConfiguration()
                d.isGeometricDistortionCorrectionEnabled = distortionCorrection
                d.unlockForConfiguration()
            } catch {
                AppLog.error("レンズのゆがみ補正を切り替えられませんでした", error)
                notice("レンズのゆがみ補正を切り替えられませんでした。")
            }
        }
    }

    /// 録画を始めるときに、自動の色をいまの色で固定する（sessionQueue の上で）。
    /// 倍率の値は渡さず、いまの値のまま固定する方式（locked）なので、倍率が範囲の外で例外になることはない
    private func lockWhiteBalanceForRecording() {
        // 録っている途中に重ねて呼ばれたとき（L10）、固定した控えを消さない（消すと、録画のあとで色を自動に戻せない）
        guard wbLockedByRecording.isEmpty, lockWBOnRecord else { return }
        for d in devices where d.whiteBalanceMode == .continuousAutoWhiteBalance && d.isWhiteBalanceModeSupported(.locked) {
            do {
                try d.lockForConfiguration()
                d.whiteBalanceMode = .locked
                d.unlockForConfiguration()
                wbLockedByRecording.append(d)
            } catch {
                AppLog.error("色を固定できませんでした", error)
                notice("ホワイトバランスを固定できませんでした。")
            }
        }
    }

    /// 録画で固定した色を自動に戻す（sessionQueue の上で）。固定したものだけ戻す
    private func releaseWhiteBalanceAfterRecording() {
        for d in wbLockedByRecording where d.whiteBalanceMode == .locked && d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            do {
                try d.lockForConfiguration()
                d.whiteBalanceMode = .continuousAutoWhiteBalance
                d.unlockForConfiguration()
            } catch {
                AppLog.error("色を自動に戻せませんでした", error)
                notice("ホワイトバランスを自動に戻せませんでした。")
            }
        }
        wbLockedByRecording = []
    }

    private func notice(_ text: String) {
        Task { @MainActor [onNotice] in onNotice?(text) }
    }

    /// 状態を画面へ送る。メインキューに順に積む（Task だと届く順が入れ替わることがあり、古い状態が新しい状態を上書きする。B15）
    private func publish() {
        let s = state
        let cb = onState
        DispatchQueue.main.async {
            MainActor.assumeIsolated { cb?(s) }
        }
    }

    // MARK: - 開始・停止

    /// 動かす。photo は写真（F48）で使うか。動いているときに写真とビデオを切り替えると、後ろのカメラの形式だけ当て直す。
    /// 失敗したら理由の文を返す（メインスレッド）
    func start(photo: Bool, withAudio: Bool, manualAudio: Bool, mixAudio: Bool, windNoise: Bool,
               failed: @escaping @MainActor (String) -> Void) {
        sessionQueue.async {
            self.wantsRunning = true
            /// 始められなかった：動かし直しの対象から外して理由を返す
            func giveUp(_ why: String) {
                self.wantsRunning = false
                Task { @MainActor in failed(why) }
            }
            if !self.configured {
                if let why = self.configure() { return giveUp(why) }
                self.configured = true
            }
            // 止まっているあいだに、ふつうのカメラ・カメラごとの同時撮影（F68）が、同じカメラの形式・拡大・明るさを変えていることがある
            let refit = self.configuredPhoto != photo || !self.formatsIntact
            if refit || !self.session.isRunning { self.releaseLenses() }
            if refit {
                // 形式は止めてから選び直す（重い形式を試しているあいだに、動いているセッションがエラーで止まらないように）
                self.session.stopRunning()
                self.restoreFrontFormat()
            }
            self.session.automaticallyConfiguresApplicationAudioSession = !manualAudio
            // 音楽を止めずに録画（F50）。ふつうのカメラと同じ（CaptureEngine）
            self.session.configuresApplicationAudioSessionToMixWithOthers = mixAudio
            self.windNoise = windNoise
            self.setAudio(withAudio)
            self.applyWindNoise()
            // 音までつないだあとの負荷で形式を選ぶ（負荷はつないでいるもの全部で決まる）
            if refit {
                guard let back = self.backDevice else { return giveUp("カメラをつなげませんでした") }
                guard self.fitBackFormat(back, photo: photo) else { return giveUp(Self.costNote(photo: photo)) }
            }
            if !self.session.isRunning { self.startWithFallback() }
            // 熱いあいだは下げたフレームレートのまま（C15）
            self.applyFrameRate()
            // 動かし直した（形式を当て直した）あとのコマだけを使う（C2）
            self.forgetFrames(before: CMClockGetTime(self.session.synchronizationClock ?? CMClockGetHostTimeClock()))
            self.state.running = self.session.isRunning
            self.state.audio = self.micInput != nil
            self.state.mode = photo ? .photo : .video
            if self.session.isRunning {
                self.state.interruption = nil
                self.knownFits[photo] = self.fit
            }
            self.publish()
            // 電話などでカメラを使えないだけなら、失敗にしない（中断が終わったら動かし直す。observeSession）
            if !self.session.isRunning, !self.session.isInterrupted {
                // 次に入れたときは、形式を選ぶ所からやり直す
                self.configuredPhoto = nil
                self.knownFits[photo] = nil
                giveUp("同時撮影を始められませんでした" + self.startErrorNote())
            }
        }
    }

    /// 動かす。始まらなければ、負荷が収まった次に軽い形式に替えて動かし直す（sessionQueue の上で）。
    /// startRunning は始まるか失敗するまで戻らず、失敗は runtimeErrorNotification で届く（Apple の説明）
    /// https://developer.apple.com/documentation/avfoundation/avcapturesession/startrunning()
    private func startWithFallback() {
        setStartError(nil)
        session.startRunning()
        guard let back = backDevice, let photo = configuredPhoto else { return }
        // 画素数 × コマ数が、前より 3 割以上小さいものを、3 回まで試す
        for _ in 0..<3 {
            guard !session.isRunning, !session.isInterrupted, let now = fit else { return }
            let why = startErrorNote(always: true)
            guard let next = search(back, in: Self.candidates(back, photo: photo).filter { $0.load * 10 <= now.load * 7 }) else { return }
            AppLog.note("同時撮影が始まらないので軽い形式にする：\(next.text)\(why)")
            fitted(next, photo: photo)
            session.startRunning()
        }
    }

    /// 最後に届いた実行時のエラー（通知は別のスレッドで届くので lock で守る）
    private var startError: AVError?
    private func setStartError(_ e: AVError?) {
        lock.lock()
        startError = e
        lock.unlock()
    }

    /// 始まらなかった理由の番号。確認用のビルドの知らせと、記録にだけ出す
    private func startErrorNote(always: Bool = false) -> String {
        guard always || Experimental.enabled else { return "" }
        lock.lock()
        let e = startError
        lock.unlock()
        return String(format: "（%@・負荷 %.2f／%.2f）", e.map { "エラー \($0.code.rawValue)" } ?? "エラーなし",
                      session.hardwareCost, session.systemPressureCost)
    }

    private var frontDevice: AVCaptureDevice? { devices.first { $0.position == .front } }

    /// 2 つのカメラの形式が、最後に当てたもののままか（sessionQueue の上で）
    private var formatsIntact: Bool {
        guard let fit, let back = backDevice, let front = frontDevice else { return false }
        return back.activeFormat == fit.format && front.activeFormat == Self.format(front)
    }

    /// 前のカメラを 1080p・30fps に戻す（sessionQueue の上で、止めてから）
    private func restoreFrontFormat() {
        guard let front = frontDevice, let fmt = Self.format(front), front.activeFormat != fmt else { return }
        do {
            try front.lockForConfiguration()
            front.activeFormat = fmt
            if front.isAutoVideoFrameRateEnabled { front.isAutoVideoFrameRateEnabled = false }
            front.setFixedFrameDuration(CMTime(value: 1, timescale: CMTimeScale(Self.spec.fps)))
            front.unlockForConfiguration()
        } catch {
            AppLog.error("前面カメラを設定できませんでした", error)
            notice("前面カメラを設定できませんでした。")
        }
    }

    /// 止める。録画中ならそこまでを保存する。止まったら then を呼ぶ（メインスレッド）
    func stop(then: (@MainActor () -> Void)? = nil) {
        queue.async {
            if self.recording { self.writer?.finish() }
        }
        sessionQueue.async {
            self.wantsRunning = false
            // 中断で止まっているとき（isRunning は false）も呼ぶ。呼ばないと、中断が終わったときにシステムが動かし直し、
            // 次に動かしたセッションとカメラを取り合う（Apple の説明：stopRunning を呼ばなければ、動かす頼みは残る）
            // https://developer.apple.com/documentation/avfoundation/avcapturesession/interruptionreason/videodevicenotavailableinbackground
            self.session.stopRunning()
            self.releaseLenses()
            // 止める前のコマを持ち続けない（次に動かしたときに古いコマを写真にしない。カメラのバッファも返す。C2）
            self.forgetFrames(before: CMClockGetTime(self.session.synchronizationClock ?? CMClockGetHostTimeClock()))
            self.state.running = false
            self.publish()
            if let then { Task { @MainActor in then() } }
        }
    }

    // MARK: - 1 つずつのカメラのピントと拡大

    /// 画に出ている所（0〜1）にピントと明るさを合わせる。aspect は画に出ている所の幅 ÷ 高さ
    func focus(_ lens: QuadCamera.Lens, at p: CGPoint, aspect: CGFloat) {
        queue.async {
            guard let raw = self.raw[lens] else { return }
            self.sessionQueue.async {
                guard let (dev, out) = self.control(lens) else { return }
                LensControl.focus(dev, at: LensControl.devicePoint(p, aspect: aspect, raw: raw, front: lens == .front, output: out))
            }
        }
    }

    private let zooms = LatestValues<QuadCamera.Lens, Double>()

    /// 拡大する（続けて届いたら最後の値だけを当てる）。このカメラでは拡大できなければ refused を呼ぶ（メインスレッド）
    func setZoom(_ lens: QuadCamera.Lens, to z: Double, refused: @escaping @MainActor () -> Void) {
        guard zooms.put(lens, z) else { return }
        sessionQueue.async {
            guard let latest = self.zooms.take(lens), let (dev, _) = self.control(lens) else { return }
            guard let now = LensControl.zoom(dev, to: latest) else {
                Task { @MainActor in refused() }
                return
            }
            self.state.lensZoom[lens] = now > 1.01 ? now : nil
            self.publish()
        }
    }

    /// 操作するカメラと出力（sessionQueue の上で）
    private func control(_ lens: QuadCamera.Lens) -> (AVCaptureDevice, AVCaptureOutput)? {
        guard session.isRunning else { return nil }
        if lens == .front { return devices.first { $0.position == .front }.map { ($0, frontOut) } }
        return backDevice.map { ($0, backOut) }
    }

    /// カメラの拡大とピントを元に戻す（sessionQueue の上で）
    private func releaseLenses() {
        devices.forEach(LensControl.release)
        state.lensZoom = [:]
    }

    /// タップでピントを合わせた所から被写体が変わったら、中央の自動に戻す
    private func watchSubject() {
        sessionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: nil
        ) { [weak self] note in
            guard let self, let dev = note.object as? AVCaptureDevice else { return }
            self.sessionQueue.async {
                guard self.session.isRunning, self.devices.contains(dev) else { return }
                LensControl.resetFocus(dev)
            }
        })
    }

    /// カメラが止まったとき：録画中ならそこまでを保存し、止まる前のコマを捨てる（sessionQueue の上で呼ぶ。L1）
    private func closeRecording(note: String) {
        queue.async {
            if self.recording { self.writer?.finish(note: note) }
        }
        forgetFrames(before: CMClockGetTime(session.synchronizationClock ?? CMClockGetHostTimeClock()))
    }

    /// 持っているコマを捨て、time より前のコマを使わないようにする（C2）
    private func forgetFrames(before time: CMTime) {
        queue.async {
            self.latestBack = nil
            self.latestFront = nil
            self.latestComposite = nil
            self.heldFrame = nil
            self.latestFrontTime = .invalid
            self.acceptFrom = time
        }
    }

    /// 2 つのカメラと出力をつなぐ（sessionQueue の上で）。できなければ理由を返す
    private func configure() -> String? {
        guard Self.isSupported,
              let back = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let front = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            return "この機種では、前面カメラと背面カメラを同時に使えません"
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        // 途中で失敗したら、足したものを外してから返す（残したままだと、次にオンにしたときに入力を足せず必ず失敗する）
        var addedInputs: [AVCaptureInput] = []
        var addedOutputs: [AVCaptureOutput] = []
        var addedConnections: [AVCaptureConnection] = []
        func fail(_ why: String) -> String {
            for c in addedConnections { session.removeConnection(c) }
            for o in addedOutputs { session.removeOutput(o) }
            for i in addedInputs { session.removeInput(i) }
            devices = []
            frontConnection = nil
            backDevice = nil
            configuredPhoto = nil
            return why
        }
        devices = []
        frontConnection = nil
        for (dev, out, mirror) in [(back, backOut, false), (front, frontOut, true)] {
            guard let fmt = Self.format(dev) else { return fail("同時撮影に使える形式が見つかりません") }
            do {
                try dev.lockForConfiguration()
                dev.activeFormat = fmt
                // 単独のカメラで付けたフレームレートの自動（F59）が残っていると、間隔を当てるときに例外になるので外す
                if dev.isAutoVideoFrameRateEnabled { dev.isAutoVideoFrameRateEnabled = false }
                let d = CMTime(value: 1, timescale: CMTimeScale(Self.spec.fps))
                dev.setFixedFrameDuration(d)
                dev.unlockForConfiguration()
            } catch {
                return fail("カメラを設定できませんでした")
            }
            guard let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
                return fail("カメラをつなげませんでした")
            }
            session.addInputWithNoConnections(input)
            addedInputs.append(input)
            guard session.canAddOutput(out) else { return fail("カメラをつなげませんでした") }
            session.addOutputWithNoConnections(out)
            addedOutputs.append(out)
            guard let port = input.ports(for: .video, sourceDeviceType: dev.deviceType, sourceDevicePosition: dev.position).first else {
                return fail("カメラをつなげませんでした")
            }
            let conn = AVCaptureConnection(inputPorts: [port], output: out)
            guard session.canAddConnection(conn) else { return fail("カメラをつなげませんでした") }
            session.addConnection(conn)
            addedConnections.append(conn)
            if !mirror { observePressure(dev) }
            // 縦向きで受け取る。前面は設定（F37「鏡のまま保存」。既定は鏡に映したように）に合わせる
            if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = mirror && mirrorFront
            }
            if mirror { frontConnection = conn }
            devices.append(dev)
        }
        backDevice = back
        // 後ろのカメラの形式は、この構成を確定したあとに start で選ぶ（fitBackFormat）
        for d in devices where d.isGeometricDistortionCorrectionSupported && d.isGeometricDistortionCorrectionEnabled != distortionCorrection {
            do {
                try d.lockForConfiguration()
                d.isGeometricDistortionCorrectionEnabled = distortionCorrection
                d.unlockForConfiguration()
            } catch {
                AppLog.error("レンズのゆがみ補正を切り替えられませんでした", error)
                notice("レンズのゆがみ補正を切り替えられませんでした。")
            }
        }
        return nil
    }

    /// 端末の熱の状態を見る（F19）。上がったら写りを軽くして、画面に注意を出す。
    /// 録画は途中で軽くせず、続けられないほど熱くなったら、そこまでを保存して止める
    private func observePressure(_ device: AVCaptureDevice) {
        pressureObservation = device.observe(\.systemPressureState, options: [.initial, .new]) { [weak self] d, _ in
            let level = d.systemPressureState.level
            let hot = level == .serious || level == .critical || level == .shutdown
            let stop = level == .critical || level == .shutdown
            guard let self else { return }
            self.lock.lock()
            self.light = hot
            self.lock.unlock()
            // 同時撮影の録画はどれも 2 つのカメラを動かし合成するので、写りの有無にかかわらず止めて保存する（L1）
            if stop {
                self.queue.async {
                    if self.recording { self.writer?.finish(note: CaptureEngine.heatStopNote) }
                }
            }
            self.sessionQueue.async {
                // 2 つのカメラを動かすと熱くなりやすいので、熱くなったらフレームレートを下げる（serious で 24、critical 以上で 15。C15）
                let want: Int32? = stop ? 15 : hot ? 24 : nil
                if self.heatFps != want {
                    self.heatFps = want
                    // 止めたあとは当てない（同じカメラを、ふつうのカメラが使っている）。次に動かすときに start が当てる
                    if self.wantsRunning { self.applyFrameRate() }
                }
                guard self.state.hot != hot else { return }
                self.state.hot = hot
                self.publish()
            }
        }
    }

    /// 2 つのカメラのフレームレートを、形式を当てたときの値と熱で下げた値の小さいほうにする（sessionQueue の上で。C15）。
    /// 形式が出せない値は当てない
    private func applyFrameRate() {
        let full = fit?.fps ?? Self.specFps
        let fps = min(full, heatFps ?? full)
        for d in devices {
            let rate = d === backDevice ? fps : min(Self.specFps, heatFps ?? Self.specFps)
            guard d.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= Double(rate) && Double(rate) <= $0.maxFrameRate }) else { continue }
            let dur = CMTime(value: 1, timescale: CMTimeScale(rate))
            // 単独のカメラで付けたフレームレートの自動（F59）が残っていれば、長さが同じでも外す
            guard d.isAutoVideoFrameRateEnabled || d.activeVideoMinFrameDuration != dur || d.activeVideoMaxFrameDuration != dur else { continue }
            do {
                try d.lockForConfiguration()
                if d.isAutoVideoFrameRateEnabled { d.isAutoVideoFrameRateEnabled = false }
                d.setFixedFrameDuration(dur)
                d.unlockForConfiguration()
            } catch {
                AppLog.error("フレームレートを変えられませんでした", error)
                notice("フレームレートを変えられませんでした。")
            }
        }
    }

    private static func costNote(photo: Bool) -> String {
        photo ? "この機種では、同時撮影を使えません" : "この機種では、この画質で同時撮影を使えません"
    }

    /// 後ろのカメラの形式を選ぶ（sessionQueue の上で、止めてから。構成の変更のあいだに呼ばない）。どれも収まらなければ false。
    /// 前に動いた形式が分かっていればそれを当て、はじめてのときだけ候補を順に当てて探す
    private func fitBackFormat(_ dev: AVCaptureDevice, photo: Bool) -> Bool {
        configuredPhoto = nil
        // 写真は 4:2:0 で受け取る（1200 万画素を BGRA で 30 コマ受け取ると、メモリの行き来が倍近くになる）。
        // ビデオはいままでどおり BGRA
        let pixel = photo ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_32BGRA
        backOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: pixel]
        if let known = knownFits[photo], commitBack(dev, known), session.hardwareCost <= 1 {
            fitted(known, photo: photo)
            return true
        }
        guard let first = search(dev, in: Self.candidates(dev, photo: photo)) else { return false }
        fitted(first, photo: photo)
        return true
    }

    /// 候補を順に当てて確定し、2 つのカメラの負荷（hardwareCost）と熱の負荷（systemPressureCost）がどちらも 1 以下になる
    /// 最初のものを返す（当てたままにする）。無ければ hardwareCost だけ収まるもののうち、熱の負荷がいちばん低いもの。
    /// 負荷は必ず commitConfiguration のあとに読む：確定するまでセッションの構成は変わらない（Apple の説明）。
    /// 2026-12-22 まで確定の前に読んでいて、重すぎる形式のまま動かそうとしていた
    /// https://developer.apple.com/documentation/avfoundation/avcapturesession/beginconfiguration()
    /// https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/hardwarecost
    /// https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/systempressurecost
    private func search(_ dev: AVCaptureDevice, in list: [Fit]) -> Fit? {
        var hot: (fit: Fit, heat: Float)?
        for f in list {
            guard commitBack(dev, f) else { return nil }
            let hw = session.hardwareCost, heat = session.systemPressureCost
            AppLog.note(String(format: "同時撮影の負荷：%@ hardwareCost %.3f systemPressureCost %.3f", f.text, hw, heat))
            guard hw <= 1 else { continue }
            if heat <= 1 { return f }
            if heat < hot?.heat ?? .infinity { hot = (f, heat) }
        }
        guard let hot, commitBack(dev, hot.fit) else { return nil }
        return hot.fit
    }

    /// 試す形式の順。大きい順で、30fps のものを先に
    private static func candidates(_ dev: AVCaptureDevice, photo: Bool) -> [Fit] {
        // 写真は大きさごとに 1 つだけ試す（同じ大きさの形式がいくつもある）。ビデオは 1080p だけ
        var sizes = Set<Int64>()
        let formats = (photo ? photoFormats(dev) : (format(dev).map { [$0] } ?? [])).filter {
            let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return sizes.insert(Int64(d.width) << 32 | Int64(d.height)).inserted
        }
        // 写真はコマを 1 枚使うだけなので、15fps に下げてもよい。ビデオは 30fps で録る
        let rates: [Int32] = photo ? [specFps, 15] : [specFps]
        return rates.flatMap { fps in
            formats.filter { f in
                f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Double(fps) && Double(fps) <= $0.maxFrameRate }
            }.map { Fit(format: $0, fps: fps) }
        }
    }

    /// 後ろのカメラに形式を当てて構成を確定する（このあとで負荷を読める）
    private func commitBack(_ dev: AVCaptureDevice, _ f: Fit) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        return setBack(dev, format: f.format, fps: f.fps)
    }

    /// 後ろのカメラに形式とフレームレートを当てる。当てられなければ知らせて false
    private func setBack(_ dev: AVCaptureDevice, format f: AVCaptureDevice.Format, fps: Int32) -> Bool {
        do {
            try dev.lockForConfiguration()
            dev.activeFormat = f
            // 単独のカメラで付けたフレームレートの自動（F59）が残っていると、間隔を当てるときに例外になるので外す
            if dev.isAutoVideoFrameRateEnabled { dev.isAutoVideoFrameRateEnabled = false }
            let d = CMTime(value: 1, timescale: CMTimeScale(fps))
            dev.setFixedFrameDuration(d)
            dev.unlockForConfiguration()
            return true
        } catch {
            AppLog.error("カメラを設定できませんでした", error)
            notice("カメラを設定できませんでした。同時撮影を一度切って、入れ直してください。")
            return false
        }
    }

    /// 形式が決まった：写真の寸法を出し、熱で下げたフレームレートを当て直す
    private func fitted(_ f: Fit, photo: Bool) {
        configuredPhoto = photo
        fit = f
        applyFrameRate()
        // 縦向きで受け取るので、形式の幅と高さを入れ替えた大きさの中央 3:4 が保存の土台
        let dim = CMVideoFormatDescriptionGetDimensions(f.format.formatDescription)
        let size = Self.photoBase(CGRect(x: 0, y: 0, width: Int(dim.height), height: Int(dim.width))).size
        state.photoWidth = Int32(size.width)
        state.photoHeight = Int32(size.height)
    }

    /// 写真（F48）で受け取るコマの大きさの上限（1200 万画素。夜・ベストショットと同じくらい）
    static let maxPhotoPixels = 12_200_000

    /// 写真（F48）で後ろのカメラに使う形式の候補。同時撮影に使えて 30fps を出せる 8bit の形式で、受け取るコマが 1200 万画素まで。
    /// 縦長 3:4 に切り抜いたあとの大きさの大きい順（同じなら受け取るコマの小さい順。余計に受け取らない）
    private static func photoFormats(_ d: AVCaptureDevice) -> [AVCaptureDevice.Format] {
        let ok = d.formats.filter { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let t = CMFormatDescriptionGetMediaSubType(f.formatDescription)
            return f.isMultiCamSupported
                && (t == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || t == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                && Int(dim.width) * Int(dim.height) <= maxPhotoPixels
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 15 && 30 <= $0.maxFrameRate }
        }
        func pixels(_ f: AVCaptureDevice.Format) -> (base: CGFloat, full: Int) {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let b = photoBase(CGRect(x: 0, y: 0, width: Int(dim.width), height: Int(dim.height))).size
            return (b.width * b.height, Int(dim.width) * Int(dim.height))
        }
        return ok.sorted { a, b in
            let (pa, pb) = (pixels(a), pixels(b))
            return pa.base != pb.base ? pa.base > pb.base : pa.full < pb.full
        }
    }

    /// 写真（F48）の土台：コマの中央を 4:3（縦のコマなら 3:4）に切り抜いた枠。ふつうの写真と同じ形にそろえる
    static func photoBase(_ ext: CGRect) -> CGRect {
        guard let c = PhotoCrop.cropRect(width: Int(ext.width), height: Int(ext.height), aspect: .r4x3) else { return ext }
        return c.offsetBy(dx: ext.minX, dy: ext.minY)
    }

    /// 縦横比の枠：ext の中央を aspect（短い辺 ÷ 長い辺）に切り抜いた枠。画面の切り抜きの枠（AspectMask）と同じ形
    static func aspectArea(_ ext: CGRect, aspect: AspectRatio) -> CGRect {
        let w = ext.width, h = ext.height
        guard w > 0, h > 0 else { return ext }
        let r = CGFloat(aspect.shortOverLong)
        let size = (w / h) <= r ? CGSize(width: w, height: w / r) : CGSize(width: h * r, height: h)
        return CGRect(x: ext.minX + (w - size.width) / 2, y: ext.minY + (h - size.height) / 2, width: size.width, height: size.height)
    }

    /// 1080p・30fps を出せて、同時撮影に使えるフォーマット（8bit を優先）
    private static func format(_ d: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let ok = d.formats.filter { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return f.isMultiCamSupported && dim.width == 1920 && dim.height == 1080
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && 30 <= $0.maxFrameRate }
        }
        let eight = ok.filter {
            let t = CMFormatDescriptionGetMediaSubType($0.formatDescription)
            return t == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || t == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
        return eight.first ?? ok.first
    }

    /// マイクの許可が出たあとに呼ぶ。録画を始める前にマイクをつなぎ直す（startRecording と同じキューなので、この後の録画から音が入る）
    func refreshAudio(withAudio: Bool) {
        sessionQueue.async {
            guard self.configured else { return }
            self.setAudio(withAudio)
            self.applyWindNoise()
            self.state.audio = self.micInput != nil
            self.publish()
        }
    }

    /// 風の音を減らす（F52）を切り替える。動いたまま、つないでいるマイクに当てる
    func setWindNoise(_ on: Bool) {
        sessionQueue.async {
            self.windNoise = on
            self.applyWindNoise()
        }
    }

    /// つないでいるマイクに風の音を減らす設定を当てる（sessionQueue の上で）。対応しない入力では何もしない
    /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/iswindnoiseremovalenabled （iOS 18）
    private func applyWindNoise() {
        guard let micInput, micInput.isWindNoiseRemovalSupported else { return }
        if micInput.isWindNoiseRemovalEnabled != windNoise { micInput.isWindNoiseRemovalEnabled = windNoise }
    }

    /// マイクをつなぐ・外す（sessionQueue の上で）
    private func setAudio(_ on: Bool) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if !on {
            if let micInput {
                session.removeInput(micInput)
                self.micInput = nil
            }
            if session.outputs.contains(audioOut) { session.removeOutput(audioOut) }
            return
        }
        guard micInput == nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let mic = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: mic), session.canAddInput(input) else { return }
        session.addInputWithNoConnections(input)
        if !session.outputs.contains(audioOut), session.canAddOutput(audioOut) { session.addOutputWithNoConnections(audioOut) }
        guard let port = input.ports(for: .audio, sourceDeviceType: mic.deviceType, sourceDevicePosition: .unspecified).first
                ?? input.ports.first(where: { $0.mediaType == .audio }) else {
            session.removeInput(input)
            return
        }
        let conn = AVCaptureConnection(inputPorts: [port], output: audioOut)
        if session.canAddConnection(conn) {
            session.addConnection(conn)
            micInput = input
        } else {
            session.removeInput(input)
        }
    }

    // MARK: - コマ

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOut {
            writer?.appendAudio(sampleBuffer)
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // 動かし直す前（形式を当て直す前）のコマは使わない（C2）
        let framePTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if framePTS.isValid, framePTS < acceptFrom { return }
        raw[output === frontOut ? .front : .wide] = LensControl.Raw(
            size: CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)), mirrored: connection.isVideoMirrored)
        let image = Self.upright(CIImage(cvPixelBuffer: pb), front: output === frontOut, mirrored: connection.isVideoMirrored)
        if output === frontOut {
            latestFront = image
            latestFrontTime = framePTS
            return
        }
        // 後ろのカメラのコマを時計にして合成する
        latestBack = image
        latestBackSeconds = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard let front = latestFront else {
            // 写真（F48）の大きいコマは、画面の大きさの写しを作ってから描く（カメラのバッファを描く順番待ちのあいだ持ち続けない。C5）
            presenter.present(image, detach: photoAspectNow)
            return
        }
        lock.lock()
        let (swap, corner, cube, strength) = (self.swap, self.corner, self.cube, self.strength)
        let (body, bodyStrength, liveLight, date) = (self.body, self.bodyStrength, self.light, self.date)
        let photoAspect = self.photoAspect
        lock.unlock()
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        // 年代の写り（F20）の時刻：録画は始めからの秒、プレビューはコマの時刻
        if writer != nil, eraStart == nil { eraStart = pts }
        let seconds = writer != nil ? (pts - (eraStart ?? pts)).seconds : pts.seconds
        let clock = EraClock(seconds: seconds.isFinite ? seconds : 0, frame: eraFrame, seed: eraSeed)
        eraFrame += 1
        if let photoAspect {
            // 写真（F48）：画面の大きさまで縮めてから合成する（1200 万画素のまま毎コマ合成すると重い）。保存は snapshotPhoto で元の大きさから作る
            let scale = min(1, presenter.fillScale(for: Self.photoBase(image.extent)))
            let fx = PhotoEffects(body: body, bodyStrength: bodyStrength, light: liveLight, cube: cube, strength: strength,
                                  dateText: date ? EraDate.text(for: Date()) : nil)
            let out = Self.photoComposite(back: image, front: front, swap: swap, corner: corner, aspect: photoAspect,
                                          scale: scale, effects: fx, clock: clock)
            // 1200 万画素のコマを描く順番待ちのあいだ持ち続けないよう、画面の大きさの写しを作ってから描く（C5）
            presenter.present(out.image, detach: true)
            return
        }
        // ガラケー風は同じコマを 2 回ずつ出して 15fps 相当に見せる
        let halfRate = body?.era?.halfRate == true
        if !halfRate { heldFrame = nil }
        var out: CIImage
        if halfRate, clock.frame % 2 == 1, let held = heldFrame {
            out = held
        } else {
            out = Self.compose(big: swap ? front : image, small: swap ? image : front, corner: corner)
            // 写り（F19）の本体 → LUT → 日付（F20）の順。このコマに当てられなかったら、当てる前のコマを出す
            if let body, let k = LookKernels.shared,
               let looked = LookRender.body(out, look: body, strength: bodyStrength, frame: LookRender.Frame(rect: out.extent),
                                            light: recording ? recordingLight : liveLight, era: .video(clock), k: k) {
                out = looked
            }
            if let cube { out = LUTApply.apply(cube, strength: strength, to: out) }
            // 縦向きの合成のコマをそのまま記録するので、コマの右下がそのまま見たときの右下
            if date, let stamped = EraDate.stamp(out, text: recordingDate ?? EraDate.text(for: Date()), frame: out.extent) {
                out = stamped
            }
            if halfRate { heldFrame = out }
        }
        latestComposite = out
        guard let writer else { return presenter.present(out) }
        // 録画中は、記録したコマをそのまま画面にも出す（同じ合成を 2 回しない。画面と記録が同じ画素になる。LUT の録画と同じ）。
        // GPU で当てる処理を始めるだけで、このキューは待たない（書くのは書き手の書き込みのキュー。P241〜）
        let submitted = writer.appendVideo(out, width: Int(out.extent.width), height: Int(out.extent.height), at: pts,
                                           context: presenter.context) { [presenter] written, _ in
            presenter.present(CIImage(cvPixelBuffer: written, options: [.colorSpace: LUTMovieWriter.colorSpace]), detach: true)
        }
        // 書き手の準備に使ったコマ・記録に入らなかったコマは、カメラのバッファをすぐ返せるように写しを作ってから描く（A6）
        if !submitted { presenter.present(out, detach: true) }
    }

    /// カメラの出力が、合成が遅れたコマを捨てたとき。後ろのカメラ（記録の時計）のコマなら、記録から抜けたコマとして数える（F37）
    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard output === backOut else { return }
        writer?.cameraDropped(sampleBuffer)
    }

    /// 写真（F48）で動いているか（lock の中で読む）
    private var photoAspectNow: Bool {
        lock.lock()
        defer { lock.unlock() }
        return photoAspect != nil
    }

    /// 縦向きのコマにそろえる。つながりで 90 度の回転を頼んでいても、横長のコマが届くことがある
    /// （ビルド 50 の実機で、前のカメラの小窓が横倒しになった）。そのときはここで回す。
    /// 後ろ・鏡にした前は時計回り（.right）、鏡にしていない前は反時計回り（.left）で縦になる
    /// （前のカメラは後ろと逆向きに付いているため。鏡にすると向きが入れ替わる）。回転では左右は変わらない
    static func upright(_ image: CIImage, front: Bool, mirrored: Bool) -> CIImage {
        guard image.extent.width > image.extent.height else { return image }
        let clockwise = !front || mirrored
        let turned = image.oriented(clockwise ? .right : .left)
        return turned.transformed(by: CGAffineTransform(translationX: -turned.extent.minX, y: -turned.extent.minY))
    }

    /// 大きい画面に小窓（角丸 16・白い枠 2pt の比率）を重ねる。大きい画面の大きさで返す。
    /// area を渡すと、小窓をその枠（写真の縦横比の枠。F48）の中に、枠の大きさに対する比率で置く
    static func compose(big: CIImage, small: CIImage, corner: PiPSpot, area: CGRect? = nil) -> CIImage {
        let ext = big.extent
        let box = area ?? ext
        let w = box.width, h = box.height
        // 画面の座標（左上が原点）から Core Image の座標（左下が原点）へ
        let r = corner.rect(width: w, height: h)
        let rect = CGRect(x: box.minX + r.minX, y: box.minY + h - r.maxY, width: r.width, height: r.height)
        let se = small.extent
        let scale = max(rect.width / se.width, rect.height / se.height)
        let tx = rect.midX - (se.midX * scale)
        let ty = rect.midY - (se.midY * scale)
        let placed = small.transformed(by: CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: tx, y: ty)))
            .cropped(to: rect)
        let radius = rect.width * 16 / 128
        let maskGen = CIFilter.roundedRectangleGenerator()
        maskGen.extent = rect
        maskGen.radius = Float(radius)
        maskGen.color = .white
        let blend = CIFilter.blendWithMask()
        blend.inputImage = placed
        blend.backgroundImage = big
        blend.maskImage = maskGen.outputImage
        var out = blend.outputImage ?? big
        let stroke = CIFilter.roundedRectangleStrokeGenerator()
        stroke.extent = rect
        stroke.radius = Float(radius)
        stroke.color = .white
        stroke.width = Float(rect.width * 2 / 128)
        if let s = stroke.outputImage { out = s.composited(over: out) }
        return out.cropped(to: ext)
    }

    // MARK: - 写真（F48）

    /// 写真の合成に当てる効果（写り・LUT・日付）。lock の中で読んだ値
    struct PhotoEffects {
        let body: BodyLook?
        let bodyStrength: Double
        let light: Bool
        let cube: LUTCube?
        let strength: Double
        let dateText: String?

        /// 写り（本体）だけを外したもの
        var withoutBody: PhotoEffects {
            PhotoEffects(body: nil, bodyStrength: 0, light: light, cube: cube, strength: strength, dateText: dateText)
        }

        /// 書き出す色。写り・LUT を当てないときは Display P3（カメラの色を sRGB に切り詰めない。C11）
        var colorSpace: CGColorSpace { body == nil && cube == nil ? FramePresenter.displayP3 : LUTApply.colorSpace }
    }

    /// 写真の合成。後ろのコマの中央 3:4 を土台に、縦横比の枠の内側に小窓を置き、写り（本体）→ LUT → 日付の順に当てる（ビデオの同時撮影と同じ順）。
    /// scale は土台に掛ける倍率（プレビューは画面の大きさ、保存は 1）。前を大きい画面にしたときは、前のコマを土台の大きさに広げる
    /// （保存の大きさを、どちらが大きい画面でも同じにするため）。image は土台の全体、area はその中の縦横比の枠
    static func photoComposite(back: CIImage, front: CIImage, swap: Bool, corner: PiPSpot, aspect: AspectRatio,
                               scale: CGFloat, effects fx: PhotoEffects, clock: EraClock) -> (image: CIImage, area: CGRect) {
        let baseRect = photoBase(back.extent)
        let base = back.cropped(to: baseRect)
            .transformed(by: CGAffineTransform(translationX: -baseRect.minX, y: -baseRect.minY)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale)))
        let ext = CGRect(x: 0, y: 0, width: baseRect.width * scale, height: baseRect.height * scale)
        let area = aspectArea(ext, aspect: aspect)
        let big = swap ? fill(front, to: ext) : base
        var out = compose(big: big, small: swap ? base : front, corner: corner, area: area)
        if let body = fx.body, let k = LookKernels.shared,
           let looked = LookRender.body(out, look: body, strength: fx.bodyStrength, frame: LookRender.Frame(rect: area),
                                        light: fx.light, era: .video(clock), k: k) {
            out = looked
        }
        if let cube = fx.cube { out = LUTApply.apply(cube, strength: fx.strength, to: out) }
        // 日付は保存する枠（縦横比の枠）の右下に入れる
        if let text = fx.dateText, let stamped = EraDate.stamp(out, text: text, frame: area) {
            out = stamped
        }
        return (out.cropped(to: ext), area)
    }

    /// 画像を rect の枠いっぱいに（はみ出す分は中央で切って）広げる
    private static func fill(_ image: CIImage, to rect: CGRect) -> CIImage {
        let e = image.extent
        guard e.width > 0, e.height > 0 else { return image }
        let s = max(rect.width / e.width, rect.height / e.height)
        let tx = rect.midX - e.midX * s
        let ty = rect.midY - e.midY * s
        return image.transformed(by: CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: tx, y: ty)))
            .cropped(to: rect)
    }

    /// シャッター：最後に届いた 2 つのコマを元の大きさで合成し、縦横比の枠で切り抜いて 1 枚の HEIF にする。
    /// カメラの写真の出力は使わない（コマから作るので、シャッターの音の決まりに関わらない）
    func snapshotPhoto(_ done: @escaping @MainActor (Data?) -> Void) {
        queue.async {
            self.lock.lock()
            let (swap, corner, aspect) = (self.swap, self.corner, self.photoAspect)
            // 保存する 1 枚には、熱いあいだも写りを軽くせずに当てる（軽くするのは、毎コマ描くプレビューだけ）
            let fx = PhotoEffects(body: self.body, bodyStrength: self.bodyStrength, light: false, cube: self.cube,
                                  strength: self.strength, dateText: self.date ? EraDate.text(for: Date()) : nil)
            self.lock.unlock()
            // 動かし直した（形式を当て直した）あとの 2 つのコマがそろっているときだけ撮る（C2）
            guard let back = self.latestBack, let front = self.latestFront, let aspect,
                  self.latestFrontTime.isValid, self.latestFrontTime >= self.acceptFrom else {
                Task { @MainActor in done(nil) }
                return
            }
            let seconds = self.latestBackSeconds.isFinite ? self.latestBackSeconds : 0
            let clock = EraClock(seconds: seconds, frame: self.eraFrame, seed: self.eraSeed)
            /// 合成して、縦横比の枠で切り抜いた画（ここではまだ描かない）
            func picture(_ fx: PhotoEffects) -> CIImage {
                let out = Self.photoComposite(back: back, front: front, swap: swap, corner: corner, aspect: aspect,
                                              scale: 1, effects: fx, clock: clock)
                let area = out.image.extent.intersection(out.area.integral)
                return out.image.cropped(to: area)
                    .transformed(by: CGAffineTransform(translationX: -area.minX, y: -area.minY))
            }
            let full = picture(fx)
            // 写り（自作の Metal のカーネル）を当てた画は CPU で描き直せないので、写りを外した画も用意しておく
            let plainFx = fx.body == nil ? nil : fx.withoutBody
            let plain = plainFx.map(picture)
            // HEIF に書くのは別のキューで（このキューで書くと、そのあいだのコマが落ちる。C1）
            let context = self.presenter.context
            self.encodeQueue.async {
                var data = OpaqueImage.heif(full, context: context, colorSpace: fx.colorSpace, orOnCPU: plain == nil)
                // 撮ってすぐにアプリを離れると、GPU で描けない。撮った写真は失わない（写りを外して保存する。1 つのカメラの写真と同じ）
                if data == nil, let plain, let plainFx {
                    data = OpaqueImage.heif(plain, context: context, colorSpace: plainFx.colorSpace, orOnCPU: true)
                    if data != nil { self.notice("写りを当てられなかったので、そのまま保存します") }
                }
                let result = data
                Task { @MainActor in done(result) }
            }
        }
    }

    // MARK: - 録画

    func startRecording(started: @escaping @MainActor () -> Void, finished: @escaping @MainActor (RecordingResult) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shizuka-\(UUID().uuidString).mov")
        sessionQueue.async {
            let withAudio = self.micInput != nil
            // 録画を始めたら色を固定する（F37。自動のときだけ）
            self.lockWhiteBalanceForRecording()
            self.queue.async {
                guard !self.recording else {
                    // もう録っている：黙って返すと画面の「準備中」が戻らないので、断ったことを返す（L10）
                    Task { @MainActor in finished(.failure("録画の準備ができていません")) }
                    return
                }
                self.recording = true
                let audio = withAudio ? self.audioOut.recommendedAudioSettingsForAssetWriter(writingTo: .mov) : nil
                self.lock.lock()
                let (hasLook, hasLUT, date, dropAction) = (self.body != nil, self.cube != nil, self.date, self.dropAction)
                self.recordingLight = self.light
                self.lock.unlock()
                // 年代の写り（F20）：動きの規則と日付を録画ごとに決める
                self.eraSeed = EraClock.newSeed()
                self.eraFrame = 0
                self.eraStart = nil
                self.heldFrame = nil
                self.recordingDate = date ? EraDate.text(for: Date()) : nil
                let effect = !hasLook ? (hasLUT ? "LUT" : "同時撮影") : hasLUT ? "写りと LUT" : "写り"
                // 縦向きのコマをそのまま記録する（回さない）
                self.writer = LUTMovieWriter(url: url, rotation: 0, audioSettings: audio, effect: effect, dropAction: dropAction, onDrop: {
                    self.notice(CaptureEngine.dropNote)
                }, onAudioChanged: {
                    self.notice(audioChangedNote)
                }, started: {
                    self.sessionQueue.async {
                        self.state.recording = true
                        self.publish()
                    }
                    Task { @MainActor in started() }
                }, finished: { result in
                    self.queue.async {
                        self.writer = nil
                        self.recording = false
                        self.eraStart = nil
                        self.recordingDate = nil
                    }
                    self.sessionQueue.async {
                        self.state.recording = false
                        self.releaseWhiteBalanceAfterRecording()
                        self.publish()
                    }
                    Task { @MainActor in finished(result) }
                })
                // 最初のコマが届かないまま（着信などで止まったとき）だと止めるボタンも押せないので、
                // 3 秒待っても始まらなければ閉じて知らせる
                let w = self.writer
                self.queue.asyncAfter(deadline: .now() + 3) {
                    guard let w, self.writer === w, !w.hasStarted else { return }
                    w.finish()
                }
            }
        }
    }

    func stopRecording() {
        queue.async { self.writer?.finish() }
    }

    func progress(_ done: @escaping @MainActor (Int64, Double) -> Void) {
        queue.async {
            let (size, seconds) = self.writer.map { ($0.fileSize, $0.seconds) } ?? (0, 0)
            Task { @MainActor in done(size, seconds) }
        }
    }

    /// 録画中の静止画：いま画面に出している合成のコマを HEIF にする（F16 の決定：合成した画面をそのまま撮る）。
    /// コマはこのキューで受け取り、HEIF に書くのは別のキューで（書くあいだのコマが記録から落ちないように。C1）
    func snapshot(_ done: @escaping @MainActor (Data?) -> Void) {
        queue.async {
            guard let img = self.latestComposite else {
                Task { @MainActor in done(nil) }
                return
            }
            self.lock.lock()
            let hasBody = self.body != nil
            let plain = !hasBody && self.cube == nil
            self.lock.unlock()
            // 写り・LUT を当てないときは Display P3 で書く（C11）
            let space = plain ? FramePresenter.displayP3 : LUTApply.colorSpace
            let context = self.presenter.context
            self.encodeQueue.async {
                let data = OpaqueImage.heif(img, context: context, colorSpace: space, orOnCPU: !hasBody)
                Task { @MainActor in done(data) }
            }
        }
    }
}

extension AVCaptureDevice {
    /// 1 コマの長さを固定する（lockForConfiguration の中で呼ぶ）。いまの範囲の外へ動かすと例外になるので、
    /// 遅くするとき（いまの最長より長い）は最長から、速くするときは最短から当てる（C1）
    func setFixedFrameDuration(_ d: CMTime) {
        if CMTimeCompare(d, activeVideoMaxFrameDuration) > 0 {
            activeVideoMaxFrameDuration = d
            activeVideoMinFrameDuration = d
        } else {
            activeVideoMinFrameDuration = d
            activeVideoMaxFrameDuration = d
        }
    }
}
