import AVFoundation
import CoreImage
import UIKit

/// 4 枚同時（F68）：後ろの超広角・広角・望遠と前のカメラを同時に動かし、1 回のシャッターでカメラごとに 1 枚ずつ保存する。
/// AVCaptureMultiCamSession の 4 つのビデオのデータ出力のコマから写真を作る（写真の出力は使わない。F48 と同じ考え方）ので、
/// シャッターの音の決まり（docs/03 §2.2 の 1108 の消し方）に頼らない。無音かどうかは実機で未確認（docs/03 の P181）。
/// 機種が「同時に使えるカメラの組み合わせ」（supportedMultiCamDeviceSets）に 4 つを入れていて、
/// 4 つの負荷（hardwareCost）が 1 以下に収まるときだけ使う。Experimental.enabled のときだけ出す。
/// https://developer.apple.com/documentation/avfoundation/avcapturedevice/discoverysession/supportedmulticamdevicesets
/// https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/hardwarecost
final class QuadCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 受け取るカメラ。並びはプレビューの 2×2 の並び（左上・右上・左下・右下）と同じ
    enum Lens: Int, CaseIterable {
        case ultraWide, wide, tele, front

        var name: String {
            switch self {
            case .ultraWide: return "超広角"
            case .wide: return "広角"
            case .tele: return "望遠"
            case .front: return "前"
            }
        }

        /// 後ろのレンズの、1 本のカメラとしての種類（前は広角）
        var deviceType: AVCaptureDevice.DeviceType {
            switch self {
            case .ultraWide: return .builtInUltraWideCamera
            case .wide, .front: return .builtInWideAngleCamera
            case .tele: return .builtInTelephotoCamera
            }
        }

        var position: AVCaptureDevice.Position { self == .front ? .front : .back }
    }

    /// 4 つのカメラのつなぎ方
    enum Plan: @unchecked Sendable {
        /// 1 本ずつのカメラを 4 つ（組み合わせに超広角・広角・望遠・前が別々に入っている機種）
        case separate(ultraWide: AVCaptureDevice, wide: AVCaptureDevice, tele: AVCaptureDevice, front: AVCaptureDevice)
        /// 3 眼のまとめたカメラ（中の 3 本のつなぎ口から別々に受け取る）と前
        /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/ports(for:sourcedevicetype:sourcedeviceposition:)
        case triple(AVCaptureDevice, front: AVCaptureDevice)

        var name: String {
            switch self {
            case .separate: return "1 本ずつのカメラ 4 つ"
            case .triple: return "3 眼のまとめたカメラ＋前"
            }
        }

        /// 形式を当てるカメラ（まとめたカメラは 1 つの形式を中の 3 本で使う）
        var devices: [AVCaptureDevice] {
            switch self {
            case let .separate(u, w, t, f): return [u, w, t, f]
            case let .triple(t, f): return [t, f]
            }
        }

        /// そのレンズのコマを出すカメラ（入力を作るカメラ）
        func device(for lens: Lens) -> AVCaptureDevice {
            switch self {
            case let .separate(u, w, t, f):
                switch lens {
                case .ultraWide: return u
                case .wide: return w
                case .tele: return t
                case .front: return f
                }
            case let .triple(t, f):
                return lens == .front ? f : t
            }
        }
    }

    /// 組み合わせを調べるカメラの種類（試験の画面に出す一覧にも使う）
    private static let discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera,
                      .builtInDualCamera, .builtInDualWideCamera, .builtInTripleCamera, .builtInTrueDepthCamera],
        mediaType: .video, position: .unspecified)

    /// この機種で同時に使えるカメラの組み合わせ
    static var deviceSets: [Set<AVCaptureDevice>] {
        AVCaptureMultiCamSession.isMultiCamSupported ? discovery.supportedMultiCamDeviceSets : []
    }

    /// 4 つを同時に使える組み合わせ。1 本ずつのカメラの組を先に探し、なければ 3 眼のまとめたカメラ＋前の組
    static func findPlan() -> Plan? {
        let sets = deviceSets
        func pick(_ s: Set<AVCaptureDevice>, _ t: AVCaptureDevice.DeviceType, _ p: AVCaptureDevice.Position) -> AVCaptureDevice? {
            s.first { $0.deviceType == t && $0.position == p }
        }
        for s in sets {
            if let u = pick(s, .builtInUltraWideCamera, .back), let w = pick(s, .builtInWideAngleCamera, .back),
               let t = pick(s, .builtInTelephotoCamera, .back), let f = pick(s, .builtInWideAngleCamera, .front) {
                return .separate(ultraWide: u, wide: w, tele: t, front: f)
            }
        }
        for s in sets {
            if let t = pick(s, .builtInTripleCamera, .back), let f = pick(s, .builtInWideAngleCamera, .front) {
                return .triple(t, front: f)
            }
        }
        return nil
    }

    /// 起動してから最初に調べた組み合わせ（機種で決まるので 1 回だけ調べる）
    static let plan: Plan? = findPlan()

    private static let unfitLock = NSLock()
    nonisolated(unsafe) private static var unfitFound = false

    /// 組み合わせはあるのに、どの形式でも負荷が 1 を超えた（このあとアプリを閉じるまで「4 枚」を出さない）
    static var unfit: Bool {
        unfitLock.lock()
        defer { unfitLock.unlock() }
        return unfitFound
    }

    private static func markUnfit() {
        unfitLock.lock()
        unfitFound = true
        unfitLock.unlock()
    }

    /// 「4 枚」を出すか（組み合わせがあり、負荷で断られていない）
    static var isSupported: Bool { plan != nil && !unfit }

    /// 受け取るコマの画素数の上限（大きい順）。4 つのカメラを同時に動かすので、1 本のときより小さい形式から始める
    /// （1920×1440 ≒ 276 万画素、1440×1080、1280×960 / 1280×720、640×480）。負荷が 1 以下に収まった最初の段を使う
    static let pixelCaps = [2_800_000, 1_600_000, 1_300_000, 350_000]
    /// フレームレート（同じ大きさで 30 が収まらなければ 15 を試す。写真なので、低くても保存の画質は変わらない）
    static let rates: [Int32] = [30, 15]

    let session = AVCaptureMultiCamSession()
    let presenter = FramePresenter()
    /// 状態が変わったとき（メインスレッド）
    var onState: (@MainActor (CameraState) -> Void)?

    private let sessionQueue = DispatchQueue(label: "shizuka.quad.session")
    private let queue = DispatchQueue(label: "shizuka.quad.frames", qos: .userInitiated)
    /// Lens の順の出力
    private let outputs: [AVCaptureVideoDataOutput] = Lens.allCases.map { _ in AVCaptureVideoDataOutput() }
    private var configured = false
    private var state = CameraState()
    private var wantsRunning = false
    private var sessionObservers: [NSObjectProtocol] = []
    private var pressureObservation: NSKeyValueObservation?
    private var frontConnection: AVCaptureConnection?
    private var mirrorFront = true
    /// いま当てている形式と負荷（試験の画面と、docs に書く値のため。sessionQueue の上で触る）
    private(set) var fitLines: [String] = []

    /// 最後に届いたコマ（Lens の順。queue の上で触る）
    private var latest: [CIImage?] = Array(repeating: nil, count: Lens.allCases.count)

    override init() {
        super.init()
        for o in outputs {
            o.alwaysDiscardsLateVideoFrames = true
            // 4:2:0 で受け取る（BGRA の半分ほどのメモリの行き来。F48 の写真と同じ）
            o.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            // 形式の大きさのまま受け取る（画面の大きさに縮めて届かないように。F48 と同じ）
            o.automaticallyConfiguresOutputBufferDimensions = false
            o.deliversPreviewSizedOutputBuffers = false
            o.setSampleBufferDelegate(self, queue: queue)
        }
        state.mode = .photo
        state.dual = true
        state.quad = true
        state.zoomPresets = []
        observeSession()
    }

    /// 中断・実行時のエラーを受けて、止まったことと理由を画面に伝え、必要なら動かし直す（DualCamera と同じ）
    private func observeSession() {
        let center = NotificationCenter.default
        sessionObservers.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let reset = (note.userInfo?[AVCaptureSessionErrorKey] as? AVError)?.code == .mediaServicesWereReset
            self.sessionQueue.async {
                if reset, self.wantsRunning, !self.session.isRunning { self.session.startRunning() }
                self.state.running = self.session.isRunning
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
                if self.wantsRunning, !self.session.isRunning { self.session.startRunning() }
                self.state.running = self.session.isRunning
                self.state.interruption = nil
                self.publish()
            }
        })
    }

    /// 状態を画面へ送る。メインキューに順に積む（DualCamera と同じ。B15）
    private func publish() {
        let s = state
        let cb = onState
        DispatchQueue.main.async {
            MainActor.assumeIsolated { cb?(s) }
        }
    }

    // MARK: - 開始・停止

    /// 動かす。mirrorFront は前のカメラを鏡のまま保存するか（F37）。失敗したら理由の文を返す（メインスレッド）。
    /// ほかのセッション（ふつうのカメラ・前後同時）が同じカメラの形式を変えていることがあるので、動かすたびに形式を当て直す
    func start(mirrorFront: Bool, failed: @escaping @MainActor (String) -> Void) {
        sessionQueue.async {
            self.wantsRunning = true
            self.mirrorFront = mirrorFront
            if let why = self.prepare() {
                self.wantsRunning = false
                Task { @MainActor in failed(why) }
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
            self.state.running = self.session.isRunning
            self.publish()
            if !self.session.isRunning {
                self.wantsRunning = false
                Task { @MainActor in failed("4 つのカメラを同時に動かせませんでした") }
            }
        }
    }

    /// 止める。止まったら then を呼ぶ（メインスレッド）
    func stop(then: (@MainActor () -> Void)? = nil) {
        sessionQueue.async {
            self.wantsRunning = false
            if self.session.isRunning { self.session.stopRunning() }
            self.state.running = false
            self.publish()
            self.queue.async {
                // 保存しないコマを持ち続けない（カメラのバッファーを返す）
                self.latest = Array(repeating: nil, count: Lens.allCases.count)
            }
            if let then { Task { @MainActor in then() } }
        }
    }

    /// 試験の画面（プロの試験）から：つないで形式を当て、負荷を読む（動かさない）。結果の行を返す（メインスレッド）
    func probe(_ done: @escaping @MainActor ([String]) -> Void) {
        sessionQueue.async {
            var lines: [String] = []
            if let why = self.prepare() { lines.append("つなげませんでした：\(why)") }
            lines += self.fitLines
            let result = lines
            Task { @MainActor in done(result) }
        }
    }

    /// つないでいなければつなぎ、形式を当てる（sessionQueue の上で）。できなければ理由
    private func prepare() -> String? {
        guard let plan = Self.plan else { return "この機種では 4 つのカメラを同時に使えません" }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if !configured {
            if let why = connect(plan) { return why }
            configured = true
        }
        applyMirror()
        guard let chosen = fit(plan) else {
            Self.markUnfit()
            return "この機種では、4 つのカメラを同時に動かすと負荷が上限を超えます"
        }
        // 縦向きで受け取るので、形式の幅と高さを入れ替えた大きさの中央 3:4 が保存の大きさ（広角のカメラの値）
        let dim = chosen.dimensions[Lens.wide.rawValue]
        let size = DualCamera.photoBase(CGRect(x: 0, y: 0, width: Int(dim.height), height: Int(dim.width))).size
        state.photoWidth = Int32(size.width)
        state.photoHeight = Int32(size.height)
        return nil
    }

    /// 4 つのカメラの入力と出力をつなぐ（sessionQueue の上で、構成の変更のあいだに呼ぶ）。途中で失敗したら足したものを外す
    private func connect(_ plan: Plan) -> String? {
        var addedInputs: [AVCaptureInput] = []
        var addedOutputs: [AVCaptureOutput] = []
        var addedConnections: [AVCaptureConnection] = []
        func fail(_ why: String) -> String {
            for c in addedConnections { session.removeConnection(c) }
            for o in addedOutputs { session.removeOutput(o) }
            for i in addedInputs { session.removeInput(i) }
            frontConnection = nil
            pressureObservation = nil
            return why
        }
        var inputs: [ObjectIdentifier: AVCaptureDeviceInput] = [:]
        for dev in plan.devices {
            guard let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
                return fail("\(dev.localizedName) をつなげませんでした")
            }
            session.addInputWithNoConnections(input)
            addedInputs.append(input)
            inputs[ObjectIdentifier(dev)] = input
        }
        for lens in Lens.allCases {
            let out = outputs[lens.rawValue]
            guard let input = inputs[ObjectIdentifier(plan.device(for: lens))], session.canAddOutput(out) else {
                return fail("\(lens.name)のカメラをつなげませんでした")
            }
            session.addOutputWithNoConnections(out)
            addedOutputs.append(out)
            // まとめたカメラでは、中のレンズごとのつなぎ口（ポート）を選ぶ。1 本のカメラでは、そのカメラのつなぎ口
            guard let port = input.ports(for: .video, sourceDeviceType: lens.deviceType, sourceDevicePosition: lens.position).first else {
                return fail("\(lens.name)のカメラのつなぎ口が見つかりません")
            }
            let conn = AVCaptureConnection(inputPorts: [port], output: out)
            guard session.canAddConnection(conn) else { return fail("\(lens.name)のカメラをつなげませんでした") }
            session.addConnection(conn)
            addedConnections.append(conn)
            // 縦向きで受け取る
            if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            if conn.isVideoMirroringSupported { conn.automaticallyAdjustsVideoMirroring = false }
            if lens == .front { frontConnection = conn }
        }
        observePressure(plan.device(for: .wide))
        return nil
    }

    /// 前のカメラの左右（F37「鏡のまま保存」）を当てる（構成の変更のあいだに呼ぶ）
    private func applyMirror() {
        if let c = frontConnection, c.isVideoMirroringSupported, c.isVideoMirrored != mirrorFront {
            c.isVideoMirrored = mirrorFront
        }
    }

    /// 端末の熱の状態を見る。熱いあいだは画面の注意を出す（state.hot）
    private func observePressure(_ device: AVCaptureDevice) {
        pressureObservation = device.observe(\.systemPressureState, options: [.initial, .new]) { [weak self] d, _ in
            let level = d.systemPressureState.level
            let hot = level == .serious || level == .critical || level == .shutdown
            guard let self else { return }
            self.sessionQueue.async {
                guard self.state.hot != hot else { return }
                self.state.hot = hot
                self.publish()
            }
        }
    }

    /// 当てた形式
    private struct Fit {
        /// Lens の順の、受け取るコマの大きさ（横長のまま）
        let dimensions: [CMVideoDimensions]
    }

    /// 形式を段ごとに当て、hardwareCost が 1 以下に収まる最初の段で止める（sessionQueue の上で、構成の変更のあいだに呼ぶ）。
    /// systemPressureCost も 1 以下になる段を探し、無ければ hardwareCost だけ収まった最初の段に戻す。どの段でも収まらなければ nil
    /// https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/systempressurecost
    private func fit(_ plan: Plan) -> Fit? {
        var lines: [String] = []
        defer { fitLines = lines }
        lines.append("つなぎ方：\(plan.name)")
        var fallback: (cap: Int, fps: Int32)?
        for cap in Self.pixelCaps {
            for fps in Self.rates {
                guard apply(plan, cap: cap, fps: fps) else {
                    lines.append("上限 \(cap / 10_000) 万画素・\(fps)fps：使える形式がありません")
                    continue
                }
                let hw = session.hardwareCost
                let sp = session.systemPressureCost
                lines.append(String(format: "上限 %d 万画素・%dfps：hardwareCost %.3f、systemPressureCost %.3f", cap / 10_000, fps, hw, sp))
                guard hw <= 1 else { continue }
                if sp <= 1 {
                    let result = currentFit(plan)
                    lines.append("使う形式：" + fitText(result, fps: fps))
                    return result
                }
                if fallback == nil { fallback = (cap, fps) }
            }
        }
        if let fallback, apply(plan, cap: fallback.cap, fps: fallback.fps) {
            let result = currentFit(plan)
            lines.append("使う形式（systemPressureCost は 1 を超える。長く動かすと止まることがある）：" + fitText(result, fps: fallback.fps))
            return result
        }
        lines.append("どの形式でも hardwareCost が 1 を超えました")
        return nil
    }

    private func currentFit(_ plan: Plan) -> Fit {
        Fit(dimensions: Lens.allCases.map { CMVideoFormatDescriptionGetDimensions(plan.device(for: $0).activeFormat.formatDescription) })
    }

    private func fitText(_ result: Fit, fps: Int32) -> String {
        Lens.allCases.map { "\($0.name) \(result.dimensions[$0.rawValue].width)×\(result.dimensions[$0.rawValue].height)" }
            .joined(separator: "、") + "、\(fps)fps"
    }

    /// その段の形式をカメラごとに当てる。どれかのカメラに当てられる形式が無ければ false
    private func apply(_ plan: Plan, cap: Int, fps: Int32) -> Bool {
        var chosen: [(AVCaptureDevice, AVCaptureDevice.Format)] = []
        for dev in plan.devices {
            guard let f = Self.format(dev, cap: cap, fps: fps) else { return false }
            chosen.append((dev, f))
        }
        for (dev, f) in chosen {
            do {
                try dev.lockForConfiguration()
                dev.activeFormat = f
                // 単独のカメラで付けたフレームレートの自動（F59）が残っていると、間隔を当てるときに例外になるので外す
                if dev.isAutoVideoFrameRateEnabled { dev.isAutoVideoFrameRateEnabled = false }
                let d = CMTime(value: 1, timescale: CMTimeScale(fps))
                dev.activeVideoMinFrameDuration = d
                dev.activeVideoMaxFrameDuration = d
                dev.unlockForConfiguration()
            } catch {
                return false
            }
        }
        return true
    }

    /// 同時撮影に使えて、fps を出せる 8bit の 4:2:0 の形式のうち、受け取るコマが cap 画素までのもの。
    /// 4:3 を優先し、次に大きい順、同じ大きさならビニングした形式（負荷が軽い）
    private static func format(_ d: AVCaptureDevice, cap: Int, fps: Int32) -> AVCaptureDevice.Format? {
        let ok = d.formats.filter { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let t = CMFormatDescriptionGetMediaSubType(f.formatDescription)
            return f.isMultiCamSupported
                && (t == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || t == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                && Int(dim.width) * Int(dim.height) <= cap
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Float64(fps) && Float64(fps) <= $0.maxFrameRate }
        }
        func key(_ f: AVCaptureDevice.Format) -> (Int, Int, Int) {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let fourThree = Int(dim.width) * 3 == Int(dim.height) * 4 ? 1 : 0
            return (fourThree, Int(dim.width) * Int(dim.height), f.isVideoBinned ? 1 : 0)
        }
        return ok.max { key($0) < key($1) }
    }

    // MARK: - コマ

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let i = outputs.firstIndex(where: { $0 === output }), let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        latest[i] = DualCamera.upright(CIImage(cvPixelBuffer: pb), front: i == Lens.front.rawValue, mirrored: connection.isVideoMirrored)
        // 広角のコマを時計にして、2×2 のプレビューを作る
        guard i == Lens.wide.rawValue else { return }
        let size = presenter.layerSize
        guard size.width > 0, size.height > 0 else { return }
        presenter.present(Self.grid(latest, size: size))
    }

    /// 2×2 のプレビュー（左上 超広角・右上 広角・左下 望遠・右下 前）。画面と同じ縦横の大きさで作り、
    /// それぞれ保存する範囲（中央 3:4）を区画の中に収めて置く（切らずに、保存されるのと同じ範囲を見せる）
    static func grid(_ images: [CIImage?], size: CGSize) -> CIImage {
        let gap: CGFloat = 2
        let cw = (size.width - gap) / 2
        let ch = (size.height - gap) / 2
        var out = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        for lens in Lens.allCases {
            guard let image = images[lens.rawValue] else { continue }
            let col = CGFloat(lens.rawValue % 2)
            // Core Image は左下が原点なので、上の段（0・1）を上に置く
            let row = CGFloat(lens.rawValue < 2 ? 1 : 0)
            let cell = CGRect(x: col * (cw + gap), y: row * (ch + gap), width: cw, height: ch)
            let base = DualCamera.photoBase(image.extent)
            let s = min(cell.width / base.width, cell.height / base.height)
            let tx = cell.midX - base.midX * s
            let ty = cell.midY - base.midY * s
            let placed = image.cropped(to: base)
                .transformed(by: CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: tx, y: ty)))
            out = placed.composited(over: out)
        }
        return out
    }

    // MARK: - 写真

    /// 1 枚分の結果
    struct Shot {
        let lens: Lens
        let data: Data
    }

    /// シャッター：最後に届いた 4 つのコマを、それぞれ中央 3:4 で切り抜いて HEIF にする（縦横比・写り・LUT は保存の前の仕上げで当てる）。
    /// カメラの写真の出力は使わない。コマが届いていないカメラの分は返さない
    func snapshot(_ done: @escaping @MainActor ([Shot]) -> Void) {
        queue.async {
            var shots: [Shot] = []
            for lens in Lens.allCases {
                guard let image = self.latest[lens.rawValue] else { continue }
                let base = DualCamera.photoBase(image.extent).integral.intersection(image.extent)
                let cropped = image.cropped(to: base)
                    .transformed(by: CGAffineTransform(translationX: -base.minX, y: -base.minY))
                if let data = self.presenter.context.heifRepresentation(of: cropped, format: .RGBA8, colorSpace: LUTApply.colorSpace) {
                    shots.append(Shot(lens: lens, data: data))
                }
            }
            let result = shots
            Task { @MainActor in done(result) }
        }
    }

    // MARK: - 試験の画面（プロの試験）に出す一覧

    /// カメラの名前（種類と位置。種類の正式な名前も添える）
    static func describe(_ d: AVCaptureDevice) -> String {
        let type: String
        switch d.deviceType {
        case .builtInUltraWideCamera: type = "超広角"
        case .builtInWideAngleCamera: type = "広角"
        case .builtInTelephotoCamera: type = "望遠"
        case .builtInDualCamera: type = "2 眼（広角＋望遠）"
        case .builtInDualWideCamera: type = "2 眼（広角＋超広角）"
        case .builtInTripleCamera: type = "3 眼"
        case .builtInTrueDepthCamera: type = "TrueDepth"
        default: type = "その他"
        }
        let position: String
        switch d.position {
        case .back: position = "後ろ"
        case .front: position = "前"
        default: position = "位置なし"
        }
        return "\(position)の\(type)（\(d.deviceType.rawValue)）"
    }

    /// 同時に使えるカメラの組み合わせと、4 枚に使える組があるかの行
    static func setLines() -> [String] {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            return ["この機種はカメラの同時使用（AVCaptureMultiCamSession）に対応していません"]
        }
        let sets = deviceSets
        var lines = ["同時に使えるカメラの組み合わせ（supportedMultiCamDeviceSets）：\(sets.count) 組"]
        for (n, s) in sets.enumerated() {
            let names = s.map { describe($0) }.sorted()
            lines.append("\(n + 1). " + names.joined(separator: "、"))
        }
        if let plan = findPlan() {
            lines.append("4 枚（後ろの超広角・広角・望遠＋前）の組：あり（\(plan.name)）")
        } else {
            lines.append("4 枚（後ろの超広角・広角・望遠＋前）の組：なし")
        }
        return lines
    }
}
