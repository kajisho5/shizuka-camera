import AVFoundation
import ImageIO
import QuartzCore
import UIKit

// プロの試験（docs/06 §10 の P1〜P5、§13 の 1）。確認用ビルドのためのもので、提出の前に消す（docs/05 §9）。
// 本体の CaptureEngine は構成が多く、手動の露出や優先度「速度」を混ぜると本体の撮影まで変わるため、
// 試験は専用の小さなセッションで行う。試験のあいだ本体のカメラは止めておく（CameraModel.beginProTest）。

/// 試すレンズ（背面のレンズ 1 本のカメラ）。比べるために本体と同じまとめたカメラも選べる
enum ProLens: String, CaseIterable, Identifiable {
    case ultra, wide, tele, combined

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ultra: return "超広角"
        case .wide: return "広角"
        case .tele: return "望遠"
        case .combined: return "まとめた"
        }
    }

    func device() -> AVCaptureDevice? {
        switch self {
        case .ultra: return AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
        case .wide: return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        case .tele: return AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back)
        case .combined: return Self.combinedBack()
        }
    }

    /// 本体と同じまとめたカメラ（CaptureEngine.virtualBack と同じ順。レンズ 1 本しかない機種では無い）
    static func combinedBack() -> AVCaptureDevice? {
        for t in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera] {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) { return d }
        }
        return nil
    }

    /// レンズ 1 本のカメラ
    static let singles: [ProLens] = [.ultra, .wide, .tele]

    /// この機種にあるもの
    static var available: [ProLens] { allCases.filter { $0.device() != nil } }
}

/// 試す形式
enum ProShot: String, CaseIterable, Identifiable {
    case heif12, heif24, heif48, proRAW12, proRAW48, bayerRAW

    var id: String { rawValue }

    var name: String {
        switch self {
        case .heif12: return "HEIF 12MP"
        case .heif24: return "HEIF 24MP"
        case .heif48: return "HEIF 48MP"
        case .proRAW12: return "ProRAW 12MP"
        case .proRAW48: return "ProRAW 48MP"
        case .bayerRAW: return "Bayer RAW"
        }
    }

    /// docs/06 §10 の番号
    var test: String {
        switch self {
        case .heif12, .heif24, .heif48: return "P1"
        case .proRAW12, .proRAW48: return "P2"
        case .bayerRAW: return "P3"
        }
    }

    var isProRAW: Bool { self == .proRAW12 || self == .proRAW48 }

    /// 寸法を決めて撮る形式の寸法（12MP は機種の標準の大きさなので nil）
    var fixedDimensions: CMVideoDimensions? {
        switch self {
        case .heif24: return PhotoResolution.mp24.dimensions
        case .heif48, .proRAW48: return PhotoResolution.mp48.dimensions
        case .heif12, .proRAW12, .bayerRAW: return nil
        }
    }
}

/// 試験のセッションの状態（メインスレッドに渡す）
struct ProTestState {
    var running = false
    var lens: ProLens?
    var shot: ProShot = .heif12
    /// 今の組み合わせで撮れない理由（撮れるなら nil）
    var problem: String?
    /// 写真の出力に指定した寸法
    var photoWidth: Int32 = 0
    var photoHeight: Int32 = 0
    /// 目盛りに出すシャッター速度（秒）と ISO（今のレンズとフォーマットで選べるもの）
    var shutterStops: [Double] = []
    var isoStops: [Float] = []
    /// 手動の露出を設定できなかった理由
    var exposureProblem: String?
    /// カメラが実際に使っている値
    var actualISO: Float = 0
    var actualDuration: Double = 0
    /// P5：今のレンズとフォーマットの範囲
    var ranges: [String] = []
    /// 組み替え中・測定中
    var busy = false
}

/// 1 回の撮影の結果（保存の前）
struct ProCaptured {
    let data: Data
    let isRAW: Bool
    let isProxy: Bool
    /// 撮影の設定から分かる寸法の説明（「写真 8064×6048」など）
    let resolved: String
    /// 画像のファイルから読んだ寸法（読めなければ nil）
    let fileWidth: Int?
    let fileHeight: Int?
    /// 撮ったときにカメラが使っていた値
    let iso: Float
    let duration: Double
    /// 指定した寸法
    let requested: CMVideoDimensions
    /// 後から仕上げる方式の仮の画像の寸法（仮の画像でなければ 0×0）
    let proxyDimensions: CMVideoDimensions
    let photoDimensions: CMVideoDimensions
    let rawDimensions: CMVideoDimensions
}

enum ProCaptureResult {
    case success(ProCaptured)
    case failure(String)
}

/// 試験の専用のセッション。キューの上でだけセッションとカメラを触る。
final class ProTestSession: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "shizuka.protest.session")
    private let output = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var processors: [Int64: ProTestProcessor] = [:]
    private var state = ProTestState()
    /// 手動の露出にするか・使いたい値（目盛りの値。レンズに合わせて近い値にする）
    private var manual = true
    private var wantDuration: Double = 1.0 / 60
    private var wantISO: Float = 100

    /// 状態が変わったとき（メインスレッドで呼ぶ）
    var onState: (@MainActor (ProTestState) -> Void)?

    // MARK: - 開始・停止

    func start(lens: ProLens, shot: ProShot) {
        queue.async {
            self.state.lens = lens
            self.state.shot = shot
            self.state.problem = self.configure(lens, shot)
            if !self.session.isRunning { self.session.startRunning() }
            self.state.running = self.session.isRunning
            if !self.state.running && self.state.problem == nil {
                self.state.problem = "カメラを動かせませんでした"
            }
            self.applyExposure()
            self.publish()
        }
    }

    func stop(then: (@MainActor () -> Void)? = nil) {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.state.running = false
            self.publish()
            if let then { Task { @MainActor in then() } }
        }
    }

    func select(lens: ProLens, shot: ProShot) {
        queue.async {
            self.state.busy = true
            self.publish()
            self.state.lens = lens
            self.state.shot = shot
            self.state.problem = self.configure(lens, shot)
            self.applyExposure()
            self.state.busy = false
            self.publish()
        }
    }

    func setExposure(manual: Bool, duration: Double, iso: Float) {
        queue.async {
            self.manual = manual
            self.wantDuration = duration
            self.wantISO = iso
            self.applyExposure()
            self.publish()
        }
    }

    // MARK: - 組み立て

    /// 写真で指定の寸法を出せるフォーマット（本体の CaptureEngine と同じ選び方）
    private static func format(of d: AVCaptureDevice, photo dims: CMVideoDimensions) -> AVCaptureDevice.Format? {
        d.formats.last { f in
            f.supportedMaxPhotoDimensions.contains { $0.width == dims.width && $0.height == dims.height }
        }
    }

    /// 機種の標準の大きさ：本体と同じく 4032×3024、無ければ 12.2MP 以下でいちばん大きいもの
    private static func standardDimensions(_ f: AVCaptureDevice.Format) -> CMVideoDimensions? {
        let dims = f.supportedMaxPhotoDimensions
        return dims.first { $0.width == 4032 && $0.height == 3024 }
            ?? dims.filter { Int($0.width) * Int($0.height) <= 4032 * 3024 }.max { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
    }

    /// 入力をそのカメラにする（キューの上で、beginConfiguration のあいだに呼ぶ）。できなければ理由
    private func attach(_ dev: AVCaptureDevice, name: String) -> String? {
        if input?.device == dev { return nil }
        if let old = input {
            session.removeInput(old)
            input = nil
        }
        let newInput: AVCaptureDeviceInput
        do {
            newInput = try AVCaptureDeviceInput(device: dev)
        } catch {
            return "\(name)のカメラを使えませんでした（\(error.localizedDescription)）"
        }
        guard session.canAddInput(newInput) else { return "\(name)のカメラをセッションにつなげませんでした" }
        session.addInput(newInput)
        input = newInput
        return nil
    }

    /// レンズと形式に合わせて組み直す。撮れない組み合わせなら理由を返す
    private func configure(_ lens: ProLens, _ shot: ProShot) -> String? {
        state.photoWidth = 0
        state.photoHeight = 0
        state.ranges = []
        guard let dev = lens.device() else { return "この機種には\(lens.name)のカメラがありません" }
        session.beginConfiguration()
        if let why = attach(dev, name: lens.name) {
            session.commitConfiguration()
            return why
        }
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                return "写真の出力をつなげませんでした"
            }
            session.addOutput(output)
        }
        // 前の形式の設定を外す
        if output.isAppleProRAWEnabled { output.isAppleProRAWEnabled = false }
        if output.isAutoDeferredPhotoDeliveryEnabled { output.isAutoDeferredPhotoDeliveryEnabled = false }
        if let dims = shot.fixedDimensions {
            guard let fmt = Self.format(of: dev, photo: dims) else {
                session.commitConfiguration()
                state.ranges = Self.ranges(dev)
                return "\(lens.name)には \(dims.width)×\(dims.height) を出せるフォーマットがありません"
            }
            do {
                try dev.lockForConfiguration()
                dev.activeFormat = fmt
                dev.unlockForConfiguration()
            } catch {
                session.commitConfiguration()
                return "フォーマットを変えられませんでした（\(error.localizedDescription)）"
            }
        } else {
            guard session.canSetSessionPreset(.photo) else {
                session.commitConfiguration()
                return "写真の標準の設定（プリセット）を使えませんでした"
            }
            session.sessionPreset = .photo
        }
        // 本体と同じ（撮るときに 1 枚ごと「速度」を指定する。速度は一番低い段階なので、ここより上なら指定できる）
        output.maxPhotoQualityPrioritization = .quality
        session.commitConfiguration()

        state.ranges = Self.ranges(dev)
        guard let want = shot.fixedDimensions ?? Self.standardDimensions(dev.activeFormat) else {
            return "このフォーマットには 12MP 以下の写真の寸法がありません"
        }
        guard dev.activeFormat.supportedMaxPhotoDimensions.contains(where: { $0.width == want.width && $0.height == want.height }) else {
            return "このフォーマットでは \(want.width)×\(want.height) を指定できません"
        }
        output.maxPhotoDimensions = want
        state.photoWidth = output.maxPhotoDimensions.width
        state.photoHeight = output.maxPhotoDimensions.height

        if shot.isProRAW {
            guard output.isAppleProRAWSupported else {
                return "\(lens.name)のこの寸法では ProRAW を使えません（isAppleProRAWSupported が false）"
            }
            output.isAppleProRAWEnabled = true
            guard output.availableRawPhotoPixelFormatTypes.contains(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) else {
                return "ProRAW を有効にしましたが、ProRAW の形式が出てきませんでした"
            }
        }
        if shot == .bayerRAW {
            guard output.availableRawPhotoPixelFormatTypes.contains(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }) else {
                return "\(lens.name)には Bayer RAWの形式がありません"
            }
        }
        if shot == .heif24 {
            // 24MP は後から仕上げる方式にしないと 24MP で返らない（docs/03 §2.2.2 の注）
            guard output.isAutoDeferredPhotoDeliverySupported else {
                return "\(lens.name)のこのフォーマットは、後から仕上げる方式（24MP に要る）に対応していません"
            }
            output.isAutoDeferredPhotoDeliveryEnabled = true
        }
        if !output.availablePhotoCodecTypes.contains(.hevc) && !shot.isProRAW && shot != .bayerRAW {
            return "HEIF（HEVC）で保存できません"
        }
        return nil
    }

    // MARK: - 露出（P1・P2）

    private static let shutterTable: [Double] = [
        1.0 / 16000, 1.0 / 8000, 1.0 / 4000, 1.0 / 2000, 1.0 / 1000, 1.0 / 500, 1.0 / 250, 1.0 / 125,
        1.0 / 60, 1.0 / 30, 1.0 / 15, 1.0 / 8, 1.0 / 4, 1.0 / 2, 1, 2, 4, 8,
    ]
    private static let isoTable: [Float] = [
        25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600,
        2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600,
    ]

    /// 端の値と、そのあいだの決まった段の値（端に近すぎる段は除く）
    private static func stops<T: BinaryFloatingPoint>(_ table: [T], min lo: T, max hi: T) -> [T] {
        guard lo > 0, hi >= lo else { return [] }
        let inside = table.filter { $0 > lo * 1.05 && $0 < hi / 1.05 }
        return hi > lo ? [lo] + inside + [hi] : [lo]
    }

    private static func nearest<T: BinaryFloatingPoint>(_ v: T, in list: [T]) -> T? {
        list.min { abs(Double($0) - Double(v)) / Double($0) < abs(Double($1) - Double(v)) / Double($1) }
    }

    /// 手動の露出を当てる（キューの上で）。値はフォーマットの範囲の中の段に寄せる
    private func applyExposure() {
        state.exposureProblem = nil
        guard let dev = input?.device else { return }
        let f = dev.activeFormat
        let minD = CMTimeGetSeconds(f.minExposureDuration)
        let maxD = CMTimeGetSeconds(f.maxExposureDuration)
        state.shutterStops = Self.stops(Self.shutterTable, min: minD, max: maxD)
        state.isoStops = Self.stops(Self.isoTable, min: f.minISO, max: f.maxISO)
        do {
            try dev.lockForConfiguration()
        } catch {
            state.exposureProblem = "露出を設定できませんでした（\(error.localizedDescription)）"
            readActual()
            return
        }
        defer { dev.unlockForConfiguration() }
        if manual {
            guard dev.isExposureModeSupported(.custom) else {
                state.exposureProblem = "\(state.lens?.name ?? "このレンズ")は手動の露出（custom）に対応していません"
                readActual()
                return
            }
            guard let d = Self.nearest(wantDuration, in: state.shutterStops),
                  let iso = Self.nearest(wantISO, in: state.isoStops) else {
                state.exposureProblem = "このフォーマットのシャッター速度か ISO の範囲を読めませんでした"
                readActual()
                return
            }
            // 範囲の外の値を渡すと例外になる（Apple の説明）ので、端はフォーマットの値そのものを使う
            var time = CMTime(seconds: d, preferredTimescale: 1_000_000_000)
            if CMTimeCompare(time, f.minExposureDuration) < 0 || d == minD { time = f.minExposureDuration }
            if CMTimeCompare(time, f.maxExposureDuration) > 0 || d == maxD { time = f.maxExposureDuration }
            let isoValue = min(max(iso, f.minISO), f.maxISO)
            dev.setExposureModeCustom(duration: time, iso: isoValue) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    self.readActual()
                    self.publish()
                }
            }
        } else if dev.isExposureModeSupported(.continuousAutoExposure) {
            dev.exposureMode = .continuousAutoExposure
        }
        readActual()
    }

    private func readActual() {
        guard let dev = input?.device else { return }
        state.actualISO = dev.iso
        state.actualDuration = CMTimeGetSeconds(dev.exposureDuration)
    }

    /// 今の値を読み直す（自動のときに画面の数字を新しくする）
    func refreshActual() {
        queue.async {
            self.readActual()
            self.publish()
        }
    }

    // MARK: - P5：範囲

    static func shutterText(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "—" }
        if s >= 0.5 { return String(format: "%.1f 秒", s) }
        return "1/\(Int((1 / s).rounded()))"
    }

    /// 今のレンズとフォーマットの ISO・シャッター速度・WB の範囲
    private static func ranges(_ dev: AVCaptureDevice) -> [String] {
        let f = dev.activeFormat
        let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        var r: [String] = []
        let photo = f.supportedMaxPhotoDimensions.map { "\($0.width)×\($0.height)" }.joined(separator: "、")
        r.append("フォーマット：\(dims.width)×\(dims.height)（写真の寸法：\(photo.isEmpty ? "なし" : photo)）")
        r.append("ISO：\(Int(f.minISO.rounded()))〜\(Int(f.maxISO.rounded()))")
        let minD = CMTimeGetSeconds(f.minExposureDuration)
        let maxD = CMTimeGetSeconds(f.maxExposureDuration)
        r.append("シャッター速度：\(shutterText(minD))〜\(shutterText(maxD))（\(String(format: "%.6f", minD))〜\(String(format: "%.4f", maxD)) 秒）")
        r.append("手動の露出（custom）：\(dev.isExposureModeSupported(.custom) ? "対応" : "非対応")")
        // WB：Apple の説明では、各色の倍率が 1.0〜maxWhiteBalanceGain に入る値だけを固定に使える。
        // 色かぶり 0 で色温度を 50K ずつ変えて、入るものの端を求める（色温度の範囲を直接返す API は無い）
        let maxGain = dev.maxWhiteBalanceGain
        var lo: Float?
        var hi: Float?
        for t in stride(from: Float(1000), through: 20000, by: 50) {
            let g = dev.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: t, tint: 0))
            let ok = [g.redGain, g.greenGain, g.blueGain].allSatisfy { $0 >= 1 && $0 <= maxGain }
            if ok {
                if lo == nil { lo = t }
                hi = t
            }
        }
        if let lo, let hi {
            r.append("WB の色温度（ティント 0、計算で求めた目安）：\(Int(lo))K〜\(Int(hi))K")
        } else {
            r.append("WB の色温度：1000K〜20000K のどれも倍率の範囲に入りませんでした（範囲を求められません）")
        }
        r.append("WB の倍率の上限：\(String(format: "%.2f", maxGain))、値を指定した WB の固定：\(dev.isLockingWhiteBalanceWithCustomDeviceGainsSupported ? "対応" : "非対応")")
        return r
    }

    // MARK: - 撮影（P1〜P3）

    func capture(done: @escaping @MainActor (ProCaptureResult) -> Void) {
        queue.async {
            if let problem = self.state.problem {
                Task { @MainActor in done(.failure(problem)) }
                return
            }
            guard let dev = self.input?.device else {
                Task { @MainActor in done(.failure("カメラがつながっていません")) }
                return
            }
            guard let conn = self.output.connection(with: .video), conn.isEnabled, conn.isActive else {
                Task { @MainActor in done(.failure("カメラの準備ができていません")) }
                return
            }
            // 縦持ちの向きで撮る（アプリは縦だけ）
            if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            let shot = self.state.shot
            let settings: AVCapturePhotoSettings
            if shot.isProRAW || shot == .bayerRAW {
                let want: (OSType) -> Bool = shot.isProRAW
                    ? { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
                    : { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
                guard let raw = self.output.availableRawPhotoPixelFormatTypes.first(where: want) else {
                    Task { @MainActor in done(.failure("RAW の形式が見つかりませんでした")) }
                    return
                }
                settings = AVCapturePhotoSettings(rawPixelFormatType: raw)
            } else {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            }
            settings.maxPhotoDimensions = self.output.maxPhotoDimensions
            // 手動の値を守らせるため「速度」（Apple の説明：custom・locked の値を守らせるには speed）
            settings.photoQualityPrioritization = .speed
            settings.flashMode = .off
            let requested = self.output.maxPhotoDimensions
            let iso = dev.iso
            let duration = CMTimeGetSeconds(dev.exposureDuration)
            let id = settings.uniqueID
            let processor = ProTestProcessor(requested: requested, iso: iso, duration: duration) { result in
                self.queue.async { self.processors[id] = nil }
                Task { @MainActor in done(result) }
            }
            self.processors[id] = processor
            ShutterSound.requestOfficialSuppression(settings, output: self.output)
            self.output.capturePhoto(with: settings, delegate: processor)
        }
    }

    // MARK: - P3：RAW（合成なし）の有無

    /// レンズごとに、標準のフォーマットと 48MP のフォーマットで RAW（合成なし）の形式と ProRAW の対応を調べる。終わったら元に戻す
    func scanRAW(done: @escaping @MainActor ([String]) -> Void) {
        queue.async {
            self.state.busy = true
            self.publish()
            var lines: [String] = []
            for lens in ProLens.singles {
                guard lens.device() != nil else {
                    lines.append("\(lens.name)：この機種にはありません")
                    continue
                }
                for shot in [ProShot.heif12, .heif48] {
                    let label = shot == .heif12 ? "標準" : "48MP"
                    if let why = self.configure(lens, shot) {
                        lines.append("\(lens.name)・\(label)：調べられませんでした（\(why)）")
                        continue
                    }
                    let bayer = self.output.availableRawPhotoPixelFormatTypes.filter { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
                    let names = bayer.map(Self.fourCC).joined(separator: "、")
                    let dims = "\(self.output.maxPhotoDimensions.width)×\(self.output.maxPhotoDimensions.height)"
                    lines.append("\(lens.name)・\(label)（写真 \(dims)）：Bayer RAW\(bayer.isEmpty ? "なし" : "あり（\(names)）")、ProRAW \(self.output.isAppleProRAWSupported ? "対応" : "非対応")")
                }
            }
            lines.append("Bayer RAWの寸法は撮ると分かります（撮った結果の一覧に出ます）")
            if let lens = self.state.lens {
                self.state.problem = self.configure(lens, self.state.shot)
                self.applyExposure()
            }
            self.state.busy = false
            self.publish()
            let result = lines
            Task { @MainActor in done(result) }
        }
    }

    private static func fourCC(_ v: OSType) -> String {
        let bytes = [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
        if bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
            return "'" + String(decoding: bytes, as: UTF8.self) + "'"
        }
        return String(format: "0x%08X", v)
    }

    // MARK: - P4：切り替えの時間

    /// 入力を入れ替える組み直し（beginConfiguration〜commitConfiguration）にかかる時間を測る。できなければ理由
    private func timedSwitch(to dev: AVCaptureDevice, name: String) -> Result<Double, SwitchError> {
        let t0 = CACurrentMediaTime()
        session.beginConfiguration()
        if let why = attach(dev, name: name) {
            session.commitConfiguration()
            return .failure(SwitchError(text: why))
        }
        session.commitConfiguration()
        return .success((CACurrentMediaTime() - t0) * 1000)
    }

    struct SwitchError: Error {
        let text: String
    }

    /// まとめたカメラ ↔ レンズ 1 本の切り替えを、レンズごとに 3 回ずつ測る。終わったら元に戻す
    func measureSwitch(done: @escaping @MainActor ([String]) -> Void) {
        queue.async {
            guard let virtual = ProLens.combinedBack() else {
                Task { @MainActor in done(["この機種には、まとめたカメラ（2 眼・3 眼）がありません"]) }
                return
            }
            self.state.busy = true
            self.publish()
            var lines: [String] = ["まとめたカメラ：\(virtual.localizedName)。写真の標準の設定で、入力を入れ替える組み直しの時間（ms）"]
            // 形式の設定を外して、写真の標準の設定にそろえる
            self.session.beginConfiguration()
            if self.output.isAppleProRAWEnabled { self.output.isAppleProRAWEnabled = false }
            if self.output.isAutoDeferredPhotoDeliveryEnabled { self.output.isAutoDeferredPhotoDeliveryEnabled = false }
            if self.session.canSetSessionPreset(.photo) { self.session.sessionPreset = .photo }
            self.session.commitConfiguration()
            for lens in ProLens.singles {
                guard let single = lens.device() else { continue }
                var toSingle: [String] = []
                var toVirtual: [String] = []
                var failed: String?
                // 最初にまとめたカメラにしておく（この 1 回は数えない）
                if case .failure(let e) = self.timedSwitch(to: virtual, name: "まとめたカメラ") {
                    failed = e.text
                }
                for _ in 0..<3 where failed == nil {
                    switch self.timedSwitch(to: single, name: lens.name) {
                    case .success(let ms): toSingle.append(String(format: "%.0f", ms))
                    case .failure(let e): failed = e.text
                    }
                    guard failed == nil else { break }
                    switch self.timedSwitch(to: virtual, name: "まとめたカメラ") {
                    case .success(let ms): toVirtual.append(String(format: "%.0f", ms))
                    case .failure(let e): failed = e.text
                    }
                }
                if let failed {
                    lines.append("\(lens.name)：測れませんでした（\(failed)）")
                } else {
                    lines.append("まとめた → \(lens.name)：\(toSingle.joined(separator: "、")) ms")
                    lines.append("\(lens.name) → まとめた：\(toVirtual.joined(separator: "、")) ms")
                }
            }
            lines.append("プレビューが止まって見えた長さは、目で見て記録してください")
            if let lens = self.state.lens {
                self.state.problem = self.configure(lens, self.state.shot)
                self.applyExposure()
            }
            self.state.busy = false
            self.publish()
            let result = lines
            Task { @MainActor in done(result) }
        }
    }

    private func publish() {
        let s = state
        let cb = onState
        Task { @MainActor in cb?(s) }
    }
}

/// 1 枚ごとの撮影の受け取り。無音の処理は本体と同じ ShutterSound.suppress() を通す
private final class ProTestProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private let requested: CMVideoDimensions
    private let iso: Float
    private let duration: Double
    private let completion: (ProCaptureResult) -> Void
    private var data: Data?
    private var isRAW = false
    private var isProxy = false
    private var errorText: String?

    init(requested: CMVideoDimensions, iso: Float, duration: Double, completion: @escaping (ProCaptureResult) -> Void) {
        self.requested = requested
        self.iso = iso
        self.duration = duration
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        ShutterSound.suppress()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            errorText = error.localizedDescription
        } else if let d = photo.fileDataRepresentation() {
            data = d
            isRAW = photo.isRawPhoto
        } else {
            errorText = "画像のデータを取り出せませんでした"
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCapturingDeferredPhotoProxy deferredPhotoProxy: AVCaptureDeferredPhotoProxy?, error: Error?) {
        if let error {
            errorText = error.localizedDescription
        } else if let d = deferredPhotoProxy?.fileDataRepresentation() {
            data = d
            isProxy = true
        } else {
            errorText = "仮の画像のデータを取り出せませんでした"
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        guard let data else {
            completion(.failure(errorText ?? error?.localizedDescription ?? "撮影できませんでした"))
            return
        }
        let p = resolvedSettings.photoDimensions
        let r = resolvedSettings.rawPhotoDimensions
        let x = resolvedSettings.deferredPhotoProxyDimensions
        var parts: [String] = []
        if p.width > 0 { parts.append("写真 \(p.width)×\(p.height)") }
        if r.width > 0 { parts.append("RAW \(r.width)×\(r.height)") }
        if x.width > 0 { parts.append("仮の画像 \(x.width)×\(x.height)") }
        var w: Int?
        var h: Int?
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            w = props[kCGImagePropertyPixelWidth] as? Int
            h = props[kCGImagePropertyPixelHeight] as? Int
        }
        completion(.success(ProCaptured(
            data: data, isRAW: isRAW, isProxy: isProxy,
            resolved: parts.isEmpty ? "寸法の情報なし" : parts.joined(separator: "、"),
            fileWidth: w, fileHeight: h, iso: iso, duration: duration,
            requested: requested, proxyDimensions: x, photoDimensions: p, rawDimensions: r
        )))
    }
}
