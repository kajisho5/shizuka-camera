import AVFoundation
import AudioToolbox
import UIKit
import Vision

/// カメラの状態のうち、画面に出すもの。CaptureEngine がメインスレッドで渡す。
/// 数値の帯に出す露出の値（DESIGN.md の案 B、S-01-hud）
struct ExposureReading: Equatable {
    var iso: Float
    /// シャッター速度（秒）
    var duration: Double
    /// ホワイトバランスの色温度（K）。求められないときは nil
    var kelvin: Float?
    /// 露出補正（EV）
    var bias: Float
    /// 測った明るさとのずれ（EV。exposureTargetOffset）。手動の明るさのあいだの露出計に使う（F22）
    var offset: Float = 0
    /// ピントの位置（0＝近い〜1＝遠い）
    var lensPosition: Float = 1
    /// 色かぶり（求められないときは nil）
    var tint: Float?
    /// いまの絞り（F 値。F36）
    var aperture: Float = 0

    /// 「1/60」「1/4000」「0.5"」の形
    var shutterText: String {
        guard duration.isFinite, duration > 0 else { return "—" }
        if duration >= 0.5 { return String(format: "%.1f\"", duration) }
        return "1/\(Int((1 / duration).rounded()))"
    }
    var isoText: String { iso.isFinite ? "\(Int(iso.rounded()))" : "—" }
    /// 100K 単位に丸める（細かく揺れて読みにくいため）
    var kelvinText: String { kelvin.flatMap { $0.isFinite ? "\(Int(($0 / 100).rounded()) * 100)K" : nil } ?? "—" }
    var biasText: String {
        let v = (Double(bias) * 10).rounded() / 10
        return v == 0 ? "±0.0" : String(format: "%+.1f", v)
    }
}

/// 48MP の写真（F3）で、倍率ごとに使うカメラと、持ち替えの境目。
/// 48MP はカメラ 1 つで撮るので、0.5 倍は超広角（48MP の機種だけ）、1〜2 倍はメイン。その外は、ふつうの写真と同じカメラの組・標準の大きさで撮る。
enum Zoom48 {
    enum Stage: Sendable { case ultra, main, standard }

    /// メインの 48MP で撮るのはここまで（2 倍の少し先。ボタンの 2 倍はメインで撮る）
    static let enter = 2.05

    /// 組み直しで選ぶカメラ（倍率だけで決まる）
    static func stage(for zoom: Double, ultra48: Bool) -> Stage {
        if zoom < 0.95 { return ultra48 ? .ultra : .standard }
        return zoom > enter ? .standard : .main
    }

    /// この倍率にするのに、カメラの持ち替えが要るか。
    /// ピンチでは境目を行き来して何度も組み直さないよう、戻る側の境目をずらす（超広角・標準からメインへは 1.05〜1.9 倍まで来てから）
    static func needsSwitch(from now: Stage, to zoom: Double, byButton: Bool, ultra48: Bool) -> Bool {
        let want = stage(for: zoom, ultra48: ultra48)
        guard want != now else { return false }
        if byButton { return true }
        switch now {
        case .main: return true
        case .ultra: return zoom > 1.05
        case .standard: return want == .ultra || (zoom > 1.05 && zoom < 1.9)
        }
    }
}

struct CameraState: Equatable {
    var running = false
    /// カメラが中断されている理由（着信・ほかのアプリ・画面の分割・熱）。画面に 1 行で出す。中断していなければ nil
    var interruption: String?
    var front = false
    var mode: CaptureMode = .photo
    /// 倍率のボタン（画面の表示の倍率。例 0.5、1、2、4）
    var zoomPresets: [Double] = [1]
    var displayZoom: Double = 1
    /// 画面の表示の倍率 ÷ カメラの videoZoomFactor（ProRAW の画素数を出すのに使う）
    var zoomScale: Double = 1
    var minDisplayZoom: Double = 1
    var maxDisplayZoom: Double = 1
    /// 48MP の写真で、いま使っているカメラ（F3）。48MP を選んでいないとき・プロのレンズ 1 本のときは nil
    var stage48: Zoom48.Stage?
    /// ライトのある機種か（いまのカメラで使えるかは torchAvailable）
    var torchSupported = true
    var torchAvailable = false
    var torchOn = false
    var locked = false
    var exposureBias: Float = 0
    /// ピントと明るさを中央の自動に戻した回数（増えたら、画面はタップした所の枠を外す）
    var focusResets = 0
    var minBias: Float = -2
    var maxBias: Float = 2

    // 写真（F3）
    /// 背面カメラで選べる写真の解像度（機種が対応するものだけ。F13）
    var photoOptions: [PhotoResolution] = []
    /// いま使っている写真の解像度。24MP／48MP 以外（前面、対応しない機種）は nil
    var photoResolution: PhotoResolution?
    /// いま撮る写真の寸法
    var photoWidth: Int32 = 0
    var photoHeight: Int32 = 0
    /// 48MP のあいだ 0.5 倍（超広角）を選べるか
    var ultraWideIn48 = false
    /// レンズの歪み補正に対応するカメラがある（F37。設定に行を出す）
    var distortionCorrectionAvailable = false
    /// 顔のゆがみ補正（F57）に対応するカメラを一度でも使った（設定に行を出す）
    var contentAwareAvailable = false
    /// いま顔のゆがみ補正が効く構成か
    var contentAware = false
    /// いま連写を速くする構成か（F57。responsive capture と fast capture prioritization の両方が有効）
    var fastBurst = false
    /// 内蔵マイクで選べる録り方（F62。一度でも対応を見たもの。モノラルだけなら設定に行を出さない）
    var micChannelModes: [MicChannelMode] = [.mono]
    /// いまの内蔵マイクの録り方
    var micChannels: MicChannelMode = .mono
    /// 顔・体・犬猫の枠（F63）を出しているか
    var subjectBoxes = false
    /// レンズの切り替え方（F64）を決められるカメラを一度でも使った（設定に行を出す）
    var lensSwitchSettable = false
    /// 手の形でタイマー（F65）の出力をつないでいるか
    var handSignal = false
    /// 音をズームに合わせる（F62）に対応するマイクを一度でも見た
    var audioZoomAvailable = false
    /// シネマティックをあとからピント直しできる形で録っているか（F61）
    var cinematicRefocus = false
    /// この機種でピント直しの形を選べるか（一度出せないと分かったら false）
    var cinematicRefocusAvailable = true
    /// 暗い所のビデオのノイズ低減（F59）に対応する録画を一度でも見た（設定に行を出す）
    var lowLightNRAvailable = false
    /// いまの録画の接続でノイズ低減が効いているか
    var lowLightNR = false
    /// フレームレートの自動（F59）に対応する形式を一度でも見た（設定に行を出す）
    var autoFrameRateAvailable = false
    /// いまフレームレートを自動にしているか
    var autoFrameRate = false
    /// いまのフォーマットでレンズの汚れの検出を使える（F38。設定に行を出す）
    var smudgeDetectionAvailable = false
    /// 被写体の追従（F40）を使えるか（プロ・写真かビデオ・いまのフォーマットが対応）
    var trackingAvailable = false
    /// 追従で物を追っているか
    var tracking = false
    /// 24MP で使える望遠の倍率（無ければ nil）。記録形式のシートの説明に使う
    var telephotoZoom: Double?
    /// いまの構成で Apple ProRAW を使えるか（F13）
    var rawAvailable = false
    /// ProRAW（DNG）で撮っているか
    var raw = false
    /// スロー（1080p・240fps）と空間ビデオを録れる機種か（F13。モードの列に出すか）
    var slowAvailable = false
    var spatialAvailable = false
    /// シネマティックビデオ（F19 の段階 4）を録れる機種か（モードの列に出すか）
    var cinematicAvailable = false
    /// シネマティックビデオで動いている（背景のボケをカメラが付けている）
    var cinematic = false
    /// 直近の組み直しで、選んだ側のカメラではシネマティックを有効にできず、ふつうのビデオで組んだ。
    /// 画面はふつうのビデオに戻して知らせる（反対側のカメラへ黙って移らない）
    var cinematicFailed = false
    /// シネマティックビデオの、いまの絞り値（ボケの量。小さいほど大きくぼける）。変えられない機種では nil
    var cinematicAperture: Double?
    /// 前後同時撮影（F16）で動いている
    var dual = false
    /// カメラごとの同時撮影（F68。選んだ 2〜4 つのカメラで 1 枚ずつ）で動いている。dual も true
    var quad = false
    /// カメラごとの同時撮影で、いま受け取っているカメラ（プレビューに並べる順）
    var quadLenses: [QuadCamera.Lens] = []
    /// 同時撮影で拡大しているカメラと、その画角に対する倍率（1 倍のものは入れない）。前後の同時では広角と前
    var lensZoom: [QuadCamera.Lens: Double] = [:]
    /// ポートレート（F19）を使える機種か（奥行きを取れるカメラがあるか。モードの列に出すか）
    var portraitAvailable = false
    /// いまの撮り方（ポートレート・シネマティック）を、反対側のカメラでも使えるか（使えなければ前後の切り替えを出さない。D3）
    var flipAvailable = true
    /// ポートレートで動いている
    var portrait = false
    /// いまのポートレートのカメラで、奥行きつきの 48MP を選べるか（フォーマットを調べた結果。F19）
    var portrait48Available = false
    /// ポートレートを 48MP で撮っている
    var portrait48 = false
    /// ポートレートで、奥行きを一緒に取れる状態か（取れなければ背景のボケは当てられない）
    var depth = false
    /// ポートレートのプレビューに背景のボケ（軽い近似）を出しているか（F19）
    var bokehPreview = BokehPreview.none
    /// 端末が熱い（写りのプレビューを軽くしている。F19）
    var hot = false
    /// 組み直した回数。画面は、切り替えの間のぼかしを外す合図に使う
    var configGeneration = 0
    /// いまの組み方のもとになった頼み（CameraModel.applyConfig が、同じ構成の組み直しを省くのに使う）
    var built: Built?

    /// 頼みの番号と、頼まれた構成（組めなかった・断ったときは nil）
    struct Built: Equatable {
        var number: Int
        var config: CaptureConfig?
    }

    /// 機種で決まる値を、前の状態から引き継ぐ。調べるのは CaptureEngine だけで、同時撮影の状態には入っていない
    mutating func keepDeviceFacts(of old: CameraState) {
        torchSupported = old.torchSupported
        slowAvailable = old.slowAvailable
        spatialAvailable = old.spatialAvailable
        cinematicAvailable = old.cinematicAvailable
        portraitAvailable = old.portraitAvailable
    }

    /// 背面のレンズと、それぞれの画面の倍率（プロに入るとき、いまの倍率に近いレンズを選ぶのに使う。F21）
    var lensStops: [LensStop] = []
    /// プロ（F21〜F30）
    var pro = ProState()
    /// Log で録りながら、プレビューだけ LUT の色で見ている（F28）
    var lutMonitor = false
    /// 表示だけの LUT をこの構成ではつなげなかった
    var lutMonitorFailed = false
    /// 夜（重ね撮り。F41）のコマを受け取れる（出力をつないだ）
    var nightReady = false
    /// 夜で保存する大きさ（受け取るコマの大きさ。縦横比の切り抜きの前）
    var nightWidth = 0
    var nightHeight = 0
    /// ベストショット（F44）のコマを受け取れる（出力をつないだ）
    var bestShotReady = false
    /// パノラマ（F45）のコマを受け取れる（出力をつないだ）
    var panoramaReady = false
    /// 後ろのレンズ全部で同時（F55）を選べるか（背面にレンズを 2 本以上まとめたカメラがあり、この機種で断られていない）
    var allLensesAvailable = false
    /// いま全レンズで撮る構成になっている（写真の出力がレンズごとの写真を出す）
    var allLenses = false
    /// 全レンズで 1 回に撮る枚数（まとめたカメラのレンズの数）
    var allLensesCount = 0
    /// 無音の備え（F69）：写真を作るコマの出力をつないでいる（SilentFallback.framesOnly のときだけ見る）
    var frameStill = false

    // ビデオ（F2）
    /// このカメラで録れる記録形式（機種が対応するものだけ）
    var videoOptions: [VideoSpec] = []
    /// いま使っている記録形式
    var video: VideoSpec?
    /// いまのビデオのフォーマットの寸法（全面 4:3 は機種で違うため）
    var videoWidth: Int32 = 0
    var videoHeight: Int32 = 0
    var recording = false
    /// LUT・写りを当てて AVAssetWriter で録っている（録画中の静止画は記録しているコマから作る。S1）
    var writerRecording = false
    /// いまの録画を一時停止できるか（F58。MovieFileOutput で録るふつうのビデオだけ）
    var recordPausable = false
    /// 録画を一時停止しているか（F58）
    var recordingPaused = false
    /// 録画に音が入るか（マイクの許可があり、マイクをつないだか）
    var audio = false

    /// ProRAW の画素数。48MP の単体カメラで倍率を上げると、ProRAW は拡大せずにセンサーの中央を切り出すので減る
    /// （2 倍で 4 分の 1。8064×6048 → 4032×3024 の 12MP。2026-12-11 の実機：2 倍で撮った DNG が 3024×4032）
    var rawMegapixels: Int {
        let f = photoResolution == .mp48 ? max(displayZoom / max(zoomScale, 0.01), 1) : 1
        return PhotoResolution.nominalMegapixels(width: Int((Double(photoWidth) / f).rounded()), height: Int((Double(photoHeight) / f).rounded()))
    }

    /// 記録形式のボタンの文字
    var formatLabel: String { formatText(short: false) }
    /// 上の行に入りきらないときの、短い文字。いつも同じ「HEIF」と、ほかのボタンで分かること（同時・ビデオの種類）を省いて、大きさを残す
    var shortFormatLabel: String { formatText(short: true) }

    private func formatText(short: Bool) -> String {
        switch mode {
        case .video:
            return (dual && !short ? "同時 " : "") + (video?.label(short: short) ?? "")
        case .document:
            return ""
        case .photo:
            let mp = PhotoResolution.nominalMegapixels(width: photoWidth, height: photoHeight)
            let heif = short ? "" : "HEIF "
            // 写真の前後同時撮影（F48）：合成の土台（後ろのカメラのコマの中央 3:4）の大きさ
            // カメラごとの同時撮影（F68）：広角（使わなければ最初のカメラ）のコマの中央 3:4 の大きさで、カメラごとに 1 枚
            if quad {
                guard !quadLenses.isEmpty else { return "同時" }
                return photoWidth > 0 ? "\(heif)\(mp)MP \(quadLenses.count) 枚" : "\(quadLenses.count) 枚"
            }
            if dual { return photoWidth > 0 ? "\(heif)\(mp)MP" + (short ? "" : " 同時") : "同時" }
            if raw { return photoWidth > 0 ? "RAW \(rawMegapixels)MP" : "RAW" }
            // 全レンズ（F55）：レンズごとに 1 枚ずつ
            if allLenses { return heif + "全レンズ" }
            if let chosen = portrait48 ? PhotoResolution.mp48 : photoResolution { return "\(heif)\(chosen.rawValue)MP" }
            return photoWidth > 0 ? "\(heif)\(mp)MP" : ""
        }
    }
}

/// 撮った写真のデータ。isProxy は後から仕上げる方式（24MP）の仮の画像（写真アプリが仕上げる）
struct CapturedPhoto {
    let data: Data
    let isProxy: Bool
    /// Apple ProRAW の DNG（切り抜かない・色を変えない）
    var isRAW = false
    /// もう仕上げてある（前後同時撮影の静止画。LUT も当ててある）。切り抜き・LUT をしない
    var finished = false
    /// ポートレートで一緒に取った奥行き（F19）
    var depth: AVDepthData?
    /// 撮ったときにタップで合わせていたピントの点（カメラの座標 0〜1）。合わせていなければ nil
    var focus: CGPoint?
}

/// 撮影の結果
enum CaptureResult {
    case success(CapturedPhoto)
    case failure(String)
}

/// 録画の結果
enum RecordingResult {
    /// 録れたファイル。note は途中で止まったときの知らせ（空き容量が尽きたなど）
    case recorded(URL, note: String?)
    case failure(String)
}

/// AVCaptureSession を専用のキューで扱う（docs/01 §5 の CaptureEngine）。
/// 画面はセッションを直接触らず、ここに頼む。状態は onState でメインスレッドに返す。
final class CaptureEngine: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "shizuka.capture.session")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    /// LUT を当てたプレビューと録画（F15）
    let lut = LUTPipeline()
    /// LUT の経路で録画中（キューの上で触る）
    private var lutRecording = false
    /// タイムラプス（F33）
    let timelapse = TimelapseRecorder()
    /// タイムラプスを撮っている（キューの上で触る）
    private var timelapseRecording = false
    /// タイムラプスの回の番号（始まらない見張りに使う。B4）
    private var timelapseRecordingID = 0
    /// 夜（重ね撮り。F41）
    let night = NightStacker()
    /// ベストショット（F44）
    let bestShot = BestShotPicker()
    /// パノラマ（F45）
    let panorama = PanoramaStitcher()
    /// 構図のアドバイス（F47）
    let coach = CompositionCoach()
    /// 手の形でタイマー（F65）
    let hand = HandSignal()
    /// 無音の備え（F69）：写真の出力の代わりに、コマから写真を作る。SilentFallback.framesOnly のときだけ作ってつなぐ
    private lazy var frameStill = FrameStill()
    /// 開いた手のひらを続けて見せたとき（F65。メインスレッドで呼ばれる）
    var onHandSignal: (@MainActor () -> Void)?
    /// 構図のアドバイスで見た場面（メインスレッドで呼ぶ）
    var onCoach: (@MainActor (CoachObservation) -> Void)?
    /// 夜でコマを集めているあいだに固定した明るさ・色・ピント（終わったら自動に戻す。キューの上で触る）
    /// device は固定したカメラ（戻すときは、そのカメラに戻す）。custom は長時間露光（F43）でシャッター速度を長くした
    private var nightLocks: (device: AVCaptureDevice, exposure: Bool, custom: Bool, whiteBalance: Bool, focus: Bool)?
    /// どれかの経路で録画中
    private var isRecording: Bool { movieOutput.isRecording || lutRecording || timelapseRecording }
    /// 撮る向きの固定（F33）。固定しているあいだの記録の角度。nil は持ち方に合わせる
    private var lockedAngle: CGFloat?
    /// ちらつき防止でシャッター速度を合わせている（自動に戻すときに使う）
    private var flickerApplied = false
    /// ちらつき防止の選択（プロのふつうのビデオのときだけ off 以外。キューの上で持つ）
    private var flicker: FlickerChoice = .off
    /// 「このフレームレートでは合わせられません」を伝えた組み合わせ（同じ構成で何度も出さない）
    private var flickerNoteKey: String?
    /// ピント送り（F34）の回。新しく送るか手で変えたら進め、前の送りを止める
    private var rackToken = 0

    /// おまかせのレンズの選択（F66）と、その倍率の並び（queue だけで使う）
    private var lensPicker: AVCaptureIndexPicker?
    private var lensPickerPresets: [Double] = []

    /// 音の記録の設定（F35。nil はカメラの標準）
    private var audioRecord: AudioRecordSettings?
    /// 音の設定をこちらで変えている（やめるときはセッションが決める設定に戻す。B4）
    private var audioSettingsChanged = false
    /// 選んだマイクのために、アプリが音声の設定を有効にしている（ビデオから離れたらやめる。B6）
    private var manualAudioActive = false
    /// 次の録画のファイルに入れる情報（F35。スレートと始まりのタイムコード）
    private var nextMetadata: [AVMetadataItem] = []
    /// 明るさをカメラの自動に任せていない（手動の明るさか、ちらつき防止で合わせている）
    private var exposureHeld: Bool { manual.exposureManual || flickerApplied }
    /// 書類の四隅の検出に使うプレビューのフレーム（F7）
    private let dataOutput = AVCaptureVideoDataOutput()
    private let detector = DocumentDetector()
    /// QR の読み取り（F8）。写真のモードのあいだだけつなぐ
    private let metadataOutput = AVCaptureMetadataOutput()
    private let qrReader = QRReader()
    /// ポートレートのプレビューのボケに使う、粗い奥行き（F19）。写真の奥行き（AVCapturePhotoOutput）とは別の出力
    private let depthOutput = AVCaptureDepthDataOutput()
    /// プレビューのボケをやめた理由（重い・作れない）。同じポートレートのカメラのあいだは出し直さない
    private var liveBokehStopped: BokehPreview?
    /// やめた理由を覚えているポートレートのカメラ（uniqueID。ポートレートでなければ nil。D10）
    private var liveBokehDevice: String?
    private var input: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var processors: [Int64: any AVCapturePhotoCaptureDelegate] = [:]
    /// 写真の出力に頼んでから、受け取り終わる（didFinishCaptureFor）までの撮影の数え役。待ちきれなかったら新しいものに替える
    private var shots = DispatchGroup()
    private var recorder: MovieRecorder?
    private var state = CameraState()
    private var config: CaptureConfig?
    private var observingErrors = false
    private var subjectObserver: NSObjectProtocol?
    private var runtimeObserver: NSObjectProtocol?
    private var interruptionObservers: [NSObjectProtocol] = []
    /// アプリがカメラを動かしたい（start から stop まで）。中断が終わったときに動かし直すかに使う
    private var wantsRunning = false
    /// エラーのあとの動かし直しの上限。キューの上で触る
    private var restarts = RestartLimit()
    /// 画面の表示の倍率 = videoZoomFactor × displayScale
    private var displayScale: Double = 1
    /// 48MP の単体カメラの構成か（F3）
    private var in48 = false
    /// 48MP を選んでいるが、48MP で撮れる倍率の外なので、ふつうの写真と同じカメラの組・標準の大きさで撮っている（F3）
    private var past48 = false
    /// 48MP のカメラの持ち替えの途中（組み直しの終わりの倍率の設定で、もう一度持ち替えない）
    private var switching48 = false
    /// 標準の大きさに持ち替えたことを知らせた（アプリを開いているあいだ 1 回）
    private var told48 = false
    /// 倍率を変えられない理由を知らせた構成（同じ構成のあいだは 1 回）
    private var zoomStuckTold: Int?
    /// プロ（F21）で背面のレンズ 1 本を使っているとき、そのレンズの画面の倍率（0.5・1・4 など）。それ以外は nil
    private var proBase: Double?
    /// カメラコントロール（F30）に割り当てたつまみと、その範囲
    private var activeControl: AVCaptureControl?
    private var controlAssignment: ControlAssignment = .none
    private var controlRange: ClosedRange<Float>?
    private var controlValues: [Float]?
    private var controlsDelegateSet = false
    /// 次の録画を外部ストレージ（F29）に録る場所（MovieFileOutput の録画だけ）
    private var externalURL: URL?
    /// RAW（合成なし）で撮るときの形式（F26。撮らないときは nil）
    private var bayerType: OSType?
    /// レンズごとに Bayer の RAW の形式があるか（標準の大きさのフォーマットで調べた結果）
    private var bayerByDevice: [String: Bool] = [:]
    /// 「撮れません」を伝えたレンズ（同じレンズで何度も出さない）
    private var bayerNoteDevice: String?
    /// Log を LUT の色で見ているあいだ（記録は MovieFileOutput）
    private var lutMonitor = false
    /// 確認の表示（F25）のコマを受け取る出力と解析
    let assist = AssistAnalyzer()
    /// プロの手動の値（F22〜F24。キューの上で持つ）。アプリを閉じると覚えない
    private var manual = ManualValues()
    /// 手動の値を最後に当てた構成（モードとカメラ）。替わったら §8.2 の決まりで自動に戻す
    private var manualMode: CaptureMode?
    private var manualDevice: String?
    /// 空間ビデオのあいだは倍率を変えない（Phase 0 の T7h は倍率を変えずに記録を確かめた）
    private var zoomLocked = false
    /// 24MP（後から仕上げる方式）がこの機種で使えないと分かった
    private var deferredUnsupported = false
    /// 奥行きつきの 48MP のフォーマットにしてみたら、奥行きか 48MP が使えなかったカメラ（uniqueID）。以後は選べなくする
    private var portrait48Unsupported: Set<String> = []
    /// シネマティックビデオを有効にできなかったカメラ（uniqueID）。以後は選べなくする
    private var cinematicUnsupported: Set<String> = []
    /// シネマティックビデオを有効にしている。このあいだはピントの方式をアプリから変えられない（変えると例外。Apple の説明）
    private var cinematicOn = false
    /// シネマティックビデオのあいだ使える倍率（カメラの値）
    private var cinematicZoom: ClosedRange<CGFloat>?
    /// 選んでいるレンズから決めた絞り値（nil は機種の標準）
    private var wantedAperture: Double?
    /// Log のフォーマットはあるのに ProRes で記録できなかった（保存先などの条件）。以後 Log を選べなくする
    private var proResUnsupported = false
    /// 空間ビデオのフォーマットを使っても、記録の側で空間ビデオにできなかった。以後出さない
    private var spatialUnsupported = false
    /// 全レンズ（F55）を選んだのに、この構成でレンズごとの写真を出せなかった（それからは選べなくする）
    private var allLensesUnsupported = false
    /// 顔のゆがみ補正（F57）に対応する構成を一度でも見たか
    private var contentAwareSeen = false
    /// 暗い所のビデオ（F59）のノイズ低減・フレームレートの自動に対応する構成を一度でも見たか
    private var lowLightNRSeen = false
    /// シネマティックのピント直し（F61）の情報を入れられなかったカメラ（uniqueID。カメラごとに覚える。D2）
    private var cinematicRefocusUnsupported: Set<String> = []
    private var autoFrameRateSeen = false
    /// ライトを付けたいか（カメラを組み替えたあとも付け直す）
    private var wantTorch = false
    /// 奥行きを取るあいだ使える倍率の範囲（ポートレート。空なら制限なし）
    private var depthZoom: [ClosedRange<CGFloat>] = []
    /// タップで合わせたピントの点（中央の自動に戻ったら nil）。ボケのピントの位置に使う
    private var focusPoint: CGPoint?
    private var pressureObservation: NSKeyValueObservation?
    private var rotationObservation: NSKeyValueObservation?
    private var previewAngleObservation: NSKeyValueObservation?
    /// このカメラを縦に持ったときの角度（コマが正立する角度）。ほとんどのカメラは 90。
    /// iPhone 17 系の前のカメラ（正方形のセンサー）は 90 でないという報告がある（開発者フォーラム 813548。実機では確かめていない）ので、
    /// 決め打ちにせず、プレビューを正立させる角度（画面は縦に固定）から決める。
    /// https://developer.apple.com/documentation/avfoundation/avcapturedevice/rotationcoordinator/videorotationangleforhorizonlevelpreview
    private var uprightAngle: CGFloat = 90
    /// 縦の角度を直すための組み直しの回数（カメラごと。繰り返さないための上限）
    private var uprightFixes: [String: Int] = [:]
    /// 縦の角度が 90 でないことを知らせたカメラ（確認用のビルドだけ）
    private var uprightTold: Set<String> = []

    /// 熱で録画を止めたときの知らせ（F19。写りを当てた録画）
    static let heatStopNote = "iPhone が熱くなったので、録画を止めました。"
    /// 1 コマずつ加工する録画でコマが落ち始めたときの知らせ（F37「知らせて続ける」。録画中に 1 回）
    static let dropNote = "コマ落ちしています。録画は続けます"

    // 録画の決まり（F37。キューの上で触る）
    /// 録画を始めたら色を固定する
    private var lockWBOnRecord = false
    /// 1 コマずつ加工する録画（LUT・写り・シネマティック）でコマが落ちたときの動き
    private var dropAction: DropAction = .notify
    /// 録画を始めたときに固定した色（止めたら、変えられていなければ自動に戻す）
    private enum RecordWBLock {
        /// プロ：手動の色温度と色かぶりにした（画面にも手動の値として出る）
        case manual(kelvin: Float, tint: Float)
        /// おまかせ：カメラのいまの色のまま固定した
        case device(AVCaptureDevice)
    }
    private var recordWBLock: RecordWBLock?

    /// 状態が変わったとき（メインスレッドで呼ぶ）
    var onState: (@MainActor (CameraState) -> Void)?
    /// 記録の向き（RotationCoordinator の水平の角度。90 が縦持ち）が変わったとき（メインスレッドで呼ぶ）。
    /// 構図の線と枠（F32）を持ち方に合わせて回すのに使う
    var onCaptureAngle: (@MainActor (Double) -> Void)?

    override init() {
        super.init()
        qrReader.onTrackedBounds = { [weak self] b in self?.trackedBounds(b) }
        hand.onOpenPalm = { [weak self] in
            guard let cb = self?.onHandSignal else { return }
            Task { @MainActor in cb() }
        }
        coach.onObservation = { [weak self] o in
            guard let cb = self?.onCoach else { return }
            Task { @MainActor in cb(o) }
        }
        // 確認の表示は、LUT・写りの録画中は回数を減らし、GPU で当てている途中のコマがあるあいだは測らない（P241〜）
        assist.recordingLoad = { [lut] in lut.recordingLoad }
        lut.onBokehPreview = { [weak self] s in
            guard let self else { return }
            self.queue.async { self.bokehPreviewChanged(s) }
        }
    }

    /// プレビューのボケの状態が変わった（キューの上で）。重い・作れないと分かったら、粗い奥行きの出力を外してやめる
    private func bokehPreviewChanged(_ s: BokehPreview) {
        guard session.outputs.contains(depthOutput) else { return }
        if s == .slow || s == .failed {
            liveBokehStopped = s
            // 先にボケの計算を止め、撮影の途中の写真を受け取り終わってから外す（途中で外すと、撮った 1 枚が取り消されることがある）
            lut.setLive(on: false)
            waitForShots()
            session.beginConfiguration()
            session.removeOutput(depthOutput)
            session.commitConfiguration()
        }
        guard state.bokehPreview != s else { return }
        state.bokehPreview = s
        publish()
    }

    /// QR・バーコード（F8・F53）を読み取ったとき（メインスレッドで呼ぶ）
    var onQR: (@MainActor (ReadCode) -> Void)? {
        get { qrReader.onRead }
        set { qrReader.onRead = newValue }
    }

    /// 追従（F40）で追っている物の範囲（メタデータの出力の座標 0〜1。追っていなければ nil）。メインスレッドで呼ぶ
    var onTracked: (@MainActor (CGRect?) -> Void)?

    /// 顔・体・犬猫の枠（F63）：見つけた物（無くなったら空）。メインスレッドで呼ばれる。0.1 秒に 1 回まで
    var onSubjects: (@MainActor ([DetectedSubject]) -> Void)? {
        get { qrReader.onSubjects }
        set { qrReader.onSubjects = newValue }
    }

    /// シネマティック（F19）で、枠（F63）で選んだ物にピントを合わせて追う（iOS 26。強く合わせる）
    /// https://developer.apple.com/documentation/avfoundation/avcapturedevice/setcinematicvideotrackingfocus(detectedobjectid:focusmode:)
    func focusCinematic(objectID: Int) {
        queue.async {
            guard self.cinematicOn, objectID >= 0, let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                device.setCinematicVideoTrackingFocus(detectedObjectID: objectID, focusMode: .strong)
                device.unlockForConfiguration()
                self.state.locked = false
                self.publish()
            } catch {
                AppLog.error("ピントを合わせられませんでした", error)
                self.announce("ピントを合わせられませんでした。")
                self.publish()
            }
        }
    }

    /// 書類のモードで紙の四隅を検出したとき（見つからなければ nil。メインスレッドで呼ぶ）
    var onDocument: (@MainActor (DocQuad?) -> Void)? {
        get { detector.onQuad }
        set { detector.onQuad = newValue }
    }

    // MARK: - 開始・停止

    /// 前回の状態（モード、前面／背面、解像度、倍率、ライト）でセッションを組み立てて動かす
    func start(config c: CaptureConfig, zoom: Double, torch: Bool, number: Int) {
        ask(number, zoom: zoom)
        queue.async {
            if !self.observingErrors {
                self.observeRuntimeErrors()
                self.observingErrors = true
            }
            self.wantTorch = torch
            self.config = c
            self.wantsRunning = true
            _ = self.claim(number)
            self.reconfigure(c, zoom: zoom)
            self.state.built = .init(number: number, config: self.device == nil ? nil : c)
            if !self.session.isRunning { self.session.startRunning() }
            self.state.running = self.session.isRunning
            if self.state.running { self.state.interruption = nil }
            // 動き出してからでないとライトを付けられない機種があるので、もう一度付ける
            if self.wantTorch { self.applyTorch(true) }
            self.publish()
        }
    }

    /// 同時撮影（別のセッション）がカメラのフォーマット・フレームレートを変えた。次の組み直しで当て直す（C3）
    private var deviceTouched = false
    func deviceTouchedElsewhere() {
        queue.async { self.deviceTouched = true }
    }

    /// 撮影の途中の写真を、受け取り終わるまで待つ（キューの上で、カメラを組み直す・止める前に呼ぶ）。
    /// 撮っている途中に出力や入力を変えると、頼んだ写真が取り消される（Apple の説明の unfulfilled photo requests abort）。
    /// 撮ってすぐにカメラやモードを替えたり、サムネイルや設定を開いたりしても、撮った写真を失わないため。
    /// 受け取りの知らせは写真の出力の側から届くので、ここで待っていても届く。長くても shotWait 秒で先へ進む
    /// https://developer.apple.com/documentation/avfoundation/avcapturephotooutput
    private func waitForShots() {
        guard !processors.isEmpty, shots.wait(timeout: .now() + Self.shotWait) == .timedOut else { return }
        AppLog.note("撮影の途中の写真を待ちきれないので、カメラの切り替えを進める")
        // 届かないままの 1 枚のために、次からも毎回待つことにならないように
        shots = DispatchGroup()
    }

    /// 撮影の途中の写真を待つ長さ（秒）。48MP・ProRAW の処理より長くとる
    static let shotWait = 4.0

    /// 写真を 1 回撮るときに呼ぶ。返したものを、受け取り終わったら 1 回だけ呼ぶ
    private func countShot() -> () -> Void {
        let group = shots
        group.enter()
        return { group.leave() }
    }

    func stop(then: (@MainActor () -> Void)? = nil) {
        queue.async {
            defer { if let then { Task { @MainActor in then() } } }
            // 録画中なら止める（そこまでを保存する。黙って捨てない）
            if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            if self.lutRecording { self.lut.stopRecording() }
            if self.timelapseRecording { self.timelapse.stop() }
            self.waitForShots()
            self.wantsRunning = false
            self.night.finish(because: "カメラが止まった")
            self.bestShot.finish(because: "カメラが止まった")
            self.panorama.finish(because: "カメラが止まった")
            // 中断で止まっているとき（isRunning は false）も呼ぶ。呼ばないと、中断が終わったときにシステムが動かし直し、
            // 次に動かした同時撮影のセッションとカメラを取り合う（Apple の説明：stopRunning を呼ばなければ、動かす頼みは残る）
            // https://developer.apple.com/documentation/avfoundation/avcapturesession/interruptionreason/videodevicenotavailableinbackground
            self.session.stopRunning()
            self.state.running = false
            self.state.torchOn = false
            self.publish()
            // 同時撮影のまま開いたとき（一度も組んでいない）：機種で決まる値だけ調べて伝える。止めたことを先に知らせて、待たせない
            if !self.kindsKnown {
                self.queue.async {
                    guard !self.kindsKnown else { return }
                    self.computeVideoKinds()
                    self.publish()
                }
            }
        }
    }

    /// 組み直しの頼みのうち、いちばん新しい番号と、まだ当てていない倍率（lock で守る）
    private let askLock = NSLock()
    private var askedNumber = 0
    private var askedZoom: Double?

    /// 組み直しを頼む（呼んだスレッドで、キューに積む前に）。倍率を言わない頼みは、まだ組んでいない前の頼みの倍率を引き継ぐ
    private func ask(_ number: Int, zoom: Double?) {
        askLock.withLock {
            askedNumber = max(askedNumber, number)
            if let zoom { askedZoom = zoom }
        }
    }

    /// その頼みを組むか。もっと新しい頼みが来ていれば nil（モードをすばやく続けて替えたとき、途中の組み直しを待たせない）。
    /// 組むなら倍率を返す（だれも言っていなければ、いまのまま）
    private func claim(_ number: Int) -> Double? {
        askLock.withLock {
            guard number >= askedNumber else { return nil }
            defer { askedZoom = nil }
            return askedZoom ?? state.displayZoom
        }
    }

    /// モード・前面／背面・解像度・ビデオの記録形式を変える。zoom が nil なら、いまの倍率のまま
    func apply(config c: CaptureConfig, zoom: Double?, number: Int) {
        ask(number, zoom: zoom)
        queue.async {
            guard !self.isRecording else {
                // 断ったことも返す（返さないと、画面は「いま組んでいるところ」と思って、同じ構成の頼みを省き続ける）
                _ = self.claim(number)
                self.state.built = .init(number: number, config: nil)
                self.publish()
                return
            }
            guard let zoom = self.claim(number) else { return }
            self.config = c
            self.reconfigure(c, zoom: zoom)
            self.state.built = .init(number: number, config: self.device == nil ? nil : c)
            self.publish()
        }
    }

    /// プレビューの層を受け取る（向きの計算に使う）。メインスレッドから呼ぶ。
    func attach(previewLayer: AVCaptureVideoPreviewLayer) {
        queue.async {
            self.previewLayer = previewLayer
            self.makeRotationCoordinator()
        }
    }

    // MARK: - カメラの選択

    /// 背面は倍率を滑らかに切り替えられる仮想カメラを優先する（docs/03 §3）
    private func virtualBack() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        for t in types {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) { return d }
        }
        return nil
    }

    private func mainBack() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    /// 空間ビデオに使う 2 つの背面カメラ（メインと超広角。Phase 0 の T7h）
    private func spatialBack() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
    }

    private func ultraBack() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
    }

    private func frontCamera() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    /// 奥行きを取れる背面のカメラ（2 つのカメラの組）。F19 のポートレート
    private func depthBack() -> AVCaptureDevice? {
        for t in [AVCaptureDevice.DeviceType.builtInDualWideCamera, .builtInDualCamera] {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) { return d }
        }
        return nil
    }

    /// 奥行きを取れる前面のカメラ（TrueDepth）
    private func depthFront() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
    }

    /// 超広角に対するメインのカメラの倍率（仮想カメラの最初の切り替え点）。超広角を含む仮想カメラが無ければ nil
    private func ultraToMainRatio() -> Double? {
        for t in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera] {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back),
               let f = d.virtualDeviceSwitchOverVideoZoomFactors.first {
                return f.doubleValue
            }
        }
        return nil
    }

    /// 写真で指定の寸法を出せるフォーマット（Phase 0 の T3・T5 と同じ選び方）
    private static func format(of d: AVCaptureDevice, photo dims: CMVideoDimensions) -> AVCaptureDevice.Format? {
        d.formats.last { f in
            f.supportedMaxPhotoDimensions.contains { $0.width == dims.width && $0.height == dims.height }
        }
    }

    /// 奥行きつきで 48MP を撮れるフォーマット（F19 のポートレートの 48MP）。
    /// 48MP の寸法を出せて（supportedMaxPhotoDimensions）、奥行きのフォーマットを持つ（supportedDepthDataFormats）もの。
    /// どの機種のどのカメラにあるかは Apple の文書に書かれていないので、フォーマットを調べて決める
    private static func portrait48Format(_ d: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let dims = PhotoResolution.mp48.dimensions
        return d.formats.last { f in
            !f.supportedDepthDataFormats.isEmpty
                && f.supportedMaxPhotoDimensions.contains { $0.width == dims.width && $0.height == dims.height }
        }
    }

    /// シネマティックビデオに使うカメラ（Apple の説明：背面は 2 つのカメラの組〔広角＋超広角〕、前面は TrueDepth）。
    /// 録れるフォーマットを持ち、有効にできなかったことが無いものだけ
    private func cinematicCamera(front: Bool) -> AVCaptureDevice? {
        let d = front
            ? AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
            : AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
        guard let d, !cinematicUnsupported.contains(d.uniqueID),
              VideoResolution.allCases.contains(where: { Self.cinematicFormat(d, $0) != nil }) else { return nil }
        return d
    }

    /// シネマティックビデオを録れるフォーマット：その解像度で、30fps を出せて、SDR の色にできるもの（記録は SDR の HEVC。段階 3 と同じ経路）。
    /// 8bit を優先する
    private static func cinematicFormat(_ d: AVCaptureDevice, _ r: VideoResolution) -> AVCaptureDevice.Format? {
        let fps = Double(VideoSpec.cinematicFps)
        let candidates = d.formats.filter { f in
            guard f.isCinematicVideoCaptureSupported, subType(f) != x422,
                  let range = f.videoFrameRateRangeForCinematicVideo, range.minFrameRate <= fps, fps <= range.maxFrameRate else { return false }
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard dim.width == r.width, dim.height == r.height else { return false }
            return f.supportedColorSpaces.contains(.sRGB) || f.supportedColorSpaces.contains(.P3_D65)
        }
        return candidates.last { !is10Bit($0) } ?? candidates.last
    }

    /// computeVideoKinds を 1 回でも済ませたか
    private var kindsKnown = false

    /// スローと空間ビデオを録れるか（モードの列に出すか）
    private func computeVideoKinds() {
        kindsKnown = true
        state.cinematicAvailable = cinematicCamera(front: false) != nil || cinematicCamera(front: true) != nil
        state.slowAvailable = mainBack().flatMap { Self.slowFormat($0) } != nil
        state.spatialAvailable = !spatialUnsupported && spatialBack().flatMap { Self.spatialFormat($0) } != nil
        // 無音の備え（F69）：ポートレートは写真の出力で奥行きを取るので出さない
        state.portraitAvailable = !SilentFallback.framesOnly && (depthBack() != nil || depthFront() != nil)
        state.torchSupported = mainBack()?.hasTorch ?? false
    }

    private func computePhotoOptions() -> [PhotoResolution] {
        var r: [PhotoResolution] = []
        if !deferredUnsupported, let v = virtualBack(), Self.format(of: v, photo: PhotoResolution.mp24.dimensions) != nil {
            r.append(.mp24)
        }
        if let m = mainBack(), Self.format(of: m, photo: PhotoResolution.mp48.dimensions) != nil {
            r.append(.mp48)
        }
        return r
    }

    /// 背面のレンズと、それぞれの画面の倍率（F21）。まとめたカメラの切り替え点（virtualDeviceSwitchOverVideoZoomFactors）に
    /// 画面の倍率の掛け数（displayVideoZoomFactorMultiplier）を掛けて求める。切り替え点は constituentDevices と同じ順に並ぶ（Apple の説明）
    private func computeLensStops() -> [LensStop] {
        guard let v = virtualBack() else { return [] }
        guard v.isVirtualDevice else {
            return CameraLens(deviceType: v.deviceType).map { [LensStop(lens: $0, zoom: 1)] } ?? []
        }
        let mult = Double(v.displayVideoZoomFactorMultiplier)
        let factors = [1.0] + v.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue)
        var out: [LensStop] = []
        for (i, d) in v.constituentDevices.enumerated() where i < factors.count {
            guard let lens = CameraLens(deviceType: d.deviceType), lens.device() != nil else { continue }
            out.append(LensStop(lens: lens, zoom: ((factors[i] * mult) * 10).rounded() / 10))
        }
        return out
    }

    /// プロのあいだ、いまのモードで選べるレンズ。スローは 1080p・240fps を出せるレンズだけ
    private func proLenses(_ c: CaptureConfig) -> [LensStop] {
        let all = state.lensStops
        if c.mode == .video && c.video.kind == .slow {
            return all.filter { $0.lens.device().flatMap { Self.slowFormat($0) } != nil }
        }
        return all
    }

    /// 48MP のあいだ 0.5 倍（超広角の 48MP）を使えるか。機種で決まるので 1 回だけ調べる（倍率を動かすたびに読まれる。キューの上で）
    private func ultraWide48Available() -> Bool {
        if let known = ultraWide48Known { return known }
        // カメラがまだ見つからないときは、決めつけずに次も調べる
        guard let u = ultraBack() else { return false }
        let found = ultraToMainRatio() != nil && Self.format(of: u, photo: PhotoResolution.mp48.dimensions) != nil
        ultraWide48Known = found
        return found
    }
    private var ultraWide48Known: Bool?

    /// 記録に使う出力のつながりの左右を決める（F37。キューの上で、組み直しの中で呼ぶ）
    private func applyMirroring(front mirrored: Bool) {
        var outputs: [AVCaptureOutput] = [photoOutput, movieOutput, lut.videoOutput, timelapse.output, night.output, bestShot.output, panorama.output]
        // 無音の備え（F69）：コマから作る写真も、写真の出力と同じ左右にする
        if SilentFallback.framesOnly { outputs.append(frameStill.output) }
        for o in outputs where session.outputs.contains(o) {
            guard let conn = o.connection(with: .video), conn.isVideoMirroringSupported else { continue }
            conn.automaticallyAdjustsVideoMirroring = false
            if conn.isVideoMirrored != mirrored { conn.isVideoMirrored = mirrored }
        }
    }

    /// レンズの歪み補正を切り替える（F37。キューの上で）。対応しないカメラでは何もしない
    private func applyDistortionCorrection(_ d: AVCaptureDevice, on: Bool) {
        guard d.isGeometricDistortionCorrectionSupported, d.isGeometricDistortionCorrectionEnabled != on else { return }
        do {
            try d.lockForConfiguration()
        } catch {
            AppLog.error("レンズのゆがみ補正を切り替えられませんでした", error)
            announce("レンズのゆがみ補正を切り替えられませんでした。")
            return
        }
        d.isGeometricDistortionCorrectionEnabled = on
        d.unlockForConfiguration()
    }

    // MARK: - 被写体の追従（F40。プロ）

    /// タップで追従を始めた（キューの上で触る）。追っている物がいるかは state.tracking
    private var trackingOn = false
    private var trackingObservation: NSKeyValueObservation?
    /// 追尾中の被写体に露出を合わせた時刻と場所（合わせすぎないように間をあける）
    private var trackingExposureAt: CFTimeInterval = 0
    private var trackingExposurePoint: CGPoint?

    /// 追従を始められるか：プロで選んでいて、いまのフォーマットが対応し、ピントが自動で、シネマティックでない
    private func trackingReady(_ d: AVCaptureDevice) -> Bool {
        (config?.tracking ?? false) && state.trackingAvailable && !cinematicOn && manual.lensPosition == nil
            && d.activeFormat.isContinuousAutoFocusTrackingSupported
    }

    /// 追従をやめる（ロックした device で呼ぶ）。やめたあとピントの方式を選び直すのは呼ぶ側
    private func stopTracking(_ d: AVCaptureDevice) {
        if d.isContinuousAutoFocusTrackingEnabled { d.isContinuousAutoFocusTrackingEnabled = false }
        trackingOn = false
        trackingExposurePoint = nil
        if state.tracking {
            state.tracking = false
            sendTracked(nil)
        }
    }

    /// 組み直したあと（キューの上で）：追従を使えるかを決め、追っている物の位置を受け取る種類を足す。
    /// 種類はフォーマットで変わり、使えない種類を渡すと例外になるので、使える一覧を見てから渡す
    /// 顔・体・犬猫の枠（F63）を出す構成か：写真（ポートレート以外）・ふつうのビデオ・シネマティック
    private static func wantsSubjectBoxes(_ c: CaptureConfig, portrait: Bool) -> Bool {
        guard c.subjectBoxes else { return false }
        switch c.mode {
        case .photo: return !portrait
        case .video: return c.video.kind == .normal || c.video.kind == .cinematic
        case .document: return false
        }
    }

    private func applyTracking(_ c: CaptureConfig, device d: AVCaptureDevice) {
        state.trackingAvailable = c.pro && (c.mode == .photo || c.mode == .video) && !cinematicOn
            && d.activeFormat.isContinuousAutoFocusTrackingSupported
        trackingObservation = nil
        // 追従の結果はメタデータの出力で受け取る。つなげなかったときは使えないことにする
        if c.tracking && !session.outputs.contains(metadataOutput) { state.trackingAvailable = false }
        // 組み直したら、前に始めた追従はやめる（フォーマットやカメラが替わると、追っていた物の続きは当てにならない。もう一度タップで始める）
        if trackingOn || d.isContinuousAutoFocusTrackingEnabled {
            do {
                try d.lockForConfiguration()
                stopTracking(d)
                if manual.lensPosition == nil, !cinematicOn, d.isFocusModeSupported(.continuousAutoFocus) {
                    d.focusMode = .continuousAutoFocus
                }
                d.unlockForConfiguration()
            } catch {
                AppLog.error("追従をやめられませんでした", error)
                announce("追従をやめられませんでした。")
            }
        }
        guard session.outputs.contains(metadataOutput) else {
            state.subjectBoxes = false
            return
        }
        let available = metadataOutput.availableMetadataObjectTypes
        // シネマティックを有効にしているあいだは、カメラが決めた種類をそのまま当てる（ほかの種類にすると例外。Apple の説明）。
        // この出力をつなぐのは枠（F63）を出すときだけ
        // https://developer.apple.com/documentation/avfoundation/avcapturemetadataoutput/requiredmetadataobjecttypesforcinematicvideocapture
        if cinematicOn {
            let required = metadataOutput.requiredMetadataObjectTypesForCinematicVideoCapture
            if metadataOutput.metadataObjectTypes != required { metadataOutput.metadataObjectTypes = required }
            state.subjectBoxes = required.contains { DetectedSubject.objectTypes.contains($0) }
            return
        }
        var types: [AVMetadataObject.ObjectType] = []
        // 顔・体・犬猫の枠（F63）。このカメラ・フォーマットで出せる種類だけ
        if Self.wantsSubjectBoxes(c, portrait: state.portrait) {
            // 体は全身（humanFullBody。iOS 17）を出せればそれだけにする（上半身の humanBody と枠が重なるため）
            let fullBody = available.contains(.humanFullBody)
            types.append(contentsOf: DetectedSubject.objectTypes.filter { available.contains($0) && !(fullBody && $0 == .humanBody) })
        }
        state.subjectBoxes = !types.isEmpty
        // QR（F8）と JAN などのバーコード（F53）。このカメラ・フォーマットで読めるものだけ
        if c.mode == .photo && !state.portrait { types.append(contentsOf: CodeKind.objectTypes.filter(available.contains)) }
        if c.tracking && state.trackingAvailable && available.contains(.focusTrackedObject) {
            types.append(.focusTrackedObject)
            trackingObservation = d.observe(\.isContinuousAutoFocusTrackingSubjectAcquired, options: [.new]) { [weak self] dev, _ in
                let acquired = dev.isContinuousAutoFocusTrackingSubjectAcquired
                guard let self else { return }
                self.queue.async {
                    guard self.device === dev, self.state.tracking != acquired else { return }
                    self.state.tracking = acquired
                    if !acquired {
                        self.trackingExposurePoint = nil
                        self.sendTracked(nil)
                    }
                    self.publish()
                }
            }
        } else if c.tracking && state.trackingAvailable {
            // 追従の種類を受け取れないと、追従は結果を出さない（Apple の説明）。使えないことにする
            state.trackingAvailable = false
        }
        if metadataOutput.metadataObjectTypes != types { metadataOutput.metadataObjectTypes = types }
    }

    /// 追っている物の範囲を画面の側へ渡す（キューの上で）
    private func sendTracked(_ r: CGRect?) {
        let cb = onTracked
        Task { @MainActor in cb?(r) }
    }

    /// 追っている物の範囲（メタデータの出力の座標 0〜1）が届いたとき（メタデータのキューから）
    private func trackedBounds(_ bounds: CGRect?) {
        queue.async {
            guard self.trackingOn else { return }
            self.sendTracked(bounds)
        }
    }

    /// 追従（F40）：明るさを自動で測っているあいだは、測る場所を追っている物の中心（カメラの座標 0〜1）に寄せる。
    /// 合わせすぎないように、0.3 秒に 1 回まで、少し動いたときだけ
    func exposeTracked(at point: CGPoint) {
        queue.async {
            // 夜（F41）でコマを集めているあいだは、固定した明るさを動かさない
            guard self.trackingOn, self.state.tracking, self.nightLocks == nil, let d = self.device, !self.exposureHeld,
                  d.isExposurePointOfInterestSupported, d.isExposureModeSupported(.continuousAutoExposure) else { return }
            let center = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
            let now = CACurrentMediaTime()
            if let last = self.trackingExposurePoint, hypot(last.x - center.x, last.y - center.y) < 0.03 { return }
            guard now - self.trackingExposureAt > 0.3 else { return }
            do {
                try d.lockForConfiguration()
            } catch {
                AppLog.error("追尾中の被写体に露出を合わせられませんでした", error)
                self.announce("追尾中の被写体に露出を合わせられませんでした。")
                self.publish()
                return
            }
            d.exposurePointOfInterest = center
            d.exposureMode = .continuousAutoExposure
            d.unlockForConfiguration()
            self.trackingExposureAt = now
            self.trackingExposurePoint = center
        }
    }

    /// レンズの汚れの検出の間隔（F38。1 分ごとに 1 回）
    static let smudgeInterval = CMTime(value: 60, timescale: 1)
    /// 汚れを知らせたか（きれいになったと分かるまで、もう一度は知らせない。キューの上で触る）
    private var smudgeNotified = false
    private var smudgeObservation: NSKeyValueObservation?
    private weak var smudgeObserved: AVCaptureDevice?

    /// いまのフォーマットで、汚れの検出を切り替える必要があるか
    private func smudgeNeedsChange(_ d: AVCaptureDevice, want: Bool) -> Bool {
        // 対応しないフォーマットでは呼べない（呼ぶと例外で落ちる。Apple の説明）。対応しなくなったら検出は勝手にオフになる
        guard d.activeFormat.isCameraLensSmudgeDetectionSupported else { return false }
        if d.isCameraLensSmudgeDetectionEnabled != want { return true }
        return want && CMTimeCompare(d.cameraLensSmudgeDetectionInterval, Self.smudgeInterval) != 0
    }

    /// レンズの汚れの検出を切り替える（F38。キューの上で、組み直しの中で呼ぶ）。
    /// 対応はフォーマットごとに変わるので、組み直すたびに確かめてから当てる
    private func applySmudgeDetection(_ d: AVCaptureDevice, want: Bool) {
        state.smudgeDetectionAvailable = d.activeFormat.isCameraLensSmudgeDetectionSupported
        guard smudgeNeedsChange(d, want: want) else { return }
        do {
            try d.lockForConfiguration()
        } catch {
            AppLog.error("レンズの汚れの検出を切り替えられませんでした", error)
            announce("レンズの汚れの検出を切り替えられませんでした。")
            return
        }
        d.setCameraLensSmudgeDetectionEnabled(want, detectionInterval: want ? Self.smudgeInterval : .invalid)
        d.unlockForConfiguration()
    }

    /// 汚れの検出の結果を見る（F38）。汚れたと出たら 1 回だけ知らせる。きれいと出たら、次に汚れたときにまた知らせる
    private func observeSmudge(_ d: AVCaptureDevice) {
        guard smudgeObserved !== d else { return }
        smudgeObserved = d
        smudgeNotified = false
        smudgeObservation = d.observe(\.cameraLensSmudgeDetectionStatus, options: [.initial, .new]) { [weak self] dev, _ in
            let status = dev.cameraLensSmudgeDetectionStatus
            guard let self else { return }
            self.queue.async {
                guard self.smudgeObserved === dev else { return }
                switch status {
                case .smudged:
                    guard !self.smudgeNotified, dev.isCameraLensSmudgeDetectionEnabled else { return }
                    self.smudgeNotified = true
                    self.announce("レンズが汚れているようです。拭くときれいに撮れます。")
                    self.publish()
                case .smudgeNotDetected:
                    self.smudgeNotified = false
                case .unknown, .disabled:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    /// 歪み補正に対応するカメラがあるか（設定に行を出すか。F37）。機種で決まるので、見つかったら次からは調べない
    private func distortionCorrectionAvailable() -> Bool {
        state.distortionCorrectionAvailable
            || [virtualBack(), mainBack(), ultraBack(), frontCamera()].contains { $0?.isGeometricDistortionCorrectionSupported == true }
    }

    /// 構成をまとめて組み直す。キューの上で呼ぶ。
    private func reconfigure(_ c: CaptureConfig, zoom: Double) {
        waitForShots()
        // 呼び出し側は組み直しのあとで publish するので、画面には組み直しが終わってから届く
        state.configGeneration &+= 1
        // レンズやカメラが変わると、送りの途中のピントは前のカメラの値なので止める
        rackToken += 1
        state.cinematicFailed = false
        // 無音の備え（F69）：24MP・48MP は写真の出力の大きさなので出さない
        let photoOptions = SilentFallback.framesOnly ? [] : computePhotoOptions()
        state.photoOptions = photoOptions
        state.distortionCorrectionAvailable = distortionCorrectionAvailable()
        computeVideoKinds()
        state.mode = c.mode
        if state.lensStops.isEmpty { state.lensStops = computeLensStops() }
        // プロ（F21）：背面はレンズ 1 本ずつのカメラ。選んだレンズがこのモードで使えなければ広角（無ければ最初のレンズ）
        let proStops = c.pro && !c.front && (c.mode == .photo || c.mode == .video) ? proLenses(c) : []
        let proStop = proStops.first { $0.lens == c.proLens } ?? proStops.first { $0.lens == .wide } ?? proStops.first
        let proDevice = proStop.flatMap { $0.lens.device() }

        var photoRes: PhotoResolution?
        var target: AVCaptureDevice?
        past48 = false
        // ポートレート：奥行きを取れるカメラ。選んだ側に無ければ反対側、どちらにも無ければふつうの写真として組む
        let portraitTarget: AVCaptureDevice? = c.mode == .photo && c.portrait && !SilentFallback.framesOnly
            ? (c.front ? depthFront() ?? depthBack() : depthBack() ?? depthFront()) : nil
        let portrait = portraitTarget != nil
        let format48: AVCaptureDevice.Format? = portraitTarget.flatMap {
            portrait48Unsupported.contains($0.uniqueID) ? nil : Self.portrait48Format($0)
        }
        state.portrait48Available = format48 != nil
        var portrait48 = c.portrait48 && format48 != nil
        switch c.mode {
        case .photo:
            if let portraitTarget {
                // 寸法は機種の標準（12MP）。奥行きつきで確実に撮れる組み合わせ（Apple の説明の形）にする
                target = portraitTarget
            } else if c.front {
                target = frontCamera()
            } else if let proDevice {
                // プロ：選んだレンズ 1 本。48MP はそのレンズが出せるときだけ（出せなければ機種の標準の大きさ）
                target = proDevice
                // RAW（合成なし。F26）は機種の標準の大きさ（プロの試験 P3 と同じ。48MP のフォーマットには形式が無いことがある）
                photoRes = !c.bayer && c.pro48 && Self.format(of: proDevice, photo: PhotoResolution.mp48.dimensions) != nil ? .mp48 : nil
            } else if c.standardPhoto {
                // 機種の標準の大きさ（12MP）で撮る。24MP・48MP は使わない
                target = virtualBack()
            } else {
                // 選んだ解像度が使えない機種では、使えるほうにする（どちらも無ければ機種の標準）
                photoRes = photoOptions.contains(c.photoResolution) ? c.photoResolution : photoOptions.last
                // ProRAW は 48MP か機種の標準（12MP）。24MP（後から仕上げる方式）とは組み合わせられない
                if c.raw && photoRes == .mp24 { photoRes = nil }
                if photoRes == .mp48 {
                    // 48MP はカメラ 1 つで撮る（0.5 倍は超広角、1〜2 倍はメイン）。その外の倍率は、ふつうの写真と同じ
                    // カメラの組・標準の大きさ（12MP）で撮る。2026-12-18 まではピンチが 2 倍で止まり、利用者が「拡大できない」と言った
                    switch Zoom48.stage(for: zoom, ultra48: ultraWide48Available()) {
                    case .ultra: target = ultraBack()
                    case .main: target = mainBack()
                    case .standard:
                        photoRes = nil
                        target = virtualBack()
                        past48 = true
                    }
                } else {
                    target = virtualBack()
                }
            }
        case .video:
            // スロー・空間ビデオは背面だけ（Phase 0 で確かめたカメラ）。前面のときも背面で録る
            switch c.video.kind {
            case .slow: target = proDevice ?? mainBack()
            case .spatial: target = spatialBack()
            case .cinematic: target = cinematicCamera(front: c.front) ?? cinematicCamera(front: !c.front)
            case .normal, .timelapse: target = c.front ? frontCamera() : proDevice ?? virtualBack()
            }
        case .document:
            // 書類は背面だけ（紙に向けて撮るため）
            target = virtualBack()
        }
        // 前面（または背面）が無い機種では、もう一方を使う
        if target == nil {
            photoRes = nil
            target = c.front ? virtualBack() : frontCamera()
        }
        guard let dev = target else { return }
        uprightAngle = Self.uprightAngle(of: dev, layer: previewLayer)

        if photoOutput.isAutoDeferredPhotoDeliveryEnabled {
            photoOutput.isAutoDeferredPhotoDeliveryEnabled = false
        }

        // 選んだマイク（F17）でビデオを撮るあいだは、アプリが音声を受け持つ（ほかのモードへ移ったらやめる。B6）
        if c.mode == .video && c.manualAudio && !c.noAudio { manualAudioActive = true }
        let autoAudio = !c.manualAudio
        if session.automaticallyConfiguresApplicationAudioSession != autoAudio {
            session.automaticallyConfiguresApplicationAudioSession = autoAudio
        }
        // 音楽を止めずに録画（F50）。マイクを選んでいる（アプリが音声の設定を受け持つ）ときは MicRouter が mixWithOthers で同じことをする
        // https://developer.apple.com/documentation/avfoundation/avcapturesession/configuresapplicationaudiosessiontomixwithothers （iOS 18）
        if session.configuresApplicationAudioSessionToMixWithOthers != c.mixAudio {
            session.configuresApplicationAudioSessionToMixWithOthers = c.mixAudio
        }
        let wantCinematic = c.mode == .video && c.video.kind == .cinematic
        session.beginConfiguration()
        // シネマティックビデオはいったん切る（カメラ・フォーマットを変えると切れるものなので、フォーマットを決めたあとで有効にし直す）。
        // 切ってからでないと、ピントの方式を変えられない
        if let input, input.isCinematicVideoCaptureEnabled {
            input.isCinematicVideoCaptureEnabled = false
        }
        cinematicOn = false
        cinematicZoom = nil
        if !portrait, photoOutput.isDepthDataDeliveryEnabled {
            photoOutput.isDepthDataDeliveryEnabled = false
        }
        // 同時撮影（別のセッション）が同じカメラのフォーマット・フレームレートを変えたあとは、入力をつなぎ直して
        // セッションのプリセットとこちらのフォーマットを当て直す（同じカメラのままだと前の形式が残る。C3）
        let reattach = deviceTouched && device == dev
        deviceTouched = false
        if device != dev || reattach {
            let old = input
            if let old { session.removeInput(old) }
            if let newInput = try? AVCaptureDeviceInput(device: dev), session.canAddInput(newInput) {
                session.addInput(newInput)
                input = newInput
                device = dev
            } else if let old, session.canAddInput(old) {
                session.addInput(old)
            }
        }
        if wantCinematic || SilentFallback.framesOnly {
            // シネマティックビデオでは写真の出力を使わない（録画中の静止画は、記録しているコマを画面のまま撮る）
            // 無音の備え（F69）では、どの撮り方でも写真の出力をつながない
            if session.outputs.contains(photoOutput) { session.removeOutput(photoOutput) }
        } else if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        if SilentFallback.framesOnly {
            // 無音の備え（F69）：写真を作るコマの出力をつなぐ（写真・書類と、ふつうのビデオの録画中の静止画。
            // シネマティックの静止画は記録しているコマから作る。スロー・空間ビデオ・タイムラプスは録画を変えないよう、つながない）
            let wantFrameStill = c.mode != .video || c.video.kind == .normal
            if wantFrameStill {
                if !session.outputs.contains(frameStill.output), session.canAddOutput(frameStill.output) {
                    session.addOutput(frameStill.output)
                }
            } else if session.outputs.contains(frameStill.output) {
                session.removeOutput(frameStill.output)
                frameStill.cancel()
            }
        }
        if c.mode == .document {
            if !session.outputs.contains(dataOutput), session.canAddOutput(dataOutput) {
                dataOutput.alwaysDiscardsLateVideoFrames = true
                dataOutput.setSampleBufferDelegate(detector, queue: detector.queue)
                session.addOutput(dataOutput)
            }
        } else if session.outputs.contains(dataOutput) {
            session.removeOutput(dataOutput)
            detector.reset()
        }
        // 被写体の追従（F40）も、追っている物の位置をこの出力で受け取る（受け取らないと追従の結果が届かない。Apple の説明）
        let wantTracking = c.tracking && (c.mode == .photo || c.mode == .video) && !wantCinematic
        // 顔・体・犬猫の枠（F63）も同じ出力で受け取る（QR・バーコード・追従と一緒に種類を並べる。シネマティックではカメラが決める種類だけ）
        if (c.mode == .photo && !portrait) || wantTracking || Self.wantsSubjectBoxes(c, portrait: portrait) {
            if !session.outputs.contains(metadataOutput), session.canAddOutput(metadataOutput) {
                session.addOutput(metadataOutput)
                metadataOutput.setMetadataObjectsDelegate(qrReader, queue: qrReader.queue)
            }
            // 種類はフォーマットを決めたあと（applyTracking）で決め直す。追従の種類はフォーマットで出たり消えたりする
            let codes: [AVMetadataObject.ObjectType] = c.mode == .photo && !portrait
                ? CodeKind.objectTypes.filter(metadataOutput.availableMetadataObjectTypes.contains) : []
            metadataOutput.metadataObjectTypes = codes
        } else if session.outputs.contains(metadataOutput) {
            session.removeOutput(metadataOutput)
        }
        // LUT（F15）：書類では使わない。ビデオで当てるときは MovieFileOutput の代わりに AVAssetWriter で記録する
        // 写り（F19）も同じ経路（コマを受け取って加工したプレビューを重ねる）を使う
        // シネマティックビデオ（F19 の段階 4）も、ぼかしたコマを受け取ってこの経路で記録する
        // あとからピント直し（F61）のシネマティックは MovieFileOutput で録る（ピントの情報は MovieFileOutput だけが書ける）。写り・LUT は当てない
        let wantRefocus = wantCinematic && c.cinematicRefocus && !cinematicRefocusUnsupported.contains(dev.uniqueID)
        // 写り・LUT を当てないシネマティックは、MovieFileOutput で録る（背景のボケはカメラがコマに付けてある。Apple の説明。D1）
        // https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/iscinematicvideocaptureenabled
        let wantsLUT = (c.lut || c.look) && c.mode != .document
        // Log を LUT の色で見るあいだ（F28）は、記録は MovieFileOutput（Log のまま）、LUT の出力はプレビューだけ
        let monitorOnly = wantsLUT && c.lutMonitor && c.mode == .video && !wantCinematic
        let wantTimelapse = c.mode == .video && c.video.kind == .timelapse
        if c.mode == .video && (!wantsLUT || monitorOnly) && !wantTimelapse {
            if !session.outputs.contains(movieOutput), session.canAddOutput(movieOutput) {
                session.addOutput(movieOutput)
            }
        } else if session.outputs.contains(movieOutput) {
            session.removeOutput(movieOutput)
        }
        // 起動を速く（F64）：写真・録画・メタデータの出力は、プレビューが出たあとで用意させる（deferred start。iOS 26）。
        // iOS 26 以降でビルドしたアプリでは写真と録画の出力は対応すれば既定で true（Apple の説明）。メタデータ（QR・枠）も起動には要らないので同じにする。
        // プレビューに使うコマの出力（LUT・写り・同時など）は false のまま。対応しないときに true にすると例外なので確かめる。組み直しを確定する前に当てる
        // https://developer.apple.com/documentation/avfoundation/avcaptureoutput/isdeferredstartenabled
        for out in [photoOutput, movieOutput, metadataOutput] as [AVCaptureOutput]
        where session.outputs.contains(out) && out.isDeferredStartSupported && !out.isDeferredStartEnabled {
            out.isDeferredStartEnabled = true
        }
        // タイムラプス（F33）：コマを受け取る出力で、間隔ごとに 1 コマを書く
        if wantTimelapse {
            if !session.outputs.contains(timelapse.output), session.canAddOutput(timelapse.output) {
                session.addOutput(timelapse.output)
            }
        } else if session.outputs.contains(timelapse.output) {
            session.removeOutput(timelapse.output)
        }
        // 夜（重ね撮り。F41）：写真のあいだ、コマを受け取る出力をつなぐ（写真の出力は使わない）
        // 長時間露光（F43）も同じ出力と重ねる仕組みを使う
        let wantNight = (c.night || c.longExposure) && c.mode == .photo && !portrait
        if wantNight {
            if !session.outputs.contains(night.output), session.canAddOutput(night.output) {
                session.addOutput(night.output)
            }
            if session.outputs.contains(night.output) {
                night.configureFormat()
                if let conn = night.output.connection(with: .video) {
                    if conn.isVideoStabilizationSupported, conn.preferredVideoStabilizationMode != .off {
                        // 位置はこちらで合わせる（手ぶれ補正の切り抜きで画角を変えない）
                        conn.preferredVideoStabilizationMode = .off
                    }
                    // 集めていないあいだはコマを流さない（大きいコマを使わずに作り続けて、電池と熱を使わないように）
                    if !night.collecting { conn.isEnabled = false }
                }
            }
        } else if session.outputs.contains(night.output) {
            night.finish(because: "撮り方が変わった")
            session.removeOutput(night.output)
        }
        // ベストショット（F44）：写真のあいだ、コマを受け取り続ける出力をつなぐ（押す前のコマも選べるように。写真の出力は使わない）
        let wantBestShot = c.bestShot && c.mode == .photo && !portrait
        if wantBestShot {
            if !session.outputs.contains(bestShot.output), session.canAddOutput(bestShot.output) {
                session.addOutput(bestShot.output)
            }
            if session.outputs.contains(bestShot.output) {
                bestShot.configureFormat()
                if let conn = bestShot.output.connection(with: .video) {
                    if conn.isVideoStabilizationSupported, conn.preferredVideoStabilizationMode != .off {
                        // 夜と同じく、手ぶれ補正の切り抜きで画角を変えない
                        conn.preferredVideoStabilizationMode = .off
                    }
                    // 熱いあいだはコマを流さない（撮るときに理由を出す）
                    conn.isEnabled = !state.hot
                }
                bestShot.finish(because: "撮り方が変わった")
            }
        } else if session.outputs.contains(bestShot.output) {
            bestShot.finish(because: "撮り方が変わった")
            session.removeOutput(bestShot.output)
        }
        // パノラマ（F45）：撮っているあいだだけコマを流す出力をつなぐ（写真の出力は使わない）
        // パノラマは後ろのカメラだけ（右へ動かす向きの決まりが後ろのカメラの向きで作ってあるため。C10）
        let wantPanorama = c.panorama && c.mode == .photo && !portrait && !c.front
        if wantPanorama {
            if !session.outputs.contains(panorama.output), session.canAddOutput(panorama.output) {
                session.addOutput(panorama.output)
            }
            if session.outputs.contains(panorama.output) {
                panorama.configureFormat()
                if let conn = panorama.output.connection(with: .video) {
                    if conn.isVideoStabilizationSupported, conn.preferredVideoStabilizationMode != .off {
                        // 位置はこちらで合わせる（手ぶれ補正の切り抜きで、コマごとに画角が揺れないように）
                        conn.preferredVideoStabilizationMode = .off
                    }
                    if !panorama.collecting { conn.isEnabled = false }
                }
            }
        } else if session.outputs.contains(panorama.output) {
            panorama.finish(because: "撮り方が変わった")
            session.removeOutput(panorama.output)
        }
        // 構図のアドバイス（F47）：写真のあいだ、画面の大きさのコマを受け取る出力をつなぐ（記録には使わない）
        if c.coach && c.mode == .photo {
            if !session.outputs.contains(coach.output), session.canAddOutput(coach.output) {
                session.addOutput(coach.output)
            }
            if session.outputs.contains(coach.output) {
                coach.configureFormat()
                if let conn = coach.output.connection(with: .video), conn.isVideoRotationAngleSupported(uprightAngle) {
                    // 縦持ちの向きで受け取り、持ち方の向きへは Vision に向きを渡して立てる
                    conn.videoRotationAngle = uprightAngle
                }
                coach.set(captureAngle: standardAngle() ?? 90)
            }
        } else if session.outputs.contains(coach.output) {
            session.removeOutput(coach.output)
        }
        // 手の形でタイマー（F65）：写真のあいだ、画面の大きさのコマで手を探す出力をつなぐ（記録には使わない）。
        // つなげない構成（ほかの出力で埋まっているなど）では使えないことにして、画面で知らせる
        if c.handSignal && c.mode == .photo {
            if !session.outputs.contains(hand.output), session.canAddOutput(hand.output) {
                session.addOutput(hand.output)
                hand.reset()
            }
            if session.outputs.contains(hand.output) { hand.configureFormat() }
        } else if session.outputs.contains(hand.output) {
            session.removeOutput(hand.output)
            hand.reset()
        }
        state.handSignal = session.outputs.contains(hand.output)
        if wantsLUT {
            if !session.outputs.contains(lut.videoOutput), session.canAddOutput(lut.videoOutput) {
                session.addOutput(lut.videoOutput)
            }
            if let conn = lut.videoOutput.connection(with: .video), conn.isVideoRotationAngleSupported(uprightAngle) {
                // 縦持ちの向きでフレームを受け取る（プレビューにそのまま重ねられる）
                conn.videoRotationAngle = uprightAngle
            }
            // 写真（と、Log を LUT の色で見るだけのビデオ）では、このコマはプレビューにしか使わないので、画面の大きさで受け取る。
            // 自動のままだと、48MP・24MP の形式では大きなコマが毎回届いて重い。録るコマになるビデオでは、元の大きさのまま
            // https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput/deliverspreviewsizedoutputbuffers
            let previewOnly = c.mode == .photo || monitorOnly
            if lut.videoOutput.automaticallyConfiguresOutputBufferDimensions {
                lut.videoOutput.automaticallyConfiguresOutputBufferDimensions = false
            }
            if lut.videoOutput.deliversPreviewSizedOutputBuffers != previewOnly {
                lut.videoOutput.deliversPreviewSizedOutputBuffers = previewOnly
            }
        } else if session.outputs.contains(lut.videoOutput) {
            session.removeOutput(lut.videoOutput)
        }
        // 前のカメラの左右（F37）：写真・ビデオ・LUT と写りのコマ・タイムラプスを、設定に合わせてそろえる。
        // 自動（automaticallyAdjustsVideoMirroring）に任せず、毎回はっきり決める。プレビュー（と確認の表示）はいつも鏡のまま
        applyMirroring(front: device?.position == .front && c.mirrorFront)
        // レンズの歪み補正（F37）。対応するカメラだけ
        if let device { applyDistortionCorrection(device, on: c.distortionCorrection) }
        // ポートレートのプレビューのボケ（F19）：レンズを選んでいるあいだだけ、粗い奥行きの出力をつなぐ。
        // つなげない機種・重くてやめたあとは、つながない（プレビューにはボケを出さず、画面の文でそう伝える）
        var liveDepth = false
        // プレビューのボケをやめたのは、そのポートレートのカメラのあいだだけ（ポートレートを出た・カメラを替えたら試し直す。D10）
        let bokehKey = portrait ? device?.uniqueID : nil
        if bokehKey != liveBokehDevice {
            liveBokehStopped = nil
            liveBokehDevice = bokehKey
        }
        if c.previewDepth && portrait && wantsLUT && liveBokehStopped == nil {
            if !session.outputs.contains(depthOutput), session.canAddOutput(depthOutput) {
                depthOutput.isFilteringEnabled = true
                depthOutput.alwaysDiscardsLateDepthData = true
                depthOutput.setDelegate(lut, callbackQueue: lut.queue)
                session.addOutput(depthOutput)
            }
            if let dc = depthOutput.connection(with: .depthData), session.outputs.contains(depthOutput) {
                // コマと同じ向き・同じ左右で受け取る。回せないときは、読むときに回す
                let vc = lut.videoOutput.connection(with: .video)
                let rotated = dc.isVideoRotationAngleSupported(uprightAngle)
                if rotated { dc.videoRotationAngle = uprightAngle }
                if dc.isVideoMirroringSupported {
                    dc.automaticallyAdjustsVideoMirroring = false
                    dc.isVideoMirrored = vc?.isVideoMirrored ?? false
                }
                lut.setLive(on: true, rotate: !rotated)
                liveDepth = true
            }
        } else if session.outputs.contains(depthOutput) {
            session.removeOutput(depthOutput)
        }
        if !liveDepth { lut.setLive(on: false) }
        state.bokehPreview = liveDepth ? .none : (c.previewDepth && portrait ? liveBokehStopped ?? .none : .none)
        if wantsLUT && c.mode == .video && !monitorOnly {
            if !session.outputs.contains(lut.audioOutput), session.canAddOutput(lut.audioOutput) {
                session.addOutput(lut.audioOutput)
            }
        } else if session.outputs.contains(lut.audioOutput) {
            session.removeOutput(lut.audioOutput)
        }
        if c.mode == .video && !wantTimelapse {
            if c.noAudio {
                detachAudio()
            } else {
                attachAudioIfAllowed()
                // 風の音を減らすのは、録り方（多チャンネルかどうか）で効き方が変わるので、録り方を決めてから当てる（B5）
                setMicChannels(c)
                setWindNoise(c.windNoise)
            }
        } else {
            detachAudio()
        }
        // 確認の表示（F25）：プレビュー用のコマを別の出力で受け取る（記録には写さない）。つなげない構成では出さず、画面で理由を出す
        var assistOn = false
        if c.assist && c.pro && (c.mode == .photo || c.mode == .video) && !wantCinematic {
            if !session.outputs.contains(assist.output), session.canAddOutput(assist.output) {
                session.addOutput(assist.output)
            }
            if session.outputs.contains(assist.output), let conn = assist.output.connection(with: .video) {
                assist.output.automaticallyConfiguresOutputBufferDimensions = false
                assist.output.deliversPreviewSizedOutputBuffers = true
                // 縦持ちの向きで受け取る。回せないときは解析のときに回す
                let upright = conn.isVideoRotationAngleSupported(uprightAngle)
                if upright { conn.videoRotationAngle = uprightAngle }
                // プレビューと同じ左右（前面は鏡のように）
                if conn.isVideoMirroringSupported {
                    conn.automaticallyAdjustsVideoMirroring = false
                    conn.isVideoMirrored = device?.position == .front
                }
                assist.setRotate(!upright)
                assistOn = true
            }
        } else if session.outputs.contains(assist.output) {
            session.removeOutput(assist.output)
        }
        assist.setRunning(assistOn)
        lutMonitor = monitorOnly && session.outputs.contains(movieOutput)
        // 表示だけの LUT をつなげなかった（記録は Log のまま、プレビューは LUT なし）。画面で理由を出す
        state.lutMonitorFailed = monitorOnly && !(session.outputs.contains(movieOutput) && session.outputs.contains(lut.videoOutput))
        state.lutMonitor = monitorOnly && !state.lutMonitorFailed
        state.pro.assistAttached = assistOn
        state.pro.assistFailed = c.assist && c.pro && !assistOn
        // ビデオは色（SDR／HDR）をこちらで決める。写真はセッションに任せる
        session.automaticallyConfiguresCaptureDeviceForWideColor = c.mode == .photo
        let usesPreset = (c.mode == .photo && photoRes == nil && !portrait48) || c.mode == .document
        if usesPreset, session.canSetSessionPreset(.photo) {
            session.sessionPreset = .photo
        }
        // フォーマット（と fps・色）も同じ組み直しの中で変える。
        // 組み直しを確定してからフォーマットを変えると、セッションがもう一度組み直され、
        // 写真とビデオの切り替えでプレビューが 2 回止まる（かくつく）ため
        guard let device else {
            session.commitConfiguration()
            return
        }
        // プロのレンズ 1 本の 48MP は、超広角とメインの付け替え（in48）をしない（レンズはプロのレンズの選び方で替える）
        let isMain48 = c.mode == .photo && photoRes == .mp48 && proDevice == nil
        in48 = isMain48
        proBase = proDevice != nil && device.uniqueID == proDevice?.uniqueID ? proStop?.zoom : nil
        zoomLocked = c.mode == .video && c.video.kind == .spatial

        // フォーマットと写真の寸法
        var photoDims: CMVideoDimensions?
        switch c.mode {
        case .photo, .document:
            if c.mode == .photo, let r = photoRes, let fmt = Self.format(of: device, photo: r.dimensions) {
                setActiveFormat(fmt, duration: nil, colorSpace: nil)
                photoDims = r.dimensions
            } else if portrait48, let format48, device == portraitTarget {
                setActiveFormat(format48, duration: nil, colorSpace: nil)
                photoDims = PhotoResolution.mp48.dimensions
            } else {
                portrait48 = false
                photoRes = nil
            }
            // レンズの汚れの検出（F38）は、フォーマットを決めたのと同じ組み直しの中で（有効にすると組み直しが長くかかるため）
            applySmudgeDetection(device, want: c.smudgeDetection)
            // ポートレート（F19）の奥行きも同じ組み直しの中で有効にする（あとで別に組み直すと、プレビューがもう一度止まる。D5）。
            // 使える倍率に入れてから。ここで有効にならなければ、確定のあとでもう一度確かめる（下の「奥行きを一緒に取る」）
            if portrait, photoOutput.isDepthDataDeliverySupported, !photoOutput.isDepthDataDeliveryEnabled {
                snapDepthZoom(device)
                photoOutput.isDepthDataDeliveryEnabled = true
            }
            session.commitConfiguration()
            // 選んだマイクでビデオを撮っていた（アプリが音声を受け持って有効にしていた）なら、マイクを外したあとでやめる（B6）
            if manualAudioActive {
                manualAudioActive = false
                if let why = MicRouter.release() { announce(why) }
            }
            if photoDims == nil {
                // 機種の標準：Phase 0 で無音を確かめた 12MP（4032×3024）以下で一番大きいもの。
                // プリセットで決まるフォーマットは確定のあとで読む
                let dims = device.activeFormat.supportedMaxPhotoDimensions
                photoDims = dims.first { $0.width == 4032 && $0.height == 3024 }
                    ?? dims.filter { Int($0.width) * Int($0.height) <= 4032 * 3024 }.max { Self.pixels($0) < Self.pixels($1) }
                    ?? dims.first
            }
            state.videoOptions = []
            state.video = nil
            if SilentFallback.framesOnly { useFrameStillFormat(device) }
        case .video:
            var spec: VideoSpec?
            var normalOptions: [VideoSpec]?
            switch c.video.kind {
            case .slow:
                if let fmt = Self.slowFormat(device) {
                    setActiveFormat(fmt, duration: VideoSpec.slow.frameDuration, colorSpace: Self.sdrSpace(fmt))
                    spec = .slow
                }
                state.videoOptions = []
            case .spatial:
                if let fmt = Self.spatialFormat(device) {
                    setActiveFormat(fmt, duration: VideoSpec.spatial.frameDuration, colorSpace: nil)
                    spec = .spatial
                }
                state.videoOptions = []
            case .cinematic:
                let options = VideoResolution.allCases.filter { Self.cinematicFormat(device, $0) != nil }.map(VideoSpec.cinematic)
                if let s = options.first(where: { $0.resolution == c.video.resolution }) ?? options.last,
                   let fmt = Self.cinematicFormat(device, s.resolution) {
                    setActiveFormat(fmt, duration: s.frameDuration, colorSpace: Self.sdrSpace(fmt))
                    spec = s
                }
                state.videoOptions = options
            case .normal:
                // HEVC が使えるかは、HEVC で記録できるフォーマット（8bit／x420）にしてから確かめる
                // プロ（F33・F36）では細かいフレームレートと全面 4:3 も探す
                let options = Self.videoOptions(for: device, hevc: true, proRes: !proResUnsupported, pro: c.pro)
                spec = Self.nearest(c.video, in: options)
                if let s = spec, let fmt = Self.videoFormat(device, s) {
                    let space: AVCaptureColorSpace = s.log ? .appleLog : s.hdr ? .HLG_BT2020 : Self.sdrSpace(fmt)
                    setActiveFormat(fmt, duration: s.frameDuration, colorSpace: space)
                }
                normalOptions = options
            case .timelapse:
                // タイムラプス（F33）：選んだ解像度の SDR・30fps のフォーマットでコマを受け取る
                let options = Self.videoOptions(for: device, hevc: true, proRes: false, pro: false)
                    .filter { $0.fps == VideoSpec.timelapseFps && !$0.hdr && !$0.log }
                let want = VideoSpec(resolution: c.video.resolution, fps: VideoSpec.timelapseFps, hdr: false)
                if let s = Self.nearest(want, in: options), let fmt = Self.videoFormat(device, s) {
                    setActiveFormat(fmt, duration: s.frameDuration, colorSpace: Self.sdrSpace(fmt))
                    var t = s
                    t.kind = .timelapse
                    spec = t
                }
                state.videoOptions = options.map { var t = $0; t.kind = .timelapse; return t }
            }
            applySmudgeDetection(device, want: c.smudgeDetection)
            session.commitConfiguration()
            if let options = normalOptions {
                // 記録できる形式は、フォーマットを確定したあとで読む
                let hevc = movieOutput.availableVideoCodecTypes.contains(.hevc)
                state.videoOptions = hevc ? options : options.filter { !$0.hdr }
            }
            state.video = spec
            if wantCinematic {
                // フォーマットを決めたあとで、この構成で本当に使えるかを確かめてから有効にする。
                // 使えなければ、このカメラでは選べなくしてふつうのビデオで組み直す（ボケなしをシネマティックと偽らない）
                if spec != nil, enableCinematic() {
                    cinematicOn = true
                    applyAperture()
                } else {
                    cinematicFallback(c, zoom: zoom, device: device)
                    return
                }
            }
            // 録画中の静止画：このフォーマットで出せる一番大きい寸法（Phase 0 では 4K 録画中に約 10MP）
            photoDims = device.activeFormat.supportedMaxPhotoDimensions.max { Self.pixels($0) < Self.pixels($1) }
            state.videoWidth = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription).width
            state.videoHeight = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription).height
            state.pro.codecs = []
            state.pro.proResKinds = []
            state.pro.codec = nil
            state.pro.proResKind = nil
            state.pro.bitrateSettable = false
            state.pro.bitrate = nil
            if let conn = movieOutput.connection(with: .video) {
                let codecs = movieOutput.availableVideoCodecTypes
                // プロ（F33）：記録できる形式と ProRes の種類。ProRes は 4K 30・1080p 60 まで（4K 60 の ProRes は本体への記録で落ちた。Phase 0 の T7g1）
                let proResOK = spec.map { $0.resolution == .hd ? $0.rate < 61 : $0.rate < 31 } ?? false
                let kinds = proResOK ? ProResKind.allCases.filter { codecs.contains($0.codec) } : []
                // H.264 は SDR で、4K（と全面 4:3）は 60fps まで（それより速いと H.264 の決まりを超える。B14）
                let h264OK = codecs.contains(.h264) && spec?.hdr != true && spec?.log != true
                    && !(spec.map { $0.resolution != .hd && $0.rate > 61 } ?? false)
                if c.pro, spec?.kind == .normal {
                    var list: [VideoCodecChoice] = []
                    if codecs.contains(.hevc) { list.append(.hevc) }
                    // HDR は HEVC だけ
                    if h264OK { list.append(.h264) }
                    if !kinds.isEmpty && spec?.hdr != true { list.append(.prores) }
                    state.pro.codecs = list
                    state.pro.proResKinds = kinds
                }
                if spec?.log == true {
                    // Apple Log は ProRes でしか記録できない（Phase 0 の T7g3）。プロでは選んだ種類（記録できなければ 422 HQ・422 の順）
                    let wanted = c.pro && kinds.contains(c.proRes) ? [c.proRes.codec] : []
                    guard let pr = (wanted + [AVVideoCodecType.proRes422HQ, .proRes422]).first(where: { codecs.contains($0) }) else {
                        proResUnsupported = true
                        reconfigure(c, zoom: zoom)
                        return
                    }
                    movieOutput.setOutputSettings([AVVideoCodecKey: pr], for: conn)
                    state.pro.codec = .prores
                    state.pro.proResKind = ProResKind.allCases.first { $0.codec == pr }
                } else if c.pro, spec?.kind == .normal, c.codec == .prores, spec?.hdr != true, kinds.contains(c.proRes) {
                    movieOutput.setOutputSettings([AVVideoCodecKey: c.proRes.codec], for: conn)
                    state.pro.codec = .prores
                    state.pro.proResKind = c.proRes
                } else if c.pro, spec?.kind == .normal, c.codec == .h264, h264OK {
                    applyCompressed(.h264, c, spec, conn)
                    state.pro.codec = .h264
                } else if codecs.contains(.hevc) {
                    if c.pro, spec?.kind == .normal {
                        applyCompressed(.hevc, c, spec, conn)
                    } else {
                        movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
                    }
                    state.pro.codec = .hevc
                } else if spec?.hdr == true {
                    // HDR は HEVC で記録する。HEVC が使えないなら HDR をやめて組み直す（SDR を HDR と偽らない）
                    var sdr = c
                    sdr.video.hdr = false
                    config = sdr
                    reconfigure(sdr, zoom: zoom)
                    return
                }
                // ProRes を本体に録るとき（F60）は ProRes 用の領域を使う。使えるかは記録の形式で変わるので、形式を決めたすぐあとで当てる
                // （録り始める直前に組み直すと、録画の開始が遅れてプレビューも止まる。B3）
                applyProVideoStorage(proRes: state.pro.codec == .prores)
                if spec?.kind == .spatial {
                    // 手ぶれ補正を cinematicExtendedEnhanced にすると空間ビデオを記録できるようになる（Phase 0 の T7h）
                    if conn.isVideoStabilizationSupported {
                        conn.preferredVideoStabilizationMode = .cinematicExtendedEnhanced
                    }
                } else if conn.isVideoStabilizationSupported {
                    conn.preferredVideoStabilizationMode = stabilizationMode(c)
                }
            }
            let wantSpatial = spec?.kind == .spatial
            if wantSpatial && !movieOutput.isSpatialVideoCaptureSupported {
                spatialUnsupported = true
                state.spatialAvailable = false
                var normal = c
                normal.video = VideoSpec(resolution: .hd, fps: 30, hdr: false)
                config = normal
                reconfigure(normal, zoom: zoom)
                return
            }
            if movieOutput.isSpatialVideoCaptureSupported, movieOutput.isSpatialVideoCaptureEnabled != wantSpatial {
                movieOutput.isSpatialVideoCaptureEnabled = wantSpatial
            }
        }

        // レンズの汚れの検出（F38）：プリセットで決まるフォーマットは確定のあとで分かるので、そこで合っていなければもう一度だけ当てる
        if smudgeNeedsChange(device, want: c.smudgeDetection) {
            session.beginConfiguration()
            applySmudgeDetection(device, want: c.smudgeDetection)
            session.commitConfiguration()
        }
        state.smudgeDetectionAvailable = device.activeFormat.isCameraLensSmudgeDetectionSupported
        observeSmudge(device)

        // 音の記録の設定（F35）
        audioRecord = c.mode == .video && c.pro && state.video?.kind == .normal ? c.audio : nil
        state.pro.audioSettable = applyAudioSettings()
        // 手ぶれ補正の強さ（F33）：プロのふつうのビデオで、フォーマットが対応する方式だけ
        if c.mode == .video, c.pro, state.video?.kind == .normal {
            state.pro.stabilizations = StabilizationChoice.allCases.filter { $0.mode(in: device.activeFormat) != nil }
            state.pro.stabilization = c.stabilization.flatMap { $0.mode(in: device.activeFormat) != nil ? $0 : nil }
        } else {
            state.pro.stabilizations = []
            state.pro.stabilization = nil
        }
        // タイムラプス（F33）：コマにも手ぶれ補正を掛ける（撮る間隔が長いので、ふつうのビデオと同じ auto）
        if session.outputs.contains(timelapse.output), let conn = timelapse.output.connection(with: .video), conn.isVideoStabilizationSupported {
            conn.preferredVideoStabilizationMode = .auto
        }
        // 手ぶれ補正：LUT・写り・シネマティックの録画（lut.videoOutput のコマを記録する）にも、MovieFileOutput と同じ決まりで掛ける
        // （空間ビデオは cinematicExtendedEnhanced、ほかのビデオは auto。プロで強さを選んでいればそれ）。
        // 写真・書類ではこのコマはプレビューだけに使うので、撮る写真と画角を合わせるため掛けない
        if session.outputs.contains(lut.videoOutput), let conn = lut.videoOutput.connection(with: .video), conn.isVideoStabilizationSupported {
            let mode: AVCaptureVideoStabilizationMode
            if c.mode != .video {
                mode = .off
            } else if state.video?.kind == .spatial {
                mode = .cinematicExtendedEnhanced
            } else {
                mode = stabilizationMode(c)
            }
            if conn.preferredVideoStabilizationMode != mode { conn.preferredVideoStabilizationMode = mode }
        }
        // カメラのプレビューは前面で鏡のように映る。受け取るコマが反転していなければ、重ねる画面のほうを反転して合わせる
        let dataMirrored = lut.videoOutput.connection(with: .video)?.isVideoMirrored ?? false
        lut.presenter.set(mirrored: (device.position == .front) != dataMirrored)
        // 動いているあいだに変えると、もう一度組み直しが起きてプレビューが止まる（Apple の説明）ので、違うときだけ変える
        // https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/maxphotoqualityprioritization
        // https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/maxphotodimensions
        if photoOutput.maxPhotoQualityPrioritization != .quality { photoOutput.maxPhotoQualityPrioritization = .quality }
        if let photoDims, session.outputs.contains(photoOutput), device.activeFormat.supportedMaxPhotoDimensions.contains(where: { $0.width == photoDims.width && $0.height == photoDims.height }) {
            let now = photoOutput.maxPhotoDimensions
            if now.width != photoDims.width || now.height != photoDims.height { photoOutput.maxPhotoDimensions = photoDims }
        }
        // Apple ProRAW（F13）。対応はフォーマットで変わるので、フォーマットを決めたあとで確かめる
        let rawSupported = c.mode == .photo && !portrait && photoOutput.isAppleProRAWSupported
        if photoOutput.isAppleProRAWEnabled != (c.raw && rawSupported) {
            photoOutput.isAppleProRAWEnabled = c.raw && rawSupported
        }
        state.rawAvailable = rawSupported
        state.raw = photoOutput.isAppleProRAWEnabled
        // RAW（合成なし。F26）：プロのレンズ 1 本で、ProRAW を使わないときだけ Bayer の形式を探す。
        // 形式があるかは標準の大きさのフォーマットで覚えておき、48MP のあいだも選べるかを出す
        bayerType = nil
        if c.mode == .photo, proBase != nil, !photoOutput.isAppleProRAWEnabled {
            let found = photoOutput.availableRawPhotoPixelFormatTypes.first { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
            if photoRes == nil { bayerByDevice[device.uniqueID] = found != nil }
            if c.bayer { bayerType = found }
            state.pro.bayerAvailable = bayerByDevice[device.uniqueID] ?? false
        } else {
            state.pro.bayerAvailable = false
        }
        state.pro.bayer = bayerType != nil
        if c.bayer && c.mode == .photo && proBase != nil && bayerType == nil && !photoOutput.isAppleProRAWEnabled {
            if bayerNoteDevice != device.uniqueID { announce("このレンズでは Bayer RAW を撮れません。HEIF で撮ります") }
            bayerNoteDevice = device.uniqueID
        } else {
            bayerNoteDevice = nil
        }
        // ブラケット（F27）。0 は撮れない
        state.pro.bracketMax = c.mode == .photo && proBase != nil ? photoOutput.maxBracketedCapturePhotoCount : 0
        // 24MP は後から仕上げる方式にしないと 24MP で返らない（docs/03 §2.2.2 の注）。
        // その方式が使えない構成なら 24MP を選べなくして組み直す（12MP を 24MP と偽らない）
        if photoRes == .mp24 {
            if photoOutput.isAutoDeferredPhotoDeliverySupported {
                photoOutput.isAutoDeferredPhotoDeliveryEnabled = true
            } else {
                deferredUnsupported = true
                reconfigure(c, zoom: zoom)
                return
            }
        }

        // ポートレートの 48MP：フォーマットを決めたあとで、48MP の寸法と奥行きの両方が本当に使えるかを確かめる。
        // どちらかが使えないなら、このカメラでは 48MP を選べなくして標準の大きさで組み直す（奥行きなしの 48MP をポートレートと偽らない）
        if portrait48 {
            let got = photoOutput.maxPhotoDimensions
            let dims = PhotoResolution.mp48.dimensions
            if !photoOutput.isDepthDataDeliverySupported || got.width != dims.width || got.height != dims.height {
                portrait48Unsupported.insert(device.uniqueID)
                reconfigure(c, zoom: zoom)
                return
            }
        }
        // ポートレート（F19）：奥行きを一緒に取る。使える倍率が決まっているので、先に倍率をその中に入れてから有効にする
        depthZoom = []
        if portrait, photoOutput.isDepthDataDeliverySupported {
            let ranges = device.activeFormat.supportedVideoZoomRangesForDepthDataDelivery
            snapDepthZoom(device)
            // 組み直しの中で有効にできなかったとき（確定してから対応が分かる構成）だけ、ここで有効にする
            if !photoOutput.isDepthDataDeliveryEnabled {
                session.beginConfiguration()
                photoOutput.isDepthDataDeliveryEnabled = true
                session.commitConfiguration()
            }
            if photoOutput.isDepthDataDeliveryEnabled { depthZoom = ranges }
        }
        // 後ろのレンズ全部で同時（F55）：まとめたカメラ（機種の標準の大きさ・写真のプリセット）で、写真の出力がレンズごとの写真も出すようにする。
        // 有効にすると組み直しが長くかかる（Apple の説明）ので、変わるときだけ当てる。対応するかはプリセットとフォーマットで決まるので確定のあとで読む。
        // https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isvirtualdeviceconstituentphotodeliveryenabled
        let wantAllLenses = c.allLenses && c.mode == .photo && !portrait && photoRes == nil && device.position == .back
            && device.isVirtualDevice && session.outputs.contains(photoOutput)
        let allLensesOK = wantAllLenses && photoOutput.isVirtualDeviceConstituentPhotoDeliverySupported
        if photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled != allLensesOK {
            session.beginConfiguration()
            photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled = allLensesOK
            session.commitConfiguration()
        }
        // 出せなかったら、この機種では選べなくする（画面がふつうの 1 枚に戻して知らせる。1 枚をレンズごとと偽らない）
        if wantAllLenses && !photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled { allLensesUnsupported = true }
        state.allLensesAvailable = !allLensesUnsupported && (virtualBack()?.constituentDevices.count ?? 0) >= 2
        state.allLenses = photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled
        state.allLensesCount = state.allLenses ? device.constituentDevices.count : 0
        // 連写を速く（F57）：連写を選んでいるときだけ、撮影中の写真の仕上げと重ねて次を撮れるようにし（responsive capture）、
        // 続けて撮っているあいだは写真の出力が速さを優先する（fast capture prioritization）。対応は構成で変わるので確定のあとで読む。
        // fast capture prioritization は responsive capture を有効にしてから読む（順に当てる）。
        // https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isresponsivecaptureenabled
        // https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isfastcaptureprioritizationenabled
        let wantFast = c.fastBurst && c.mode == .photo && !portrait && session.outputs.contains(photoOutput)
        let responsive = wantFast && photoOutput.isResponsiveCaptureSupported
        if photoOutput.isResponsiveCaptureEnabled != responsive {
            session.beginConfiguration()
            photoOutput.isResponsiveCaptureEnabled = responsive
            session.commitConfiguration()
        }
        let fast = photoOutput.isResponsiveCaptureEnabled && photoOutput.isFastCapturePrioritizationSupported
        if photoOutput.isFastCapturePrioritizationEnabled != fast {
            session.beginConfiguration()
            photoOutput.isFastCapturePrioritizationEnabled = fast
            session.commitConfiguration()
        }
        state.fastBurst = photoOutput.isResponsiveCaptureEnabled && photoOutput.isFastCapturePrioritizationEnabled
        // 超広角の顔のゆがみ補正（F57）：対応するときだけ有効にする（組み直しが長くかかるので変わるときだけ）。
        // カメラやフォーマットが変わると false に戻ることがあるので、組み直すたびに確定のあとで当て直す。
        // 1 枚ごとの AVCapturePhotoSettings.isAutoContentAwareDistortionCorrectionEnabled は capturePhoto で付ける
        // https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/iscontentawaredistortioncorrectionenabled
        let contentAwareSupported = c.mode == .photo && session.outputs.contains(photoOutput) && photoOutput.isContentAwareDistortionCorrectionSupported
        if contentAwareSupported { contentAwareSeen = true }
        let contentAware = c.contentAwareDistortion && contentAwareSupported
        if photoOutput.isContentAwareDistortionCorrectionEnabled != contentAware {
            session.beginConfiguration()
            photoOutput.isContentAwareDistortionCorrectionEnabled = contentAware
            session.commitConfiguration()
        }
        state.contentAwareAvailable = contentAwareSeen
        state.contentAware = photoOutput.isContentAwareDistortionCorrectionEnabled
        applyLowLightVideo(c, device: device)
        applyLensSwitching(c, device: device)
        // 録画中で後回しにした ProRes 用の領域の戻し（F60・B2）
        replenishIfIdle()
        // あとからピント直し（F61）：シネマティックを有効にしたあとで、MovieFileOutput がピントの情報を書けるかを読み、自動に任せず必ず書くようにする。
        // 書けない構成なら、この機種では選べなくして、ぼかしたコマを書く今までの録り方で組み直す（情報なしをピント直しと偽らない）。
        // 自動（既定）を外してから当てる（自動のまま当てると例外。Apple の説明）
        // https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/iscinematicvideometadatacaptureenabled
        // https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/automaticallyadjustscinematicvideometadatacaptureenabled
        if cinematicOn && wantRefocus && session.outputs.contains(movieOutput) {
            if movieOutput.isCinematicVideoMetadataCaptureSupported {
                if movieOutput.automaticallyAdjustsCinematicVideoMetadataCaptureEnabled || !movieOutput.isCinematicVideoMetadataCaptureEnabled {
                    session.beginConfiguration()
                    movieOutput.automaticallyAdjustsCinematicVideoMetadataCaptureEnabled = false
                    movieOutput.isCinematicVideoMetadataCaptureEnabled = true
                    session.commitConfiguration()
                }
            }
            if !movieOutput.isCinematicVideoMetadataCaptureEnabled {
                cinematicRefocusUnsupported.insert(device.uniqueID)
                reconfigure(c, zoom: zoom)
                return
            }
        } else if session.outputs.contains(movieOutput), !movieOutput.automaticallyAdjustsCinematicVideoMetadataCaptureEnabled {
            // ほかの録画ではカメラの既定（自動）に戻す
            session.beginConfiguration()
            movieOutput.automaticallyAdjustsCinematicVideoMetadataCaptureEnabled = true
            session.commitConfiguration()
        }
        state.cinematicRefocus = cinematicOn && wantRefocus && movieOutput.isCinematicVideoMetadataCaptureEnabled
        state.cinematicRefocusAvailable = !cinematicRefocusUnsupported.contains(device.uniqueID)
        // 組み直しの途中（あとから当てた出力・フォーマットの確認）でシネマティックが切れていないかを最後に確かめる。
        // 切れていたら、ボケなしをシネマティックと偽らずにふつうのビデオへ（D4）
        if cinematicOn, let input, !input.isCinematicVideoCaptureEnabled {
            cinematicOn = false
            cinematicFallback(c, zoom: zoom, device: device)
            return
        }
        state.cinematic = cinematicOn
        if !cinematicOn { state.cinematicAperture = nil }
        // 反対側のカメラでも同じ撮り方ができるか（D3）
        if portrait {
            state.flipAvailable = (device.position == .front ? depthBack() : depthFront()) != nil
        } else if cinematicOn {
            state.flipAvailable = cinematicCamera(front: device.position != .front) != nil
        } else {
            state.flipAvailable = true
        }
        state.portrait = portrait
        state.portrait48 = portrait && portrait48
        state.depth = portrait && photoOutput.isDepthDataDeliveryEnabled

        if c.mode == .document, let conn = dataOutput.connection(with: .video) {
            // 縦持ちの向きでフレームを受け取る（検出した四隅をそのままプレビューと写真に重ねられる）
            let upright = conn.isVideoRotationAngleSupported(uprightAngle)
            if upright { conn.videoRotationAngle = uprightAngle }
            detector.setUpright(upright)
        }

        state.nightReady = wantNight && session.outputs.contains(night.output) && night.output.connection(with: .video) != nil
        state.bestShotReady = wantBestShot && session.outputs.contains(bestShot.output) && bestShot.output.connection(with: .video) != nil
        state.panoramaReady = wantPanorama && session.outputs.contains(panorama.output) && panorama.output.connection(with: .video) != nil
        if state.bestShotReady { applyBestShotAngle() }
        // 熱いあいだに組み直したときも、解析の出力は止めたままにする（C10）
        if state.hot { setAnalysisPaused(true) }
        // 受け取るコマの大きさ。出力の設定に出ていなければフォーマットの寸法（元の大きさで受け取る設定にしているため）
        // ベストショット（F44）も同じ大きさのコマから 1 枚を選ぶ（長い辺 4032 まで）
        if state.nightReady || state.bestShotReady {
            let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            let size = (state.nightReady ? night.frameSize : nil) ?? NightStacker.capped(width: Int(dims.width), height: Int(dims.height))
            state.nightWidth = max(size.width, size.height)
            state.nightHeight = min(size.width, size.height)
        } else {
            state.nightWidth = 0
            state.nightHeight = 0
        }
        let actual = photoOutput.maxPhotoDimensions
        state.photoWidth = actual.width
        state.photoHeight = actual.height
        state.photoResolution = c.mode == .photo ? photoRes : nil
        state.stage48 = stage48Now
        if past48, !told48 {
            told48 = true
            announce("この倍率は 48MP で撮れないので、12MP で撮ります")
        }
        state.ultraWideIn48 = ultraWide48Available()
        state.telephotoZoom = telephotoDisplayZoom()
        state.front = device.position == .front
        state.locked = false
        state.exposureBias = 0
        state.torchOn = false
        // 明るさの補正はおまかせで ±2、プロで ±3（F33）
        let biasLimit: Float = c.pro && (c.mode == .photo || c.mode == .video) ? 3 : 2
        state.minBias = max(device.minExposureTargetBias, -biasLimit)
        state.maxBias = min(device.maxExposureTargetBias, biasLimit)
        state.torchAvailable = device.hasTorch

        if let proBase {
            displayScale = proBase
        } else if isMain48 {
            displayScale = device.deviceType == .builtInUltraWideCamera ? 1 / (ultraToMainRatio() ?? 1) : 1
        } else {
            displayScale = Double(device.displayVideoZoomFactorMultiplier)
        }
        state.zoomScale = displayScale
        state.pro.on = c.pro && (c.mode == .photo || c.mode == .video)
        state.pro.lens = proBase != nil ? proStop?.lens : nil
        state.pro.lenses = proBase != nil ? proStops : []
        state.pro.photo48Available = proBase != nil && Self.format(of: device, photo: PhotoResolution.mp48.dimensions) != nil
        if SilentFallback.framesOnly {
            // 無音の備え（F69）：写真の出力に頼る形式は出さない。写真の大きさは受け取るコマの大きさ（長い辺 4032 まで）
            state.rawAvailable = false
            state.raw = false
            state.pro.bayerAvailable = false
            state.pro.bayer = false
            state.pro.bracketMax = 0
            state.pro.photo48Available = false
            state.allLensesAvailable = false
            state.allLenses = false
            state.allLensesCount = 0
            state.frameStill = session.outputs.contains(frameStill.output)
            let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            let size = FrameStill.capped(width: Int(max(dims.width, dims.height)), height: Int(min(dims.width, dims.height)))
            state.photoWidth = Int32(size.width)
            state.photoHeight = Int32(size.height)
        }
        configureZoomRange()
        resetFocus()
        carryManual(c, device: device)
        applyTracking(c, device: device)
        configureControls(c, device: device)
        observeSubjectArea()
        observePressure()
        makeRotationCoordinator()
        applyZoom(display: zoom, ramp: false, allowSwitch: false)
        if wantTorch { applyTorch(true) }
    }

    /// 奥行きを取れる倍率の中に、いまの倍率を入れる（ポートレート。F19）
    private func snapDepthZoom(_ device: AVCaptureDevice) {
        let ranges = device.activeFormat.supportedVideoZoomRangesForDepthDataDelivery
        guard !ranges.isEmpty else { return }
        let snapped = Self.snap(device.videoZoomFactor, to: ranges)
        if snapped != device.videoZoomFactor, (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = snapped
            device.unlockForConfiguration()
        }
    }

    /// シネマティックを有効にできなかった：このカメラでは選べなくして、ふつうのビデオで組み直す（キューの上で）
    private func cinematicFallback(_ c: CaptureConfig, zoom: Double, device: AVCaptureDevice) {
        cinematicUnsupported.insert(device.uniqueID)
        var normal = c
        normal.video = VideoSpec(resolution: c.video.resolution, fps: VideoSpec.cinematicFps, hdr: false)
        config = normal
        reconfigure(normal, zoom: zoom)
        // 反対側のカメラが使えても cinematicAvailable は true のままなので、画面に戻すための合図を別に立てる
        state.cinematicFailed = true
    }

    /// シネマティックビデオを有効にする（キューの上で）。有効にできたら true。
    /// 使える倍率が決まっているので、先に倍率をその中に入れる
    private func enableCinematic() -> Bool {
        guard let device, let input, device.activeFormat.isCinematicVideoCaptureSupported else { return false }
        let fmt = device.activeFormat
        let low = fmt.videoMinZoomFactorForCinematicVideo
        let high = fmt.videoMaxZoomFactorForCinematicVideo
        guard low <= high else { return false }
        let range = low...high
        if !range.contains(device.videoZoomFactor) {
            guard (try? device.lockForConfiguration()) != nil else { return false }
            device.videoZoomFactor = min(max(device.videoZoomFactor, low), high)
            device.unlockForConfiguration()
        }
        guard input.isCinematicVideoCaptureSupported else { return false }
        session.beginConfiguration()
        input.isCinematicVideoCaptureEnabled = true
        // 顔・体・犬猫の枠（F63）でメタデータの出力をつないでいるときは、同じ組み直しの中で、カメラが決めた種類にする（ほかの種類では例外。Apple の説明）
        // https://developer.apple.com/documentation/avfoundation/avcapturemetadataoutput/requiredmetadataobjecttypesforcinematicvideocapture
        if session.outputs.contains(metadataOutput) {
            metadataOutput.metadataObjectTypes = metadataOutput.requiredMetadataObjectTypesForCinematicVideoCapture
        }
        session.commitConfiguration()
        guard input.isCinematicVideoCaptureEnabled else { return false }
        cinematicZoom = range
        return true
    }

    /// シネマティックビデオのボケの量（絞り値）を当てる。録画中は変えられない（変えると例外。Apple の説明）
    private func applyAperture() {
        guard cinematicOn, !isRecording, let device, let input else { return }
        let fmt = device.activeFormat
        // 最小が 0 の機種では変えられない（設定すると例外。Apple の説明）。機種の標準のまま使う
        guard fmt.minSimulatedAperture > 0, fmt.minSimulatedAperture <= fmt.maxSimulatedAperture else {
            state.cinematicAperture = nil
            return
        }
        let want = wantedAperture.map { Float($0) } ?? fmt.defaultSimulatedAperture
        let value = min(max(want, fmt.minSimulatedAperture), fmt.maxSimulatedAperture)
        if input.simulatedAperture != value { input.simulatedAperture = value }
        state.cinematicAperture = Double(input.simulatedAperture)
    }

    /// シネマティックビデオのボケの量を、選んだレンズの絞り値から決める（nil は機種の標準）。録画中は次の録画から効く
    func setCinematicAperture(_ fNumber: Double?) {
        queue.async {
            guard self.wantedAperture != fNumber else { return }
            self.wantedAperture = fNumber
            guard self.cinematicOn, !self.isRecording else { return }
            self.applyAperture()
            self.publish()
        }
    }

    private func setActiveFormat(_ fmt: AVCaptureDevice.Format, duration: CMTime?, colorSpace: AVCaptureColorSpace?) {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if device.activeFormat != fmt { device.activeFormat = fmt }
            // フレームレートの自動（F59）が有効なまま最短・最長の間隔を当てると例外になる（Apple の説明）ので、先に外す。
            // 要る構成なら applyLowLightVideo がフォーマットを決めたあとで当て直す
            if duration != nil, device.isAutoVideoFrameRateEnabled { device.isAutoVideoFrameRateEnabled = false }
            if let d = duration {
                // 最短 ≦ 最長 を崩さない順に設定する（遅くするときは最長から、速くするときは最短から）
                if CMTimeCompare(d, device.activeVideoMaxFrameDuration) > 0 {
                    device.activeVideoMaxFrameDuration = d
                    device.activeVideoMinFrameDuration = d
                } else {
                    device.activeVideoMinFrameDuration = d
                    device.activeVideoMaxFrameDuration = d
                }
            }
            if let colorSpace, fmt.supportedColorSpaces.contains(colorSpace) {
                device.activeColorSpace = colorSpace
            }
            device.unlockForConfiguration()
        } catch {
            // 設定できなかったときは今のフォーマットのまま（状態は実際の値から作る）
        }
    }

    private static func pixels(_ d: CMVideoDimensions) -> Int { Int(d.width) * Int(d.height) }

    /// 無音の備え（F69）：写真・書類で、プリセットのフォーマットのコマが 12MP（4032×3024）より小さいとき、
    /// 4:3 で 12MP 以下のいちばん大きいコマを出せるフォーマット（8bit、30fps まで出せるもの）に替える。無ければそのまま
    private func useFrameStillFormat(_ d: AVCaptureDevice) {
        let limit = 4032 * 3024
        let now = Self.pixels(CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription))
        guard now < limit else { return }
        let best = d.formats.filter { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return Int(dim.width) * 3 == Int(dim.height) * 4 && Self.pixels(dim) <= limit && Self.pixels(dim) > now
                && !Self.is10Bit(f) && Self.subType(f) != Self.x422 && Self.maxFPS(f) >= 30
        }.max { Self.pixels(CMVideoFormatDescriptionGetDimensions($0.formatDescription)) < Self.pixels(CMVideoFormatDescriptionGetDimensions($1.formatDescription)) }
        guard let best else { return }
        session.beginConfiguration()
        setActiveFormat(best, duration: nil, colorSpace: nil)
        session.commitConfiguration()
    }

    /// レンズを自動で切り替えない（F64）：まとめたカメラ（背面の 2〜3 本のレンズ）で、暗さや近さでほかのレンズへ移らないようにし、
    /// 倍率を変えたときだけ替える（restricted と videoZoomChanged）。オフはカメラの既定（auto）。対応しないカメラ（unsupported）には当てない。
    /// iOS 27 の setPrimaryConstituentDeviceSwitchingBehaviorLockedWith は 1 本のレンズに固定して倍率をその範囲に収めてしまい、
    /// 画面の倍率のボタン（0.5・1・2・5）と合わないので使わない（レンズ 1 本で撮るのはプロのレンズの選択がある）
    /// https://developer.apple.com/documentation/avfoundation/avcapturedevice/setprimaryconstituentdeviceswitchingbehavior(_:restrictedswitchingbehaviorconditions:)
    private func applyLensSwitching(_ c: CaptureConfig, device: AVCaptureDevice) {
        guard device.isVirtualDevice, device.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported else {
            state.lensSwitchSettable = lensSwitchSeen
            return
        }
        lensSwitchSeen = true
        state.lensSwitchSettable = true
        let behavior: AVCaptureDevice.PrimaryConstituentDeviceSwitchingBehavior = c.lensSwitchOnlyOnZoom ? .restricted : .auto
        let conditions: AVCaptureDevice.PrimaryConstituentDeviceRestrictedSwitchingBehaviorConditions = c.lensSwitchOnlyOnZoom ? [.videoZoomChanged] : []
        guard device.primaryConstituentDeviceSwitchingBehavior != behavior
                || device.primaryConstituentDeviceRestrictedSwitchingBehaviorConditions != conditions else { return }
        do {
            try device.lockForConfiguration()
            device.setPrimaryConstituentDeviceSwitchingBehavior(behavior, restrictedSwitchingBehaviorConditions: conditions)
            device.unlockForConfiguration()
        } catch {
            AppLog.error("レンズの切り替え方を設定できませんでした", error)
            announce("レンズの切り替え方を設定できませんでした。")
        }
    }
    private var lensSwitchSeen = false

    /// 暗い所のビデオ（F59）。フォーマット・手ぶれ補正・フレームレートを決めたあとで呼ぶ（キューの上で）。
    /// フレームレートの自動：おまかせのふつうのビデオ（MovieFileOutput で録る 30・60fps）で、形式が対応するときだけ。
    /// 30fps の形式は 30〜24、60fps の形式は 60〜30〜24 で、暗いと下がる。有効なあいだは最短・最長の間隔を当てられない（setActiveFormat で先に外す）。
    /// https://developer.apple.com/documentation/avfoundation/avcapturedevice/isautovideoframerateenabled
    /// ノイズ低減：MovieFileOutput の映像の接続で、カメラの既定（automaticallyEnables が true）のままにするか、オフに固定する（iOS 27）。
    /// 対応はフォーマット・手ぶれ補正・フレームレートの自動で変わるので、フレームレートを決めたあとで読む。
    /// https://developer.apple.com/documentation/avfoundation/avcaptureconnection/automaticallyenableslowlightvideonoisereduction
    /// https://developer.apple.com/documentation/avfoundation/avcaptureconnection/islowlightvideonoisereductionenabled
    private func applyLowLightVideo(_ c: CaptureConfig, device: AVCaptureDevice) {
        let movieConn = c.mode == .video && session.outputs.contains(movieOutput) ? movieOutput.connection(with: .video) : nil
        let spec = state.video
        let movieNormal = movieConn != nil && spec?.kind == .normal && !session.outputs.contains(lut.videoOutput)
        // Log・ProRes には使わない（あとで色を作る素材のフレームレートが暗さで変わると困る。B8）
        let fpsOK = (spec?.fps == 30 || spec?.fps == 60) && spec?.log != true && state.pro.codec != .prores
        let autoSupported = movieNormal && fpsOK && !c.pro && device.activeFormat.isAutoVideoFrameRateSupported
        if autoSupported { autoFrameRateSeen = true }
        let wantAuto = c.autoFrameRate && autoSupported
        if device.isAutoVideoFrameRateEnabled != wantAuto {
            do {
                try device.lockForConfiguration()
                device.isAutoVideoFrameRateEnabled = wantAuto
                device.unlockForConfiguration()
            } catch {
                AppLog.error("フレームレートの自動を設定できませんでした", error)
                announce("フレームレートの自動を設定できませんでした。")
            }
        }
        state.autoFrameRateAvailable = autoFrameRateSeen
        state.autoFrameRate = device.isAutoVideoFrameRateEnabled

        guard let movieConn else {
            state.lowLightNRAvailable = lowLightNRSeen
            state.lowLightNR = false
            return
        }
        if movieConn.isLowLightVideoNoiseReductionSupported { lowLightNRSeen = true }
        if movieConn.automaticallyEnablesLowLightVideoNoiseReduction != c.lowLightNR || (!c.lowLightNR && movieConn.isLowLightVideoNoiseReductionEnabled) {
            session.beginConfiguration()
            movieConn.automaticallyEnablesLowLightVideoNoiseReduction = c.lowLightNR
            // 自動を外したときだけ直接決められる（自動のまま当てると例外。Apple の説明）
            if !c.lowLightNR, movieConn.isLowLightVideoNoiseReductionEnabled { movieConn.isLowLightVideoNoiseReductionEnabled = false }
            session.commitConfiguration()
        }
        state.lowLightNRAvailable = lowLightNRSeen
        state.lowLightNR = movieConn.isLowLightVideoNoiseReductionEnabled
    }

    /// HEVC・H.264 で記録する（F33）。ビットレートを選んでいて、記録の設定が受け付けるときは平均のビットレートも渡す
    /// （Apple の説明：受け付けるキーは supportedOutputSettingsKeys(for:) にあるものだけ。圧縮の設定には形式のキーも要る）
    private func applyCompressed(_ codec: AVVideoCodecType, _ c: CaptureConfig, _ spec: VideoSpec?, _ conn: AVCaptureConnection) {
        var settings: [String: Any] = [AVVideoCodecKey: codec]
        let settable = movieOutput.supportedOutputSettingsKeys(for: conn).contains(AVVideoCompressionPropertiesKey)
        state.pro.bitrateSettable = settable
        if settable, let level = c.bitrate, let spec, let device {
            let dim = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            settings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: level.bitsPerSecond(width: dim.width, height: dim.height, rate: spec.rate)]
            state.pro.bitrate = level
        }
        movieOutput.setOutputSettings(settings, for: conn)
    }

    /// ふつうのビデオの手ぶれ補正（プロで強さを選んでいて、フォーマットが対応していればその方式。ほかは auto）
    private func stabilizationMode(_ c: CaptureConfig) -> AVCaptureVideoStabilizationMode {
        guard c.pro, c.mode == .video, state.video?.kind == .normal, let choice = c.stabilization, let device,
              let m = choice.mode(in: device.activeFormat) else { return .auto }
        return m
    }

    /// 記録の向き（撮る向きを固定していればその角度。F33）
    private func recordAngle() -> CGFloat? {
        lockedAngle ?? rotation?.videoRotationAngleForHorizonLevelCapture
    }

    /// 記録の向きを「縦持ちが 90」にそろえた角度。持ち方を見分ける所（画面の部品を回す・横向きかどうか・コマの加工の向き）はこれを使う。
    /// 出力のつながりに渡す角度は recordAngle()（カメラごとの値のまま）
    private func standardAngle() -> CGFloat? {
        recordAngle().map { standard($0) }
    }

    private func standard(_ angle: CGFloat) -> CGFloat {
        var a = (angle - uprightAngle + 90).truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        return a
    }

    /// カメラを縦に持ったときの角度。プレビューの層がまだ無いときは 90（層が届いたら makeRotationCoordinator が確かめ直す）
    private static func uprightAngle(of device: AVCaptureDevice, layer: AVCaptureVideoPreviewLayer?) -> CGFloat {
        guard let layer else { return 90 }
        let a = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer).videoRotationAngleForHorizonLevelPreview
        return snap90(a)
    }

    private static func snap90(_ angle: CGFloat) -> CGFloat {
        guard angle.isFinite else { return 90 }
        var a = ((angle / 90).rounded() * 90).truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        return a
    }

    /// 撮る向きを固定する・外す（F33）。固定するときは、いまの持ち方の向きにする
    func setOrientationLock(_ on: Bool) {
        queue.async {
            if on {
                guard let a = self.rotation?.videoRotationAngleForHorizonLevelCapture else { return }
                self.lockedAngle = a
            } else {
                self.lockedAngle = nil
            }
            self.state.pro.orientationLocked = self.lockedAngle != nil
            let angle = self.standardAngle()
            let cb = self.onCaptureAngle
            if let angle { Task { @MainActor in cb?(Double(angle)) } }
            self.publish()
        }
    }

    /// 10bit の形式か（HDR に使う）
    private static func is10Bit(_ f: AVCaptureDevice.Format) -> Bool {
        let t = CMFormatDescriptionGetMediaSubType(f.formatDescription)
        return t == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || t == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
    }

    /// 'x422'：10bit 4:2:2。ProRes でしか記録できない（Phase 0 の T7e2・T7g3）
    private static let x422 = FourCharCode(0x78343232)

    private static func subType(_ f: AVCaptureDevice.Format) -> FourCharCode {
        CMFormatDescriptionGetMediaSubType(f.formatDescription)
    }

    private static func maxFPS(_ f: AVCaptureDevice.Format) -> Double {
        f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
    }

    private static func sdrSpace(_ f: AVCaptureDevice.Format) -> AVCaptureColorSpace {
        f.supportedColorSpaces.contains(.sRGB) ? .sRGB : .P3_D65
    }

    /// スロー：1080p で 240fps を出せる 8bit のフォーマット（Phase 0 の T7f）
    private static func slowFormat(_ d: AVCaptureDevice) -> AVCaptureDevice.Format? {
        d.formats.last { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return dim.width == 1920 && dim.height == 1080 && maxFPS(f) >= 240 && !is10Bit(f) && subType(f) != x422
        }
    }

    /// 空間ビデオを記録できるフォーマット（Phase 0 の T7h）。画面の表示（VideoSpec.spatial）どおり 1080p で 30fps を出せるものだけ（B12）
    private static func spatialFormat(_ d: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let s = VideoSpec.spatial
        return d.formats.last { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return f.isSpatialVideoCaptureSupported && dim.width == s.resolution.width && dim.height == s.resolution.height
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= s.rate && s.rate <= $0.maxFrameRate }
        }
    }

    /// その記録形式で録れるフォーマット。SDR は 8bit、HDR は 10bit（x420）を優先し、同じなら静止画が大きいもの。
    /// Log は x422 で Apple Log を選べ、最大 60fps 以下のもの（120fps まで出せるものでは録画の開始で落ちた。Phase 0 の T7g1）
    private static func videoFormat(_ d: AVCaptureDevice, _ s: VideoSpec) -> AVCaptureDevice.Format? {
        let candidates = d.formats.filter { f in
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            if s.resolution == .openGate {
                // 全面 4:3（F36）：センサーの 4:3 のフォーマット。高さ 1440 以上、幅 4032 まで（大きすぎるものは録画に使わない）
                guard Int(dim.width) * 3 == Int(dim.height) * 4, dim.height >= 1440, dim.width <= 4032 else { return false }
            } else {
                guard dim.width == s.resolution.width, dim.height == s.resolution.height else { return false }
            }
            let fps = s.rate
            guard f.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= fps && fps <= $0.maxFrameRate }) else { return false }
            if s.log {
                return subType(f) == x422 && f.supportedColorSpaces.contains(.appleLog) && maxFPS(f) < 61
            }
            // x422 は HEVC で記録できない
            guard subType(f) != x422 else { return false }
            return s.hdr ? f.supportedColorSpaces.contains(.HLG_BT2020) : true
        }
        if s.log { return candidates.first }
        let preferred = candidates.filter { is10Bit($0) == s.hdr }
        let pool = preferred.isEmpty ? candidates : preferred
        if s.resolution == .openGate {
            // 全面 4:3 は、いちばん大きい寸法
            return pool.max { pixels(CMVideoFormatDescriptionGetDimensions($0.formatDescription)) < pixels(CMVideoFormatDescriptionGetDimensions($1.formatDescription)) }
        }
        func best(_ f: AVCaptureDevice.Format) -> Int { f.supportedMaxPhotoDimensions.map(pixels).max() ?? 0 }
        return pool.max { best($0) < best($1) }
    }

    /// このカメラで録れる記録形式の一覧。HDR は HEVC、Log は ProRes で記録する
    private static func videoOptions(for d: AVCaptureDevice, hevc: Bool, proRes: Bool, pro: Bool) -> [VideoSpec] {
        var out: [VideoSpec] = []
        // プロ（F33・F36）は細かいフレームレートと全面 4:3 も
        let rates: [(fps: Int, ntsc: Bool)] = pro ? VideoSpec.proFrameRates : VideoSpec.frameRates.map { ($0, false) }
        for res in pro ? VideoResolution.allCases : VideoResolution.standard {
            for r in rates {
                for hdr in [false, true] where !hdr || hevc {
                    // 全面 4:3 は SDR だけ
                    if res == .openGate && hdr { continue }
                    var s = VideoSpec(resolution: res, fps: r.fps, hdr: hdr)
                    s.ntsc = r.ntsc
                    if videoFormat(d, s) != nil { out.append(s) }
                }
            }
            if proRes && res != .openGate {
                for fps in VideoSpec.logFrameRates {
                    let s = VideoSpec(resolution: res, fps: fps, hdr: false, log: true)
                    if videoFormat(d, s) != nil { out.append(s) }
                }
            }
        }
        return out
    }

    /// 選んだ記録形式が録れないカメラ（前面など）では、解像度・色・フレームレートの順に近いものを使う
    private static func nearest(_ want: VideoSpec, in options: [VideoSpec]) -> VideoSpec? {
        if options.contains(want) { return want }
        return options.min { a, b in
            func cost(_ s: VideoSpec) -> Int {
                (s.log == want.log ? 0 : 10000) + (s.resolution == want.resolution ? 0 : 1000) + (s.hdr == want.hdr ? 0 : 100)
                    + Int(abs(s.rate - want.rate) * 10)
            }
            return cost(a) < cost(b)
        }
    }

    private func makeRotationCoordinator() {
        guard let device else { return }
        let layer = previewLayer
        let r = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotation = r
        // 写り（F19）の光の筋を「見た向きの横」に伸ばすため、端末の向きをコマの加工に伝える
        rotationObservation = r.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] r, _ in
            guard let self else { return }
            self.queue.async {
                // 撮る向きを固定しているあいだ（F33）は、持ち方が変わっても固定した向きのまま
                let angle = self.standard(self.lockedAngle ?? r.videoRotationAngleForHorizonLevelCapture)
                self.lut.set(captureAngle: angle)
                self.applyBestShotAngle()
                self.coach.set(captureAngle: angle)
                let cb = self.onCaptureAngle
                Task { @MainActor in cb?(Double(angle)) }
            }
        }
        // 縦の角度は、プレビューの層が画面に載ってから正しい値になることがある。組んだときの値と違っていたら、その値で組み直す
        previewAngleObservation = layer == nil ? nil : r.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] r, _ in
            guard let self else { return }
            self.queue.async {
                guard self.rotation === r, let id = self.device?.uniqueID else { return }
                let now = Self.snap90(r.videoRotationAngleForHorizonLevelPreview)
                if now != 90, Experimental.enabled, !self.uprightTold.contains(id) {
                    // 確認用のビルド：報告のとおりかを実機で見るため
                    self.uprightTold.insert(id)
                    self.announce("（確認用）このカメラの縦の角度は \(Int(now)) です")
                    self.publish()
                }
                guard now != self.uprightAngle, !self.isRecording, let c = self.config, self.uprightFixes[id, default: 0] < 2 else { return }
                self.uprightFixes[id, default: 0] += 1
                self.reconfigure(c, zoom: self.state.displayZoom)
                self.publish()
            }
        }
    }

    // MARK: - 前面／背面

    /// 前面と背面を切り替える。c は切り替えたあとの構成（前にここへ届いた構成の前後だけを変えると、
    /// そのあとに変えた撮り方が抜けることがある）
    func switchCamera(to c: CaptureConfig, number: Int) {
        ask(number, zoom: 1)
        queue.async {
            guard !self.isRecording else {
                _ = self.claim(number)
                self.state.built = .init(number: number, config: nil)
                self.publish()
                return
            }
            self.wantTorch = false
            guard let zoom = self.claim(number) else { return }
            self.config = c
            self.reconfigure(c, zoom: zoom)
            self.state.built = .init(number: number, config: self.device == nil ? nil : c)
            self.publish()
        }
    }

    // MARK: - 倍率（F5）

    /// 24MP で使える望遠の倍率（仮想カメラの最後の切り替え点。メインより長いときだけ）
    private func telephotoDisplayZoom() -> Double? {
        guard let v = virtualBack(), v.virtualDeviceSwitchOverVideoZoomFactors.count >= 2,
              let last = v.virtualDeviceSwitchOverVideoZoomFactors.last else { return nil }
        let z = last.doubleValue * Double(v.displayVideoZoomFactorMultiplier)
        return z > 2 ? (z * 10).rounded() / 10 : nil
    }

    private func configureZoomRange() {
        guard let device else { return }
        let m = displayScale
        let minF = Double(device.minAvailableVideoZoomFactor)
        let maxF = Double(device.maxAvailableVideoZoomFactor)
        if zoomLocked {
            let now = Double(device.videoZoomFactor) * m
            state.zoomPresets = []
            state.minDisplayZoom = now
            state.maxDisplayZoom = now
            state.displayZoom = now
            return
        }
        if let r = cinematicZoom {
            // シネマティックビデオのあいだは、使える倍率が決まっている（フォーマットの値）
            var presets = [Double(r.lowerBound) * m]
            for f in device.virtualDeviceSwitchOverVideoZoomFactors where r.contains(CGFloat(f.doubleValue)) {
                presets.append(f.doubleValue * m)
            }
            presets = Array(Set(presets.map { ($0 * 10).rounded() / 10 })).sorted()
            state.zoomPresets = device.position == .front ? [presets.first ?? 1] : presets
            state.minDisplayZoom = Double(r.lowerBound) * m
            state.maxDisplayZoom = Double(r.upperBound) * m
            return
        }
        if !depthZoom.isEmpty {
            // 奥行きを取るあいだは、決まった倍率（か、その範囲）だけ。範囲が続いているときは、その中の 2 倍も出す
            var presets: [Double] = []
            for r in depthZoom {
                presets.append(Double(r.lowerBound) * m)
                if r.lowerBound * 2 <= r.upperBound { presets.append(Double(r.lowerBound) * 2 * m) }
            }
            presets = Array(Set(presets.map { ($0 * 10).rounded() / 10 })).sorted()
            let low = (depthZoom.map { Double($0.lowerBound) }.min() ?? minF) * m
            let high = (depthZoom.map { Double($0.upperBound) }.max() ?? maxF) * m
            state.zoomPresets = device.position == .front ? [presets.first ?? 1] : presets
            state.minDisplayZoom = low
            state.maxDisplayZoom = min(high, max(presets.max() ?? low, low) * 2.5)
            return
        }
        if let base = proBase {
            // プロ（F21）：倍率のボタンはレンズを選ぶもの（画面の倍率で並べる）。ピンチはそのレンズの中で 5 倍まで
            // （2026-12-12、利用者が「4 倍より上げられない」と言ったので 3 倍から広げた）
            let presets = state.pro.lenses.map(\.zoom)
            state.zoomPresets = presets.count > 1 ? presets : []
            state.minDisplayZoom = minF * base
            state.maxDisplayZoom = min(maxF, 5) * base
            return
        }
        if in48 {
            // 48MP は単体カメラ：0.5 倍は超広角、1〜2 倍はメインのカメラ（2 倍は中央の切り出し）。F3
            var presets: [Double] = []
            if ultraWide48Available(), let ratio = ultraToMainRatio() {
                presets.append(((1 / ratio) * 10).rounded() / 10)
            }
            presets += [1, 2]
            // 48MP で撮れない倍率（2 倍より先。超広角が 48MP でない機種は 1 倍より下も）は、標準の大きさのカメラの組に持ち替えて撮る。
            // そのボタンも並べる（押すと持ち替わる）
            let standard = virtualBack().map { Self.standardZoom($0) }
            if let standard {
                let hasUltra = ultraWide48Available()
                presets += standard.presets.filter { Zoom48.stage(for: $0, ultra48: hasUltra) == .standard }
                presets = Array(Set(presets.map { ($0 * 10).rounded() / 10 })).sorted()
            }
            state.zoomPresets = presets
            // このカメラのまま動かせる範囲。その外へのピンチは applyZoom がカメラを持ち替える
            state.minDisplayZoom = minF * m
            if device.deviceType == .builtInUltraWideCamera {
                state.maxDisplayZoom = min(maxF * m, 1)
            } else {
                state.maxDisplayZoom = min(maxF * m, standard == nil ? 2 : Zoom48.enter)
            }
            return
        }
        let z = Self.standardZoom(device)
        state.zoomPresets = device.position == .front ? [z.presets.first ?? 1] : z.presets
        state.minDisplayZoom = z.low
        state.maxDisplayZoom = z.top
    }

    /// ふつうのカメラの組の、倍率のボタン・ピンチの下限と上限（画面の倍率）
    private static func standardZoom(_ device: AVCaptureDevice) -> (presets: [Double], low: Double, top: Double) {
        let m = Double(device.displayVideoZoomFactorMultiplier)
        let minF = Double(device.minAvailableVideoZoomFactor)
        let maxF = Double(device.maxAvailableVideoZoomFactor)
        var presets: [Double] = [minF * m]
        for f in device.virtualDeviceSwitchOverVideoZoomFactors { presets.append(f.doubleValue * m) }
        // いちばん長いレンズ（望遠が無ければメイン）の倍率
        let longest = max(presets.max() ?? 1, 1)
        // メインのカメラの 2 倍（中央の切り出し）
        let mainDisplay = presets.count > 1 ? presets[1] : presets[0]
        presets.append(mainDisplay * 2)
        // ピンチの上限は、いちばん長いレンズの 10 倍まで（望遠が 4 倍の機種で 40 倍。カメラの上限より大きくはしない）。
        // 2026-12-12 に 2.5 倍から 5 倍へ広げたが、望遠が 4 倍の機種では 20 倍で止まり、利用者が「40 倍まで行けたはず」と言った（2026-12-18）。
        // ボタンは今までどおり（いちばん長いボタンの 2.5 倍までのものだけ出す）
        let top = min(maxF * m, max(longest * 10, max(presets.max() ?? 1, 1) * 5))
        let buttonTop = min(top, max(presets.max() ?? 1, 1) * 2.5)
        presets = Array(Set(presets.map { ($0 * 10).rounded() / 10 })).filter { $0 <= buttonTop }.sorted()
        return (presets, minF * m, top)
    }

    /// 指の動きで細かく続けて届く値
    private enum Drag { case zoom, bias }
    private let drags = LatestValues<Drag, Double>()

    /// 倍率を変える。ボタンは滑らかに（48MP では超広角とメインを切り替える）、ピンチはそのまま（最後の値だけを当てる）。
    func setZoom(display: Double, ramp: Bool) {
        if ramp {
            queue.async {
                self.applyZoom(display: display, ramp: true, allowSwitch: true)
                self.publish()
            }
            return
        }
        guard drags.put(.zoom, display) else { return }
        queue.async {
            guard let latest = self.drags.take(.zoom) else { return }
            self.applyZoom(display: latest, ramp: false, allowSwitch: false)
            self.publish()
        }
    }

    private func applyZoom(display: Double, ramp: Bool, allowSwitch: Bool) {
        // 48MP の写真（F3）：倍率によってカメラを持ち替える（0.5 倍は超広角、1〜2 倍はメイン、その外は標準の大きさのカメラの組）。
        // ボタンでもピンチでも持ち替える。組み直しの終わりにもここを通るので、そのときは持ち替えない
        if let now = stage48Now, !switching48, let c = config, !isRecording,
           Zoom48.needsSwitch(from: now, to: display, byButton: allowSwitch, ultra48: ultraWide48Available()) {
            switching48 = true
            defer { switching48 = false }
            reconfigure(c, zoom: display)
            return
        }
        guard let device, !zoomLocked else { return }
        var clamped = min(max(display, state.minDisplayZoom), state.maxDisplayZoom)
        tellIfZoomStuck(device, asked: display, clamped: clamped)
        var factor = CGFloat(clamped / displayScale)
        var ramp = ramp
        if !depthZoom.isEmpty {
            // 範囲の外に設定すると例外になる（Apple の説明）。いちばん近い使える倍率にして、途中を通る滑らかな変化は使わない
            factor = Self.snap(factor, to: depthZoom)
            clamped = Double(factor) * displayScale
            ramp = false
        }
        do {
            try device.lockForConfiguration()
            if ramp {
                device.ramp(toVideoZoomFactor: factor, withRate: 8)
            } else {
                device.videoZoomFactor = factor
            }
            device.unlockForConfiguration()
            state.displayZoom = clamped
            // プレビューのボケの大きさは画角で変わる（写真は撮った画像の値を使う。無いときの式と同じ：24mm × 倍率）
            lut.setLive(focal35: 24 * max(clamped, 0.5))
            // おまかせのカメラコントロールのレンズの印（F66）も合わせる
            syncLensPicker()
        } catch {
            // 設定できなかったときは今の倍率のまま（表示も変えない）
        }
    }

    /// 倍率を変えようとしたのに、動かせる幅が無い（またはセンターフレームで狭くなっている）とき、理由を知らせる。
    /// 同じ構成のあいだは 1 回だけ。センターフレームが働いているあいだ、カメラは倍率の幅を狭くする（Apple の説明）
    /// https://developer.apple.com/documentation/avfoundation/avcapturedevice/iscenterstageactive
    private func tellIfZoomStuck(_ device: AVCaptureDevice, asked: Double, clamped: Double) {
        guard abs(asked - clamped) > 0.1, zoomStuckTold != state.configGeneration else { return }
        let narrow = state.maxDisplayZoom - state.minDisplayZoom < 0.05
        let centerStage = device.isCenterStageActive
        guard narrow || centerStage else { return }
        zoomStuckTold = state.configGeneration
        let numbers = String(format: "範囲 %.2f〜%.2f・カメラ %.2f〜%.2f・形式の上限 %.2f", state.minDisplayZoom, state.maxDisplayZoom,
                             Double(device.minAvailableVideoZoomFactor), Double(device.maxAvailableVideoZoomFactor),
                             Double(device.activeFormat.videoMaxZoomFactor))
        AppLog.note("倍率を変えられない：\(numbers)・センターフレーム \(centerStage)")
        var text = centerStage ? "センターフレームがオンのあいだは、ズームがほとんど効きません。コントロールセンターでオフにできます"
                               : "このカメラの今の設定では、ズームできません"
        // 確認用のビルドでは、原因を調べるための数値も出す
        if Experimental.enabled { text += "（\(numbers)）" }
        announce(text)
    }

    /// 48MP の写真で、いま使っているカメラ（48MP を選んでいないとき・プロのレンズ 1 本のときは nil）
    private var stage48Now: Zoom48.Stage? {
        if past48 { return .standard }
        guard in48 else { return nil }
        return device?.deviceType == .builtInUltraWideCamera ? .ultra : .main
    }

    /// 使える範囲の中でいちばん近い倍率
    private static func snap(_ factor: CGFloat, to ranges: [ClosedRange<CGFloat>]) -> CGFloat {
        if ranges.contains(where: { $0.contains(factor) }) { return factor }
        let bounds = ranges.flatMap { [$0.lowerBound, $0.upperBound] }
        return bounds.min { abs($0 - factor) < abs($1 - factor) } ?? factor
    }

    // MARK: - ピントと明るさ（F4）

    /// 画面のタップ（point はカメラの座標 0〜1）。lock なら合わせたあと固定する。
    func focus(at point: CGPoint, lock: Bool) {
        queue.async {
            guard let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                if self.cinematicOn {
                    // シネマティックビデオ：ピントの方式は変えられないので、専用の方法で合わせる。
                    // タップ＝その場所の物を追う（ほかに目立つ物が出たら移ることがある）、長押し＝その距離に固定する
                    if lock {
                        device.setCinematicVideoFixedFocus(at: point, focusMode: .strong)
                    } else {
                        device.setCinematicVideoTrackingFocus(at: point, focusMode: .weak)
                    }
                } else if self.manual.lensPosition == nil, device.isFocusPointOfInterestSupported {
                    // 手動のピント（F23）のあいだは、タップでピントを動かさない（明るさだけ測る）
                    // 被写体の追従（F40）：追っているあいだのタップと長押しは追従をやめる。追っていなければ、タップした所の物を追い始める
                    let cancel = lock || self.state.tracking
                    if cancel {
                        self.stopTracking(device)
                    } else if self.trackingReady(device) {
                        device.isContinuousAutoFocusTrackingEnabled = true
                        self.trackingOn = true
                    }
                    device.focusPointOfInterest = point
                    let mode: AVCaptureDevice.FocusMode = lock ? .autoFocus : .continuousAutoFocus
                    if device.isFocusModeSupported(mode) { device.focusMode = mode }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    // 手動の明るさ（F22）のあいだは custom のまま。測る場所だけ替える（片方だけ手動なら自動の側がそこで合わせる）
                    let mode: AVCaptureDevice.ExposureMode = lock ? .autoExpose : .continuousAutoExposure
                    if !self.exposureHeld, device.isExposureModeSupported(mode) { device.exposureMode = mode }
                }
                device.setExposureTargetBias(0, completionHandler: nil)
                // シネマティックビデオは、被写体が変わったときのピントの移り方をカメラに任せる。
                // 追従（F40）のあいだも見ない（被写体が変わったとして中央に戻すと、追っている物から外れる）
                device.isSubjectAreaChangeMonitoringEnabled = !lock && !self.cinematicOn && !self.trackingOn
                device.unlockForConfiguration()
                self.state.locked = lock
                self.state.exposureBias = 0
                self.focusPoint = point
                self.pushLiveFocus()
                self.publish()
            } catch {}
        }
    }

    /// ロックを外して画面の中央で自動に戻す
    func unlock() {
        queue.async {
            self.resetFocus()
            self.publish()
        }
    }

    private func resetFocus() {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            let center = CGPoint(x: 0.5, y: 0.5)
            if cinematicOn {
                // ピントの方式には触らない（変えると例外）。固定していたら、中央の物を追う自動に戻す
                if state.locked { device.setCinematicVideoTrackingFocus(at: center, focusMode: .weak) }
            } else if manual.lensPosition == nil {
                // 手動のピント（F23）のあいだは触らない
                // 追従（F40）は、先にやめてから中央の自動にする（やめずに自動にすると中央の物を追い始める）
                stopTracking(device)
                if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = center }
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = center }
            // 手動の明るさ（F22）のあいだは露出の方式を変えない（custom のまま）
            if !exposureHeld, device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.setExposureTargetBias(0, completionHandler: nil)
            device.isSubjectAreaChangeMonitoringEnabled = false
            device.unlockForConfiguration()
            state.locked = false
            state.exposureBias = 0
            state.focusResets += 1
            focusPoint = nil
            pushLiveFocus()
        } catch {}
    }

    /// プレビューのボケのピントの位置を伝える。カメラの座標（横向きの画の 0〜1）を、縦持ちの向きのコマの座標に直す
    /// （時計回りに 90 度：(x, y) → (1 − y, x)。コマが左右反転で届くなら x を反転）
    private func pushLiveFocus() {
        guard let p = focusPoint else { return lut.setLive(focus: nil) }
        let mirrored = lut.videoOutput.connection(with: .video)?.isVideoMirrored ?? false
        let x = 1 - p.y
        lut.setLive(focus: CGPoint(x: mirrored ? 1 - x : x, y: p.x))
    }

    /// 明るさを変える（上下になぞる。最後の値だけを当てる）。EV で ±2 まで。
    func setExposureBias(_ bias: Float) {
        guard drags.put(.bias, Double(bias)) else { return }
        queue.async {
            guard let latest = self.drags.take(.bias), let device = self.device else { return }
            let b = min(max(Float(latest), self.state.minBias), self.state.maxBias)
            do {
                try device.lockForConfiguration()
                device.setExposureTargetBias(b, completionHandler: nil)
                device.unlockForConfiguration()
                self.state.exposureBias = b
                self.publish()
            } catch {}
        }
    }

    /// タップで合わせたあと被写体が大きく変わったら、ロックしていなければ中央の自動に戻す
    private func observeSubjectArea() {
        if let subjectObserver { NotificationCenter.default.removeObserver(subjectObserver) }
        guard let device else { return }
        subjectObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: device, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                // 追従（F40）のあいだは中央に戻さない（追っている物から外れる）。
                // 夜（F41）でコマを集めているあいだも、固定した露出とピントを自動に戻さない
                guard !self.state.locked, !self.trackingOn, self.nightLocks == nil else { return }
                self.resetFocus()
                self.publish()
            }
        }
    }

    /// 端末の熱の状態を見る（F19）。上がったら写りのプレビューを軽くして、画面に注意を出す
    private func observePressure() {
        pressureObservation = device?.observe(\.systemPressureState, options: [.initial, .new]) { [weak self] d, _ in
            let level = d.systemPressureState.level
            let hot = level == .serious || level == .critical || level == .shutdown
            let stop = level == .critical || level == .shutdown
            guard let self else { return }
            self.queue.async {
                // 写りを当てた録画は、途中で写りを軽くしない。続けられないほど熱くなったら、そこまでを保存して止める（docs/02 F19）
                if stop, self.lutRecording, self.config?.look == true {
                    self.lut.stopRecording(note: Self.heatStopNote)
                }
                guard self.state.hot != hot else { return }
                self.state.hot = hot
                self.lut.set(light: hot)
                // ベストショット（F44）は熱いあいだコマを流さない
                if self.state.bestShotReady, let conn = self.bestShot.output.connection(with: .video) {
                    conn.isEnabled = !hot
                    // 押したあとのコマを待っている途中なら、失敗で閉じる（コマが来ないので待ち続けてしまう。B1）
                    if hot { self.bestShot.finish(because: "iPhone が熱くなった") }
                }
                self.setAnalysisPaused(hot)
                self.publish()
            }
        }
    }

    /// 熱いあいだ（serious 以上）は、記録に関わらない解析の出力を止める：確認の表示（F25）、ポートレートの粗い奥行き（F19）、
    /// QR・バーコード・顔などの枠（F53・F63）。追従（F40）とシネマティックは同じメタデータの出力を使うので、そのときは止めない（C10。キューの上で）
    private func setAnalysisPaused(_ paused: Bool) {
        if session.outputs.contains(assist.output), let conn = assist.output.connection(with: .video), conn.isEnabled == paused {
            conn.isEnabled = !paused
        }
        if session.outputs.contains(depthOutput), let conn = depthOutput.connection(with: .depthData), conn.isEnabled == paused {
            conn.isEnabled = !paused
        }
        let cinematic = config?.mode == .video && config?.video.kind == .cinematic
        if session.outputs.contains(metadataOutput), config?.tracking != true, !cinematic {
            for conn in metadataOutput.connections where conn.isEnabled == paused { conn.isEnabled = !paused }
        }
        detector.setHot(paused)
    }

    private func observeRuntimeErrors() {
        runtimeObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let err = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            self.queue.async {
                // 止まったカメラでは夜（F41）のコマが集まらない
                if !self.session.isRunning {
                    self.night.finish(because: "カメラが止まった")
                    self.bestShot.finish(because: "カメラが止まった")
                    self.panorama.finish(because: "カメラが止まった")
                }
                // LUT・写りの録画とタイムラプス（AVAssetWriter）は、カメラが止まるとコマが来なくなるだけで閉じない。
                // 中断と同じく、ここで閉じてそこまでを保存する（L4）
                if !self.session.isRunning {
                    if self.lutRecording { self.lut.stopRecording(note: Self.stoppedNote) }
                    if self.timelapseRecording { self.timelapse.stop(note: Self.stoppedNote) }
                }
                // アプリがカメラを使っているときは動かし直す（メディアの仕組みの作り直し、それ以外のエラーとも。
                // 続けて失敗するときは RestartLimit の回数まで）
                var gaveUp = false
                if self.wantsRunning, !self.session.isRunning {
                    if self.restarts.allow() {
                        self.session.startRunning()
                        self.restarts.done()
                        self.relight()
                    } else {
                        gaveUp = true
                    }
                }
                self.state.running = self.session.isRunning
                // 作り直し以外のエラーで動かし直せなかったとき・動かし直すのをあきらめたときは、理由を画面に出す（L4）
                if err?.code != .mediaServicesWereReset || gaveUp, !self.session.isRunning {
                    self.state.interruption = Self.runtimeStopText
                }
                self.publish()
            }
        }
        // 着信・ほかのアプリがカメラを使ったときなどの中断。中断中は止まっていると画面に伝え、夜（F41）の集めはやめる
        interruptionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil
        ) { [weak self] note in
            guard let self else { return }
            // 理由は画面に出す文にしてから渡す（通知そのものは別のスレッドへ持ち出さない）
            let raw = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
            let why = raw.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:)).flatMap(Self.interruptionText)
            self.queue.async {
                self.night.finish(because: "カメラが中断された")
                self.bestShot.finish(because: "カメラが中断された")
                self.panorama.finish(because: "カメラが中断された")
                // LUT・写りの録画とタイムラプス（AVAssetWriter）は、カメラが止まってもコマが来なくなるだけで閉じない。
                // ここで閉じて、そこまでを保存する（MovieFileOutput の録画はセッションが閉じる。A2）
                if self.lutRecording { self.lut.stopRecording(note: Self.interruptedNote) }
                if self.timelapseRecording { self.timelapse.stop(note: Self.interruptedNote) }
                self.state.running = false
                self.state.torchOn = false
                self.state.interruption = why
                self.publish()
            }
        })
        interruptionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                if !self.wantsRunning {
                    // 中断のあいだに使うのをやめた：システムが動かし直していても止める（同時撮影のセッションとカメラを取り合わない）
                    self.session.stopRunning()
                } else if !self.session.isRunning {
                    // ふつうはセッションが自分で動き直す。動いていなければ動かし直す
                    self.session.startRunning()
                }
                self.relight()
                self.state.running = self.session.isRunning
                self.state.interruption = nil
                self.publish()
            }
        })
    }

    /// 空間ビデオを縦向きで録ろうとしたとき（B9）
    static let spatialLandscapeNote = "横に持って撮ってください"

    /// カメラが中断されて、自前で書いている録画を閉じたときの知らせ（A2）
    static let interruptedNote = "カメラが中断されたので、録画を止めました。"
    /// カメラがエラーで止まって、自前で書いている録画を閉じたときの知らせ（L4）
    static let stoppedNote = "カメラが止まったので、録画を止めました。"

    /// 1 コマも記録しないうちに止まった録画の知らせ。止めた理由（上の note）があれば、それに合わせる
    static func notStartedText(_ note: String?) -> String {
        guard let note else { return "録画を始められませんでした。もう一度押してください。" }
        if note == interruptedNote { return "カメラが中断されたので、録画を始められませんでした。" }
        if note == stoppedNote { return "カメラが止まったので、録画を始められませんでした。" }
        if note == heatStopNote { return "iPhone が熱くなったので、録画を始められませんでした。" }
        return note
    }
    /// カメラがエラーで止まり、動かし直せなかったときの画面の 1 行（L4）
    static let runtimeStopText = "カメラが止まりました。もう一度開いてください"

    /// 中断の理由を画面の 1 行にする。アプリが裏へ回ったとき（画面に見えない）と分からない理由は nil
    /// 前後同時撮影（DualCamera）でも使う
    static func interruptionText(_ reason: AVCaptureSession.InterruptionReason) -> String? {
        switch reason {
        case .videoDeviceInUseByAnotherClient: return "ほかのアプリがカメラを使っています"
        case .audioDeviceInUseByAnotherClient: return "ほかのアプリがマイクを使っています"
        case .videoDeviceNotAvailableWithMultipleForegroundApps: return "画面を分けているあいだは、カメラを使えません"
        case .videoDeviceNotAvailableDueToSystemPressure: return "iPhone が熱いため、カメラを止めています"
        default: return nil
        }
    }

    // MARK: - ライト（F6）

    /// ライトを点ける・消す。done には実際に点いたかを返す（熱いときなどは点かない）
    func setTorch(_ on: Bool, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        queue.async {
            self.wantTorch = on
            self.applyTorch(on)
            self.publish()
            let result = self.state.torchOn
            Task { @MainActor in done(result) }
        }
    }

    /// カメラが止まるとライトも消えるので、動き直したら点け直す（キューの上で）
    private func relight() {
        if wantTorch, session.isRunning { applyTorch(true) }
    }

    private func applyTorch(_ on: Bool) {
        guard let device, device.hasTorch else { state.torchOn = false; return }
        do {
            try device.lockForConfiguration()
            // 点けるのに失敗しても（熱いときなど）、カメラの設定の鍵は必ず外す
            defer { device.unlockForConfiguration() }
            if on, device.isTorchAvailable {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            state.torchOn = device.torchMode == .on
        } catch {
            state.torchOn = device.torchMode == .on
        }
    }

    // MARK: - マイク（F2）

    /// マイクの許可があれば録画に音を入れる。beginConfiguration の中で呼ぶ。
    private func detachAudio() {
        if let audioInput {
            session.removeInput(audioInput)
            self.audioInput = nil
        }
        state.audio = false
    }

    /// 風の音を減らす（F52。iOS 18）。対応する入力（内蔵マイク）だけ。beginConfiguration の中で、録り方（setMicChannels）を決めたあとで呼ぶ。
    /// 既定のモノラルでは効かないことがある（多チャンネルの録り方で効く処理とみられる。実機で未確認）
    /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/iswindnoiseremovalsupported
    private func setWindNoise(_ on: Bool) {
        guard let audioInput, audioInput.isWindNoiseRemovalSupported else { return }
        if audioInput.isWindNoiseRemovalEnabled != on { audioInput.isWindNoiseRemovalEnabled = on }
    }

    /// 内蔵マイクの録り方（F62）：ステレオ・空間オーディオ（First Order Ambisonics）と、音をズームに合わせる。beginConfiguration の中で呼ぶ。
    /// MovieFileOutput で録るふつうのビデオだけ（LUT・写りの録画は音を AVCaptureAudioDataOutput で受けて書く作りで、多チャンネルにしていない）。
    /// 外のマイクのときは入力が値を無視する（Apple の説明）。対応しない録り方は当てない（当てられるのは対応する値だけ）。
    /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/multichannelaudiomode
    /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/ismultichannelaudiomodesupported(_:)
    /// 音をズームに合わせる（iOS 26.4）：多チャンネルのときだけ効く。対応しないときに true にすると例外なので、対応するときだけ当てる
    /// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/isaudiozoomenabled
    private func setMicChannels(_ c: CaptureConfig) {
        guard let audioInput else { return }
        let supported = MicChannelMode.allCases.filter { $0 == .mono || audioInput.isMultichannelAudioModeSupported($0.mode) }
        if supported.count > micModesSeen.count { micModesSeen = supported }
        let movieNormal = c.mode == .video && c.video.kind == .normal && session.outputs.contains(movieOutput)
        let want = movieNormal && supported.contains(c.micChannels) ? c.micChannels : .mono
        if audioInput.multichannelAudioMode != want.mode { audioInput.multichannelAudioMode = want.mode }
        if audioInput.isAudioZoomSupported {
            audioZoomSeen = true
            if want != .mono, audioInput.isAudioZoomEnabled != c.audioZoom { audioInput.isAudioZoomEnabled = c.audioZoom }
        }
        state.micChannelModes = micModesSeen
        state.micChannels = MicChannelMode.allCases.first { $0.mode == audioInput.multichannelAudioMode } ?? .mono
        state.audioZoomAvailable = audioZoomSeen
    }
    private var micModesSeen: [MicChannelMode] = [.mono]
    private var audioZoomSeen = false

    private func attachAudioIfAllowed() {
        defer { state.audio = audioInput != nil }
        guard audioInput == nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let mic = AVCaptureDevice.default(for: .audio),
              let ai = try? AVCaptureDeviceInput(device: mic), session.canAddInput(ai) else { return }
        session.addInput(ai)
        audioInput = ai
    }

    /// マイクの許可が出たあとに呼ぶ（ビデオのときだけマイクをつなぐ）
    func refreshAudio() {
        queue.async {
            guard self.state.mode == .video, !self.isRecording, self.config?.noAudio != true else { return }
            self.session.beginConfiguration()
            self.attachAudioIfAllowed()
            if let c = self.config {
                self.setMicChannels(c)
                self.setWindNoise(c.windNoise)
            }
            self.session.commitConfiguration()
            self.publish()
        }
    }

    // MARK: - 録画（F2）

    /// 録画を始める。録画の開始・終了は音が鳴らない（Phase 0 の T4a）。
    /// started は録り始めた時、finished はファイルを閉じた時（どちらもメインスレッド）。
    func startRecording(started: @escaping @MainActor () -> Void, finished original: @escaping @MainActor (RecordingResult) -> Void) {
        queue.async {
            // 録画を始めたら色を固定する（F37）。固定したときは、録画が終わったら（始められなかったときも）戻す
            let locked = self.state.mode == .video && !self.isRecording && self.lockWhiteBalanceForRecording()
            let finished: @MainActor (RecordingResult) -> Void = locked ? { result in
                self.queue.async { self.releaseWhiteBalanceAfterRecording() }
                original(result)
            } : original
            // タイムラプス（F33）
            if self.state.mode == .video, !self.isRecording, self.state.video?.kind == .timelapse {
                self.startTimelapse(started: started, finished: finished)
                return
            }
            // LUT を表示だけに当てているとき（F28）は、LUT の出力があっても MovieFileOutput で Log のまま録る
            if self.state.mode == .video, !self.isRecording, !self.lutMonitor, self.session.outputs.contains(self.lut.videoOutput) {
                if self.externalURL != nil {
                    // 画面は外部への記録を出さないはずの構成。黙って本体に録らない
                    self.externalURL = nil
                    Task { @MainActor in finished(.failure("LUT・写りを当てた録画は、外部ストレージに録れません")) }
                    return
                }
                self.startLUTRecording(started: started, finished: finished)
                return
            }
            guard self.state.mode == .video, !self.isRecording,
                  let conn = self.movieOutput.connection(with: .video), conn.isEnabled, conn.isActive else {
                // 外部ストレージの行き先は今回の録画のためのもの。残すと次の録画（LUT・タイムラプス）が断られる
                self.externalURL = nil
                Task { @MainActor in finished(.failure("録画の準備ができていません")) }
                return
            }
            // 空間ビデオは横向きで録る（Apple の決まり。縦では左右のカメラが上下に並び、立体にならない。B9）
            if self.state.video?.kind == .spatial {
                let a = Int((self.standardAngle() ?? 90).rounded()) % 180
                guard a == 0 else {
                    self.externalURL = nil
                    Task { @MainActor in finished(.failure(Self.spatialLandscapeNote)) }
                    return
                }
            }
            if let angle = self.recordAngle(), conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
            // 音の設定（F35。マイクをつなぎ直したあとでも効くように、録り始めにも当てる）とファイルに入れる情報
            _ = self.applyAudioSettings()
            self.movieOutput.metadata = self.nextMetadata.isEmpty ? nil : self.nextMetadata
            self.nextMetadata = []
            // ProRes を本体に録るとき（F60）：ProRes 用に取っておいた領域（設定アプリで決める）に書く。外部ストレージ（F29）へは使わない
            // （領域を使うかは reconfigure が形式を決めたときに当ててある。ここでは準備中でないかを見る）
            if let reason = self.proVideoStorageBusy(external: self.externalURL != nil) {
                self.externalURL = nil
                Task { @MainActor in finished(.failure(reason)) }
                return
            }
            // 外部ストレージ（F29）を選んでいれば、そこへ直接録る。ロック中の拡張では置き場へ直接録る（L6）
            let url: URL
            if let ext = self.externalURL {
                url = ext
            } else if let make = self.recordingURL {
                do {
                    url = try make()
                } catch {
                    AppLog.error("ロック中の録画の置き場を作る", error)
                    Task { @MainActor in finished(.failure("録画を始められませんでした。空き容量を確かめてください。")) }
                    return
                }
            } else {
                url = FileManager.default.temporaryDirectory.appendingPathComponent("shizuka-\(UUID().uuidString).mov")
            }
            self.externalURL = nil
            // 一時停止（F58）はふつうのビデオだけ（スロー・空間ビデオは録り方が違うので出さない）
            // 写り・LUT を当てないシネマティック（MovieFileOutput で録る。D1）も止められる。あとからピント直し（F61）は確かめていないので出さない
            let pausable = self.state.video?.kind == .normal || (self.state.video?.kind == .cinematic && !self.state.cinematicRefocus)
            // 受け取りが終わったら控えを消す。エンジンはアプリの間ずっとあるので強く持ってよい
            let rec = MovieRecorder(started: {
                self.queue.async {
                    self.state.recording = true
                    self.state.recordPausable = pausable
                    self.state.recordingPaused = false
                    self.publish()
                }
                Task { @MainActor in started() }
            }, paused: { on in
                self.queue.async {
                    self.state.recordingPaused = on
                    self.publish()
                }
            }, finished: { result in
                self.queue.async {
                    self.recorder = nil
                    self.state.recording = false
                    self.state.recordPausable = false
                    self.state.recordingPaused = false
                    self.publish()
                }
                Task { @MainActor in finished(result) }
            })
            self.recorder = rec
            self.movieOutput.startRecording(to: url, recordingDelegate: rec)
        }
    }

    /// LUT を当てて録る（F15）。キューの上で呼ぶ
    /// LUT・写りの録画を始めるたびに増やす（始まらないときの見張りが、次の録画を止めないように）
    private var lutRecordingID = 0

    private func startLUTRecording(started: @escaping @MainActor () -> Void, finished: @escaping @MainActor (RecordingResult) -> Void) {
        // 写りを当てた録画は、続けられないほど熱いときには始めない（始めてすぐ止めることになるため）
        if config?.look == true, let level = device?.systemPressureState.level, level == .critical || level == .shutdown {
            Task { @MainActor in finished(.failure("iPhone が熱くなっているため、写りを当てた録画を始められません。少し待ってからお試しください。")) }
            return
        }
        // コマは縦持ちの向きで届くので、そこからの回し方は「縦持ちが 90」にそろえた角度で渡す
        let angle = standardAngle() ?? 90
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shizuka-\(UUID().uuidString).mov")
        let withAudio = audioInput != nil && session.outputs.contains(lut.audioOutput)
        lutRecording = true
        lutRecordingID &+= 1
        let id = lutRecordingID
        // 最初のコマが届いたときに記録が始まる。届かないまま（着信などでカメラが止まったとき）だと、
        // 録画中にも待機中にもならず止めるボタンも押せないので、3 秒待っても始まらなければ閉じて知らせる
        queue.asyncAfter(deadline: .now() + 3) {
            guard self.lutRecording, self.lutRecordingID == id else { return }
            self.lut.stopIfNotStarted()
        }
        lut.startRecording(to: url, captureAngle: angle, withAudio: withAudio, dropAction: dropAction, onDrop: {
            self.queue.async {
                self.announce(Self.dropNote)
                self.publish()
            }
        }, onAudioChanged: {
            self.queue.async {
                self.announce(audioChangedNote)
                self.publish()
            }
        }, started: {
            self.queue.async {
                self.state.recording = true
                self.state.writerRecording = true
                self.publish()
            }
            Task { @MainActor in started() }
        }, finished: { result in
            self.queue.async {
                self.lutRecording = false
                self.state.recording = false
                self.state.writerRecording = false
                self.publish()
            }
            Task { @MainActor in finished(result) }
        })
    }

    func stopRecording() {
        queue.async {
            if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            if self.lutRecording { self.lut.stopRecording() }
            if self.timelapseRecording { self.timelapse.stop() }
        }
    }

    /// ProRes を本体に録る録画で、ProRes 用の領域（AVProVideoStorage、iOS 27）を使うかを決める（reconfigure の中で、記録の形式を決めたすぐあと）。
    /// 使える構成（isProVideoStorageSupported）のときだけ usesProVideoStorage を true にする（対応しないときに true にすると例外。Apple の説明）
    /// https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/usesprovideostorage
    private func applyProVideoStorage(proRes: Bool) {
        let use = proRes && movieOutput.isProVideoStorageSupported
        if movieOutput.usesProVideoStorage != use {
            session.beginConfiguration()
            movieOutput.usesProVideoStorage = use
            session.commitConfiguration()
        }
    }

    /// 録り始める直前（キューの上）：ProRes 用の領域を使う録画で、領域を作り直している最中（busyReasons が空でない）なら録り始めが失敗するので、理由を返す。
    /// 外部ストレージ（F29）へ録るときは領域を使わない（この場合だけ、録り始める前に外す）
    /// https://developer.apple.com/documentation/avfoundation/avprovideostorage/busyreasons
    private func proVideoStorageBusy(external: Bool) -> String? {
        if external, movieOutput.usesProVideoStorage {
            session.beginConfiguration()
            movieOutput.usesProVideoStorage = false
            session.commitConfiguration()
        }
        proVideoStorageUsed = movieOutput.usesProVideoStorage
        if proVideoStorageUsed, let storage = AVProVideoStorage.shared, !storage.busyReasons.isEmpty {
            return "ProRes 用の領域を準備しています。少し待ってから録ってください"
        }
        return nil
    }

    /// 直近の録画で ProRes 用の領域を使ったか（F60）
    private var proVideoStorageUsed = false
    /// 領域を戻すのを、録画中だったので後回しにした（次に録画していないときの組み直しで戻す。B2）
    private var replenishPending = false

    /// ProRes 用の領域を使った録画を写真アプリに入れ終えたら呼ぶ（F60）。録った分だけ減った領域を、設定アプリで決めた大きさに戻す（できる範囲で）
    /// https://developer.apple.com/documentation/avfoundation/avprovideostorage/replenishcapacity(completionhandler:)
    func replenishProVideoStorageIfUsed() {
        queue.async {
            guard self.proVideoStorageUsed else { return }
            self.proVideoStorageUsed = false
            self.replenishPending = true
            self.replenishIfIdle()
        }
    }

    /// 後回しにした領域の戻しを、録画していなければ行う（キューの上で）。録画中に戻すと、録っている分の書き込みとぶつかる（B2）
    private func replenishIfIdle() {
        guard replenishPending, !movieOutput.isRecording, let storage = AVProVideoStorage.shared else { return }
        replenishPending = false
        storage.replenishCapacity { _, error in
            guard let error else { return }
            self.queue.async {
                AppLog.error("ProRes 用の領域を戻せませんでした", error)
                self.announce("ProRes 用の領域を戻せませんでした。")
                self.publish()
            }
        }
    }

    /// 録画の一時停止・再開（F58）。MovieFileOutput で録っているふつうのビデオだけ。
    /// 本当に止まった・戻ったかは録画の delegate（didPauseRecordingTo・didResumeRecordingTo）で state に出す
    /// https://developer.apple.com/documentation/avfoundation/avcapturefileoutput/pauserecording()
    /// https://developer.apple.com/documentation/avfoundation/avcapturefileoutput/resumerecording()
    func setRecordingPaused(_ on: Bool) {
        queue.async {
            guard self.state.recordPausable, self.movieOutput.isRecording else { return }
            if on, !self.movieOutput.isRecordingPaused {
                self.movieOutput.pauseRecording()
            } else if !on, self.movieOutput.isRecordingPaused {
                self.movieOutput.resumeRecording()
            }
        }
    }

    /// 録画の決まり（F37）：色の固定とコマ落ちの動き。録画を始める前に呼ぶ（次の録画から効く）
    func setRecordOptions(lockWB: Bool, dropAction: DropAction) {
        queue.async {
            self.lockWBOnRecord = lockWB
            self.dropAction = dropAction
        }
    }

    /// 録画を始めるときに、自動の色をいまの色で固定する（キューの上で）。固定したら true。
    /// プロでは「いまの色で固定」（lockWhiteBalanceToCurrent）と同じく、倍率を 1〜maxWhiteBalanceGain に収めてから
    /// 色温度と色かぶりに直し（temperatureAndTint）、範囲に入る倍率だけで固定する。おまかせ（と範囲に入らないとき）は、
    /// 倍率を渡さずにいまの値のまま固定する方式（locked）にする（倍率が範囲の外で例外になることがない）
    private func lockWhiteBalanceForRecording() -> Bool {
        recordWBLock = nil
        guard lockWBOnRecord, let d = device else { return false }
        if state.pro.on {
            // 手動の色を選んでいるときは、その色のまま（固定しない）
            guard manual.kelvin == nil else { return false }
            if state.pro.ranges.whiteBalance, let tt = Self.temperatureAndTint(d), tt.temperature.isFinite, tt.tint.isFinite {
                let before = manual
                manual.kelvin = (tt.temperature / 10).rounded() * 10
                manual.tint = tt.tint.rounded()
                if wbGains(d) != nil {
                    applyManual(d, was: before)
                    publish()
                    // 当てられなかったとき（applyManual が理由を出して自動に戻した）は固定していない
                    guard let k = manual.kelvin else { return false }
                    recordWBLock = .manual(kelvin: k, tint: manual.tint)
                    return true
                }
                manual = before
            }
        }
        guard d.whiteBalanceMode == .continuousAutoWhiteBalance, d.isWhiteBalanceModeSupported(.locked) else { return false }
        do {
            try d.lockForConfiguration()
        } catch {
            AppLog.error("色を固定できませんでした", error)
            announce("ホワイトバランスを固定できませんでした。")
            publish()
            return false
        }
        d.whiteBalanceMode = .locked
        d.unlockForConfiguration()
        recordWBLock = .device(d)
        return true
    }

    /// 録画で固定した色を自動に戻す（キューの上で）。録画中に手で色を変えていたら、その色のまま
    private func releaseWhiteBalanceAfterRecording() {
        guard let lock = recordWBLock else { return }
        recordWBLock = nil
        switch lock {
        case .manual(let kelvin, let tint):
            guard let d = device, manual.kelvin == kelvin, manual.tint == tint else { return }
            let before = manual
            manual.kelvin = nil
            manual.tint = 0
            applyManual(d, was: before)
            publish()
        case .device(let d):
            guard d === device, manual.kelvin == nil, d.whiteBalanceMode == .locked,
                  d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) else { return }
            do {
                try d.lockForConfiguration()
            } catch {
                AppLog.error("色を自動に戻せませんでした", error)
                announce("ホワイトバランスを自動に戻せませんでした。")
                publish()
                return
            }
            d.whiteBalanceMode = .continuousAutoWhiteBalance
            d.unlockForConfiguration()
        }
    }

    /// 次の録画のファイルに入れる情報（F35）。録画を始める前に呼ぶ（MovieFileOutput の録画だけに入る）
    func setNextMetadata(_ items: [AVMetadataItem]) {
        queue.async { self.nextMetadata = items }
    }

    /// 音の記録の設定を MovieFileOutput の音のつながりに当てる（F35。キューの上で）。
    /// 当てられる（受け付けるキーに形式・チャンネル・サンプルレートがある）とき true。
    /// 受け付けないキーを渡すと例外になる（Apple の説明）ので、受け付けるキーだけを渡す
    private func applyAudioSettings() -> Bool {
        guard session.outputs.contains(movieOutput), let conn = movieOutput.connection(with: .audio) else { return false }
        let keys = Set(movieOutput.supportedOutputSettingsKeys(for: conn))
        let settable = [AVFormatIDKey, AVNumberOfChannelsKey, AVSampleRateKey].allSatisfy { keys.contains($0) }
        guard settable else { return false }
        guard let a = audioRecord else {
            // プロをやめたときなど：セッションが決める設定に戻す（nil。Apple の説明）。
            // 変える前の設定を覚えて当て直すと、そのときの録り方（モノラルなど）のチャンネル数が残り、ステレオ・空間オーディオ（F62）が崩れる（B4）
            // https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/setoutputsettings(_:for:)
            if audioSettingsChanged {
                movieOutput.setOutputSettings(nil, for: conn)
                audioSettingsChanged = false
            }
            return true
        }
        var s: [String: Any] = [AVNumberOfChannelsKey: a.channels, AVSampleRateKey: a.sampleRate]
        switch a.format {
        case .aac:
            s[AVFormatIDKey] = kAudioFormatMPEG4AAC
        case .pcm:
            s[AVFormatIDKey] = kAudioFormatLinearPCM
            let pcm: [String: Any] = [AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false,
                                      AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
            for (k, v) in pcm where keys.contains(k) { s[k] = v }
        }
        movieOutput.setOutputSettings(s, for: conn)
        audioSettingsChanged = true
        return true
    }

    /// タイムラプスの間隔（秒）と長さ（秒。0 は止めるまで）。次に撮り始めるときに使う
    private var timelapseInterval: Double = 2
    private var timelapseLength: Double = 0

    func setTimelapse(interval: Double, length: Double) {
        queue.async {
            self.timelapseInterval = interval
            self.timelapseLength = length
        }
    }

    /// タイムラプスを撮る（F33。キューの上で呼ぶ）
    private func startTimelapse(started: @escaping @MainActor () -> Void, finished: @escaping @MainActor (RecordingResult) -> Void) {
        guard session.outputs.contains(timelapse.output), externalURL == nil else {
            externalURL = nil
            Task { @MainActor in finished(.failure("タイムラプスの準備ができていません")) }
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shizuka-\(UUID().uuidString).mov")
        let maxFrames = timelapseLength > 0 ? max(1, Int((timelapseLength / timelapseInterval).rounded(.down))) : nil
        // 記録の向きは、ほかの出力と同じくつながりで回す（コマを立てた向きで受け取る）。
        // 横向きのコマを左右反転してから記録の回転を掛けると、前面のカメラで上下が逆さになる
        var rotation = recordAngle() ?? 90
        // つながりで回すときは、届くコマの形（縦長か）が分かる（センサーの横長のコマを 90・270 度回すと縦長。C3）
        var portrait: Bool?
        if let conn = timelapse.output.connection(with: .video), conn.isVideoRotationAngleSupported(rotation) {
            if conn.videoRotationAngle != rotation { conn.videoRotationAngle = rotation }
            portrait = Int(standard(rotation).rounded()) % 180 == 90
            rotation = 0
        }
        timelapseRecording = true
        // 回の番号（前の回の見張りが、すぐあとに始めた次の回を止めないように。B4）
        timelapseRecordingID &+= 1
        let id = timelapseRecordingID
        // 最初のコマが届かないまま（着信などでカメラが止まったとき）だと止めるボタンも押せないので、3 秒待っても始まらなければ閉じて知らせる
        queue.asyncAfter(deadline: .now() + 3) {
            guard self.timelapseRecording, self.timelapseRecordingID == id, !self.state.recording else { return }
            self.timelapse.stop()
        }
        // 撮っているあいだはカメラのコマを減らす（コマは間隔ごとに 1 枚しか使わない。電池と熱。C3）
        let slowed = slowForTimelapse()
        timelapse.start(to: url, interval: timelapseInterval, maxFrames: maxFrames, rotation: rotation, portrait: portrait, started: {
            self.queue.async {
                self.state.recording = true
                self.publish()
            }
            Task { @MainActor in started() }
        }, finished: { result in
            self.queue.async {
                if let slowed { self.restoreFrameDuration(slowed) }
                self.timelapseRecording = false
                self.state.recording = false
                self.publish()
            }
            Task { @MainActor in finished(result) }
        })
    }

    /// タイムラプスのコマの速さ（毎秒）。間隔は 2 秒からなので足りる。プレビューもこの速さになる
    static let timelapseCaptureFps = 10.0

    /// タイムラプスのあいだカメラのフレームレートを下げる（キューの上で）。フォーマットが下げられる範囲だけ。
    /// 戻すための元の間隔（最短・最長）を返す。下げなかったら nil
    private func slowForTimelapse() -> (device: AVCaptureDevice, min: CMTime, max: CMTime)? {
        guard let d = device else { return nil }
        let lowest = d.activeFormat.videoSupportedFrameRateRanges.map(\.minFrameRate).min() ?? 30
        let fps = max(Self.timelapseCaptureFps, lowest)
        let want = CMTime(value: 1000, timescale: CMTimeScale(fps * 1000))
        guard CMTimeCompare(want, d.activeVideoMaxFrameDuration) > 0 else { return nil }
        let old = (device: d, min: d.activeVideoMinFrameDuration, max: d.activeVideoMaxFrameDuration)
        do {
            try d.lockForConfiguration()
            defer { d.unlockForConfiguration() }
            if d.isAutoVideoFrameRateEnabled { return nil }
            // 遅くするときは最長から
            d.activeVideoMaxFrameDuration = want
            d.activeVideoMinFrameDuration = want
        } catch {
            return nil
        }
        return old
    }

    /// タイムラプスのあとで元のフレームレートに戻す（キューの上で。カメラが替わっていたら何もしない）
    private func restoreFrameDuration(_ old: (device: AVCaptureDevice, min: CMTime, max: CMTime)) {
        guard let d = device, d === old.device else { return }
        do {
            try d.lockForConfiguration()
            defer { d.unlockForConfiguration() }
            // 速くするときは最短から
            d.activeVideoMinFrameDuration = old.min
            d.activeVideoMaxFrameDuration = old.max
        } catch {
            announce("タイムラプスのあとでフレームレートを戻せませんでした。カメラを切り替えると戻ります")
        }
    }

    /// LUT と強さを変える（F15）。プレビュー・写真・録画に次のコマから効く
    func setLUT(_ cube: LUTCube?, strength: Double) {
        lut.set(cube: cube, strength: strength)
    }

    /// 写りと強さを変える（F19）。プレビューとビデオの記録に次のコマから効く。写真には撮ったあとで当てる（LookPhoto）。
    /// aspect は写真の縦横比（ビデオは nil）
    func setLook(_ look: LookSelection, aspect: AspectRatio?) {
        lut.set(look: look, aspect: aspect)
    }

    /// 録画中の静止画（F19）：写りを当てて記録しているコマを、画面のまま HEIF にする。メインスレッドで受け取る
    func snapshotRecording(_ done: @escaping @MainActor (Data?) -> Void) {
        lut.snapshot { data in Task { @MainActor in done(data) } }
    }

    /// ロック中の拡張の録画の書き先を作るもの（L6。キューの上で触る）。nil なら一時フォルダに書く
    private var recordingURL: (@Sendable () throws -> URL)?

    /// 録画の書き先を拡張の置き場にする（L6。ロック中の拡張だけ。ロック中は LUT・写りの録画とタイムラプスを出さないので、ふつうの録画だけ）
    func setRecordingDirectory(_ make: (@Sendable () throws -> URL)?) {
        queue.async { self.recordingURL = make }
    }

    /// 次の録画の保存先を外部ストレージにする（F29）。startRecording の直前に呼ぶ。LUT・写りを当てる録画（AVAssetWriter）には使わない
    func setExternalDestination(_ url: URL?) {
        queue.async { self.externalURL = url }
    }

    /// 録音の音声のレベル（F28）。録画の出力の音声のつなぎから読む。音を入れないときは nil。メインスレッドで受け取る
    func readAudioLevels(_ done: @escaping @MainActor ([AudioLevel]?) -> Void) {
        queue.async {
            var conn: AVCaptureConnection?
            if self.session.outputs.contains(self.movieOutput) { conn = self.movieOutput.connection(with: .audio) }
            if conn == nil, self.session.outputs.contains(self.lut.audioOutput) { conn = self.lut.audioOutput.connection(with: .audio) }
            let levels = conn.map { $0.audioChannels.map { AudioLevel(average: $0.averagePowerLevel, peak: $0.peakHoldLevel) } }
            let out = levels?.isEmpty == false ? levels : nil
            Task { @MainActor in done(out) }
        }
    }

    /// 録画中のファイルの大きさと長さ（空き容量の見積もりに使う）。メインスレッドで受け取る。
    /// 数値の帯（DESIGN.md の案 B）に出す、いまの露出の値を読む。カメラが動いていなければ nil
    func readExposure(_ done: @escaping @MainActor (ExposureReading?) -> Void) {
        queue.async {
            guard let d = self.device, self.session.isRunning else {
                Task { @MainActor in done(nil) }
                return
            }
            let tt = Self.temperatureAndTint(d)
            let r = ExposureReading(iso: d.iso, duration: d.exposureDuration.seconds,
                                    kelvin: tt.flatMap { $0.temperature.isFinite ? $0.temperature : nil },
                                    bias: d.exposureTargetBias, offset: d.exposureTargetOffset,
                                    lensPosition: d.lensPosition, tint: tt.flatMap { $0.tint.isFinite ? $0.tint : nil },
                                    aperture: d.lensAperture)
            Task { @MainActor in done(r) }
        }
    }

    func recordingProgress(_ done: @escaping @MainActor (Int64, Double) -> Void) {
        queue.async {
            if self.lutRecording {
                self.lut.progress { size, seconds in Task { @MainActor in done(size, seconds) } }
                return
            }
            let size = self.movieOutput.recordedFileSize
            let seconds = self.movieOutput.recordedDuration.seconds
            Task { @MainActor in done(size, seconds.isFinite ? seconds : 0) }
        }
    }

    // MARK: - 撮影（F1、録画中の静止画）

    /// シャッターの押せる・押せないを写真の出力に合わせる（F57）。メインスレッドで作って使う
    /// https://developer.apple.com/documentation/avfoundation/avcapturephotooutputreadinesscoordinator
    func makeReadinessCoordinator() -> AVCapturePhotoOutputReadinessCoordinator {
        AVCapturePhotoOutputReadinessCoordinator(photoOutput: photoOutput)
    }

    /// 無音で 1 枚撮る。willCapture は撮れる瞬間（合図を出す時）、done は保存用のデータができた時（どちらもメインスレッド）。
    func capturePhoto(willCapture: @escaping @MainActor () -> Void, done: @escaping @MainActor (CaptureResult) -> Void) {
        if SilentFallback.framesOnly {
            queue.async { self.captureFromFrame(willCapture: willCapture, done: done) }
            return
        }
        queue.async {
            guard let conn = self.photoOutput.connection(with: .video), conn.isEnabled, conn.isActive else {
                Task { @MainActor in done(.failure("カメラの準備ができていません")) }
                return
            }
            if let angle = self.recordAngle(), conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
            let settings: AVCapturePhotoSettings
            let rawType = self.photoOutput.isAppleProRAWEnabled
                ? self.photoOutput.availableRawPhotoPixelFormatTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
                : nil
            if let rawType {
                // Apple ProRAW（DNG）だけを撮る（Phase 0 の T6 で無音を確かめた形）
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            } else if let bayer = self.bayerType {
                // RAW（合成なし。F26）：Bayer の RAW を DNG で（プロの試験 P3 と同じ形。無音は実機で未確認）
                settings = AVCapturePhotoSettings(rawPixelFormatType: bayer)
            } else if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            // 手動の明るさ（F22）のあいだは「速度」にする。Apple の説明：custom の値を写真で守らせるには speed（複数枚の合成をしない）
            // RAW（合成なし。Bayer）も必ず「速度」（品質を優先すると撮影で例外になる。docs/03「7 観点の調査と直し」A2）
            let bayerShot = rawType == nil && self.bayerType != nil
            settings.photoQualityPrioritization = self.manual.exposureManual || bayerShot ? .speed : .quality
            settings.flashMode = .off
            // 超広角の顔のゆがみ補正（F57）：出力で有効にしているときだけ、この 1 枚で写真の出力の判断に任せる（RAW には付けない）
            // https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/isautocontentawaredistortioncorrectionenabled
            if rawType == nil, self.bayerType == nil, self.photoOutput.isContentAwareDistortionCorrectionEnabled {
                settings.isAutoContentAwareDistortionCorrectionEnabled = true
            }
            // ポートレート（F19）：奥行きを一緒に取る。レンズ（背景のボケ）を当てるときは写真のファイルには入れない（当てた画素だけを保存するため）。
            // レンズを当てないときはファイルに入れる（写真アプリであとからボケを変えられるように。書き直しでも奥行きを残す。PhotoAux。D7）
            if rawType == nil, self.state.depth, self.photoOutput.isDepthDataDeliveryEnabled {
                settings.isDepthDataDeliveryEnabled = true
                settings.embedsDepthDataInPhoto = self.config?.previewDepth != true
            }
            let id = settings.uniqueID
            let finished = self.countShot()
            let processor = PhotoProcessor(willCapture: willCapture, focus: self.focusPoint) { result in
                finished()
                self.queue.async { self.processors[id] = nil }
                Task { @MainActor in done(result) }
            }
            self.processors[id] = processor
            ShutterSound.requestOfficialSuppression(settings, output: self.photoOutput)
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    /// 無音の備え（F69）：いまのカメラの次に届いたコマを HEIF にする（キューの上で呼ぶ）。仕上げ（縦横比・写り・LUT など）はふつうの写真と同じく画面の側で
    private func captureFromFrame(willCapture: @escaping @MainActor () -> Void, done: @escaping @MainActor (CaptureResult) -> Void) {
        guard session.isRunning, session.outputs.contains(frameStill.output),
              let conn = frameStill.output.connection(with: .video), conn.isEnabled, conn.isActive else {
            Task { @MainActor in done(.failure("カメラの準備ができていません")) }
            return
        }
        // 記録の向き（写真の出力と同じ）でコマを受け取る。回せないときは、受け取ったままの向き
        var portrait: Bool?
        if let angle = recordAngle(), conn.isVideoRotationAngleSupported(angle) {
            if conn.videoRotationAngle != angle { conn.videoRotationAngle = angle }
            portrait = Int(angle.rounded()) % 180 == 90
        }
        let focus = focusPoint
        frameStill.capture(portrait: portrait, willCapture: {
            Task { @MainActor in willCapture() }
        }, finished: { data in
            Task { @MainActor in
                guard let data else {
                    done(.failure("写真を撮れませんでした"))
                    return
                }
                var photo = CapturedPhoto(data: data, isProxy: false)
                photo.focus = focus
                done(.success(photo))
            }
        })
    }

    /// ブラケット（F27）の枚数（−1・0・＋1 段）
    static let bracketStops: [Float] = [-1, 0, 1]

    /// ブラケット（F27）：明るさを変えて 3 枚続けて撮る。手動の明るさのあいだはシャッター速度を半分・そのまま・倍に
    /// （範囲の外は ISO で補う）、自動のあいだは露出補正 −1・0・＋1。each は 1 枚ごと、done は全部終わったとき（撮れた枚数・失敗の理由）
    func captureBracket(willCapture: @escaping @MainActor () -> Void, each: @escaping @MainActor (CapturedPhoto) -> Void,
                        done: @escaping @MainActor (Int, String?) -> Void) {
        // 無音の備え（F69）では写真の出力を使わない（画面にも出さない）
        if SilentFallback.framesOnly {
            Task { @MainActor in done(0, "AE ブラケットは使えません") }
            return
        }
        queue.async {
            guard let d = self.device, let conn = self.photoOutput.connection(with: .video), conn.isEnabled, conn.isActive else {
                Task { @MainActor in done(0, "カメラの準備ができていません") }
                return
            }
            let count = Self.bracketStops.count
            guard self.photoOutput.maxBracketedCapturePhotoCount >= count else {
                Task { @MainActor in done(0, "この記録形式では AE ブラケットを撮れません") }
                return
            }
            if let angle = self.recordAngle(), conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
            var items: [AVCaptureBracketedStillImageSettings] = []
            if self.manual.exposureManual {
                let f = d.activeFormat
                let base = CMTimeGetSeconds(d.exposureDuration)
                let minD = CMTimeGetSeconds(f.minExposureDuration), maxD = CMTimeGetSeconds(f.maxExposureDuration)
                for stop in Self.bracketStops {
                    let want = base * pow(2, Double(stop))
                    let s = min(max(want, minD), maxD)
                    // シャッター速度で届かない分を ISO で補う
                    let iso = min(max(d.iso * Float(want / s), f.minISO), f.maxISO)
                    var time = CMTime(seconds: s, preferredTimescale: 1_000_000_000)
                    if CMTimeCompare(time, f.minExposureDuration) < 0 { time = f.minExposureDuration }
                    if CMTimeCompare(time, f.maxExposureDuration) > 0 { time = f.maxExposureDuration }
                    items.append(AVCaptureManualExposureBracketedStillImageSettings.manualExposureSettings(exposureDuration: time, iso: iso))
                }
            } else {
                for stop in Self.bracketStops {
                    let b = min(max(stop, d.minExposureTargetBias), d.maxExposureTargetBias)
                    items.append(AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(exposureTargetBias: b))
                }
            }
            let processed: [String: Any]?
            if self.bayerType != nil {
                processed = nil
            } else if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                processed = [AVVideoCodecKey: AVVideoCodecType.hevc]
            } else {
                processed = [AVVideoCodecKey: AVVideoCodecType.jpeg]
            }
            // Apple の説明：フラッシュ・自動の手ぶれ補正・Live Photos はブラケットと併用できないので触らない
            let settings = AVCapturePhotoBracketSettings(rawPixelFormatType: self.bayerType ?? 0, processedFormat: processed, bracketedSettings: items)
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            // RAW（合成なし）は「速度」で撮る（A2。1 枚のときと同じ）
            if self.bayerType != nil { settings.photoQualityPrioritization = .speed }
            let id = settings.uniqueID
            let finished = self.countShot()
            let processor = BracketProcessor(willCapture: willCapture, each: each) { n, error in
                finished()
                self.queue.async { self.processors[id] = nil }
                Task { @MainActor in done(n, error) }
            }
            self.processors[id] = processor
            ShutterSound.requestOfficialSuppression(settings, output: self.photoOutput)
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    /// 後ろのレンズ全部で同時（F55）：1 回の撮影で、まとめたカメラのレンズごとの写真を 1 枚ずつ受け取る。
    /// 写真の出力を使うので、無音の処理はほかの撮影と同じ（willCapturePhotoFor で ShutterSound.suppress、F54 の正式な消音も重ねる）。
    /// count は画面が数えている枚数（CameraState.allLensesCount）。いまの構成と違えば撮らない。each は 1 枚ごと、done は全部終わったとき
    /// https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/virtualdeviceconstituentphotodeliveryenableddevices
    func captureAllLenses(count: Int, willCapture: @escaping @MainActor () -> Void, each: @escaping @MainActor (CapturedPhoto) -> Void,
                          done: @escaping @MainActor (Int, String?) -> Void) {
        // 無音の備え（F69）では写真の出力を使わない（画面にも出さない）
        if SilentFallback.framesOnly {
            Task { @MainActor in done(0, "全レンズは使えません") }
            return
        }
        queue.async {
            guard let d = self.device, self.photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled,
                  d.constituentDevices.count == count, count > 0,
                  let conn = self.photoOutput.connection(with: .video), conn.isEnabled, conn.isActive else {
                Task { @MainActor in done(0, "全レンズで撮る準備ができていません") }
                return
            }
            if let angle = self.recordAngle(), conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
            let settings = self.photoOutput.availablePhotoCodecTypes.contains(.hevc)
                ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
            settings.flashMode = .off
            settings.virtualDeviceConstituentPhotoDeliveryEnabledDevices = d.constituentDevices
            let id = settings.uniqueID
            let finished = self.countShot()
            let processor = BracketProcessor(willCapture: willCapture, each: each) { n, error in
                finished()
                self.queue.async { self.processors[id] = nil }
                Task { @MainActor in done(n, error) }
            }
            self.processors[id] = processor
            ShutterSound.requestOfficialSuppression(settings, output: self.photoOutput)
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    // MARK: - 夜（重ね撮り。F41）

    /// コマを集めて重ねる（夜・星空・長時間露光。plan で選ぶ）。写真の出力は使わない（シャッターの音の経路を通らない）。
    /// progress は 1 枚重ねるごと（重ねた数・目標の数）、done は終わったとき（どちらもメインスレッド）
    func captureNight(plan: StackPlan, progress: @escaping @MainActor (Int, Int) -> Void, done: @escaping @MainActor (NightResult) -> Void) {
        queue.async {
            guard self.state.nightReady, self.session.isRunning, let conn = self.night.output.connection(with: .video) else {
                Task { @MainActor in done(.failure("\(plan.name)の準備ができていません")) }
                return
            }
            guard !self.state.hot else {
                Task { @MainActor in done(.failure("iPhone が熱くなっています。少し冷めてから\(plan.name)を使ってください")) }
                return
            }
            // 記録の向き（写真と同じ）でコマを受け取る。回せないときは、受け取ったままの向き
            var portrait: Bool?
            if let angle = self.recordAngle(), conn.isVideoRotationAngleSupported(angle) {
                if conn.videoRotationAngle != angle { conn.videoRotationAngle = angle }
                let a = Int(angle.rounded()) % 180
                portrait = a == 90
            }
            // 長時間露光は 1 コマのシャッター速度をフレームの間隔まで長くする（コマの間の途切れを減らして、光の筋・水の流れをつなげる）
            var longShutter = false
            if case .longExposure = plan { longShutter = true }
            self.lockForNight(longShutter: longShutter)
            conn.isEnabled = true
            self.night.start(plan: plan, portrait: portrait, progress: { n, total in
                Task { @MainActor in progress(n, total) }
            }, finished: { result in
                self.queue.async {
                    self.unlockAfterNight()
                    if !self.night.collecting, let c = self.night.output.connection(with: .video) { c.isEnabled = false }
                }
                Task { @MainActor in done(result) }
            })
        }
    }

    /// 夜（重ね撮り）をやめる（保存しない）
    func cancelNight() {
        night.cancel()
    }

    // MARK: - パノラマ（F45）

    /// パノラマを撮り始める。縦持ちでだけ撮る。集めるあいだ明るさ・色・ピントを固定する（つなぎ目で明るさが変わらないように）。
    /// progress は様子が変わったとき、done は終わったとき（どちらもメインスレッド）
    func startPanorama(progress: @escaping @MainActor (PanoramaStatus) -> Void, done: @escaping @MainActor (PanoramaResult) -> Void) {
        queue.async {
            guard self.state.panoramaReady, self.session.isRunning, let conn = self.panorama.output.connection(with: .video) else {
                Task { @MainActor in done(.failure("パノラマの準備ができていません")) }
                return
            }
            guard !self.state.hot else {
                Task { @MainActor in done(.failure("iPhone が熱くなっています。少し冷めてからパノラマを使ってください")) }
                return
            }
            // 記録の向き（写真と同じ）でコマを受け取る。縦持ち（90・270 度）でなければ撮らない
            guard let angle = self.recordAngle(), Int(self.standard(angle).rounded()) % 180 == 90, conn.isVideoRotationAngleSupported(angle) else {
                Task { @MainActor in done(.failure("縦に持って撮ってください")) }
                return
            }
            if conn.videoRotationAngle != angle { conn.videoRotationAngle = angle }
            self.lockForNight()
            conn.isEnabled = true
            self.panorama.start(progress: { status in
                Task { @MainActor in progress(status) }
            }, finished: { result in
                self.queue.async {
                    self.unlockAfterNight()
                    if !self.panorama.collecting, let c = self.panorama.output.connection(with: .video) { c.isEnabled = false }
                }
                Task { @MainActor in done(result) }
            })
        }
    }

    /// パノラマを撮り終えて、ここまでを保存する
    /// 始めるとき（startPanorama）と同じキューを通す。すぐに 2 回押したとき、始める前に終える頼みが届いて無視されないように（C6）
    func finishPanorama() {
        queue.async { self.panorama.finish() }
    }

    /// パノラマをやめる（保存しない）。終えるときと同じく、始めるときと同じキューを通す（C6）
    func cancelPanorama() {
        queue.async { self.panorama.cancel() }
    }

    // MARK: - ベストショット（F44）

    /// ベストショットのコマを記録の向き（写真と同じ）で受け取る。向きが変わったら、押したあとなら前の向きのコマから選んで終え、
    /// 前の向きで写したコマは捨てる（キューの上で）
    private func applyBestShotAngle() {
        guard state.bestShotReady, let conn = bestShot.output.connection(with: .video),
              let angle = recordAngle(), conn.isVideoRotationAngleSupported(angle), conn.videoRotationAngle != angle else { return }
        bestShot.finish(because: "持つ向きが変わった")
        conn.videoRotationAngle = angle
    }

    /// 押した前後のコマから 1 枚を選ぶ。写真の出力は使わない（シャッターの音の経路を通らない）。done はメインスレッド
    func captureBestShot(done: @escaping @MainActor (BestShotResult) -> Void) {
        queue.async {
            guard self.state.bestShotReady, self.session.isRunning else {
                Task { @MainActor in done(.failure("ベストショットの準備ができていません")) }
                return
            }
            guard !self.state.hot else {
                Task { @MainActor in done(.failure("iPhone が熱くなっています。少し冷めてからベストショットを使ってください")) }
                return
            }
            self.bestShot.capture { result in
                Task { @MainActor in done(result) }
            }
        }
    }

    /// 集めるあいだ、明るさ・色・ピントを今のまま固定する（コマごとに変わると、違う所として重ねられなくなる）。
    /// 自動で動いているものだけを固定し、手動・ロック中のものには触らない。
    /// longShutter（長時間露光 F43）のときは、明るさを変えずにシャッター速度をフレームの間隔まで長くする
    /// （ISO を同じ割合で下げる。ISO の下限に当たったら、そこまで）。setExposureModeCustom（iOS 8〜）
    /// https://developer.apple.com/documentation/avfoundation/avcapturedevice/setexposuremodecustom(duration:iso:completionhandler:)
    private func lockForNight(longShutter: Bool = false) {
        nightLocks = nil
        guard let d = device else { return }
        do {
            try d.lockForConfiguration()
        } catch {
            // 固定できなくても重ねられる（明るさが変わったコマは、違う所として重ねない）ので、そのまま続ける
            return
        }
        var locks = (device: d, exposure: false, custom: false, whiteBalance: false, focus: false)
        if longShutter, !exposureHeld, d.exposureMode == .continuousAutoExposure, d.isExposureModeSupported(.custom),
           let custom = Self.longShutter(d) {
            d.setExposureModeCustom(duration: custom.duration, iso: custom.iso, completionHandler: nil)
            locks.exposure = true
            locks.custom = true
        }
        if !locks.exposure, !exposureHeld, d.exposureMode == .continuousAutoExposure, d.isExposureModeSupported(.locked) {
            d.exposureMode = .locked
            locks.exposure = true
        }
        if d.whiteBalanceMode == .continuousAutoWhiteBalance, d.isWhiteBalanceModeSupported(.locked) {
            d.whiteBalanceMode = .locked
            locks.whiteBalance = true
        }
        if !state.tracking, d.focusMode == .continuousAutoFocus, d.isFocusModeSupported(.locked) {
            d.focusMode = .locked
            locks.focus = true
        }
        d.unlockForConfiguration()
        nightLocks = locks
    }

    /// 長時間露光のシャッター速度と ISO。いまの明るさ（露出時間 × ISO）を保ったまま、露出時間をフレームの間隔
    /// （activeVideoMinFrameDuration。これより長くするとフレームの間隔が延びる）とフォーマットの上限まで延ばす。
    /// ISO が下限に当たる明るい場面では、そこで止める。いまより 5% 以上長くできなければ nil（固定だけにする）
    private static func longShutter(_ d: AVCaptureDevice) -> (duration: CMTime, iso: Float)? {
        let current = d.exposureDuration.seconds, iso = Double(d.iso)
        let interval = d.activeVideoMinFrameDuration.seconds
        let frame = interval.isFinite && interval > 0 ? interval : 1.0 / 30
        let limit = min(frame, d.activeFormat.maxExposureDuration.seconds)
        let minISO = Double(d.activeFormat.minISO), maxISO = Double(d.activeFormat.maxISO)
        guard current.isFinite, current > 0, iso > 0, limit.isFinite, limit > current * 1.05 else { return nil }
        var duration = limit
        var newISO = iso * current / duration
        if newISO < minISO {
            newISO = minISO
            duration = current * iso / minISO
        }
        guard duration > current * 1.05 else { return nil }
        // 秒から CMTime に直すと丸めで範囲をわずかに出ることがある（範囲の外を渡すと例外）。端はフォーマットの値そのものにする（C2）
        let f = d.activeFormat
        var time = CMTime(seconds: duration, preferredTimescale: 1_000_000)
        if CMTimeCompare(time, f.minExposureDuration) < 0 { time = f.minExposureDuration }
        if CMTimeCompare(time, f.maxExposureDuration) > 0 { time = f.maxExposureDuration }
        return (time, Float(min(max(newISO, minISO), maxISO)))
    }

    /// 集め終わったら、固定したものを自動に戻す（そのあいだに手で変えられたものはそのまま）
    private func unlockAfterNight() {
        guard let locks = nightLocks else { return }
        let d = locks.device
        nightLocks = nil
        do {
            try d.lockForConfiguration()
        } catch {
            AppLog.error("露出とピントを自動に戻せませんでした", error)
            announce("露出とピントを自動に戻せませんでした。")
            publish()
            return
        }
        // 長くしたシャッター速度（custom）は、そのあいだに手動の明るさ（プロ）にされていなければ戻す
        let exposureBack = d.exposureMode == .locked || (locks.custom && d.exposureMode == .custom && !exposureHeld)
        if locks.exposure, exposureBack, d.isExposureModeSupported(.continuousAutoExposure) {
            d.exposureMode = .continuousAutoExposure
        }
        if locks.whiteBalance, d.whiteBalanceMode == .locked, d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            d.whiteBalanceMode = .continuousAutoWhiteBalance
        }
        if locks.focus, d.focusMode == .locked, d.isFocusModeSupported(.continuousAutoFocus) {
            d.focusMode = .continuousAutoFocus
        }
        d.unlockForConfiguration()
    }

    /// 状態を画面へ送る。メインキューに順に積む（Task だと届く順が入れ替わることがあり、古い状態が新しい状態を上書きする。B15）
    private func publish() {
        let s = state
        let cb = onState
        DispatchQueue.main.async {
            MainActor.assumeIsolated { cb?(s) }
        }
    }
}

// MARK: - プロの手動の値（F22〜F24。docs/06 §3.3・§8.2）

extension CaptureEngine {
    /// 組み直したあと、手動の値を新しい構成に持ち越す（キューの上で）。
    /// プロでない → 全部自動。モードが替わった → 明るさを自動（WB は残す）。カメラ（レンズ）が替わった → ピントを自動。
    /// 範囲の外になった値は自動に戻して 1 行で伝える（docs/06 §8.2）
    fileprivate func carryManual(_ c: CaptureConfig, device: AVCaptureDevice) {
        let usable = c.pro && (c.mode == .photo || c.mode == .video) && !cinematicOn
        state.pro.ranges = usable ? Self.manualRanges(device, video: c.mode == .video) : ManualRanges()
        let was = manual
        if !usable {
            manual = ManualValues()
        } else {
            if manualMode != c.mode { manual.duration = nil; manual.iso = nil }
            if manualDevice != device.uniqueID { manual.lensPosition = nil }
        }
        manualMode = c.mode
        manualDevice = device.uniqueID
        flicker = usable && c.mode == .video && state.video?.kind == .normal ? c.flicker : .off
        var dropped: [String] = []
        let r = state.pro.ranges
        // 明るさは範囲に収める。手動の明るさを使えない構成なら自動に戻す（docs/06 §8.2）
        if let d = manual.duration {
            if r.exposure, r.maxDuration >= r.minDuration { manual.duration = min(max(d, r.minDuration), r.maxDuration) } else { manual.duration = nil; dropped.append("シャッター速度") }
        }
        if let i = manual.iso {
            if r.exposure, r.maxISO >= r.minISO { manual.iso = min(max(i, r.minISO), r.maxISO) } else { manual.iso = nil; dropped.append("ISO") }
        }
        if manual.lensPosition != nil, !r.focus { manual.lensPosition = nil; dropped.append("フォーカス") }
        if let a = manual.aperture {
            if r.apertureStops.isEmpty { manual.aperture = nil; dropped.append("絞り") } else { manual.aperture = min(max(a, r.minAperture), r.maxAperture) }
        }
        if manual.kelvin != nil, !(r.whiteBalance && wbGains(device) != nil) {
            manual.kelvin = nil; manual.tint = 0; dropped.append("ホワイトバランス")
        }
        if !dropped.isEmpty {
            announce("この記録形式では選べない値なので、\(dropped.joined(separator: "・"))を自動に戻しました")
        }
        applyManual(device, was: was)
    }

    /// いまのレンズとフォーマットで選べる範囲
    fileprivate static func manualRanges(_ d: AVCaptureDevice, video: Bool) -> ManualRanges {
        var r = ManualRanges()
        let f = d.activeFormat
        r.exposure = d.isExposureModeSupported(.custom)
        r.minISO = f.minISO
        r.maxISO = f.maxISO
        r.minDuration = CMTimeGetSeconds(f.minExposureDuration)
        var maxD = CMTimeGetSeconds(f.maxExposureDuration)
        // ビデオは 1 コマの長さまで（それより長いとコマの数が減る）
        let frame = CMTimeGetSeconds(d.activeVideoMinFrameDuration)
        if video, frame.isFinite, frame > 0 { maxD = min(maxD, frame) }
        r.maxDuration = maxD
        r.focus = d.isLockingFocusWithCustomLensPositionSupported
        // 絞り（F36。iOS 27）：フォーマットの範囲に幅があるときだけ。目盛りはおすすめの段（無ければ 1/3 段ずつ）
        if r.exposure, f.maxLensAperture > f.minLensAperture + 0.01 {
            r.minAperture = f.minLensAperture
            r.maxAperture = f.maxLensAperture
            var stops = f.recommendedLensApertureStops.filter { $0 >= f.minLensAperture - 0.001 && $0 <= f.maxLensAperture + 0.001 }
            if stops.isEmpty {
                var a = f.minLensAperture
                while a < f.maxLensAperture - 0.01 {
                    stops.append(a)
                    a *= powf(2, 1.0 / 6)
                }
                stops.append(f.maxLensAperture)
            }
            r.apertureStops = stops
        }
        // WB：各色の倍率が 1.0〜maxWhiteBalanceGain に入る色温度（色かぶり 0）だけを目盛りに出す（Apple の説明）
        if d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
            let ok = stride(from: Float(2600), through: 8000, by: 200).filter { k in
                gainsInRange(d.deviceWhiteBalanceGains(for: .init(temperature: k, tint: 0)), max: d.maxWhiteBalanceGain)
            }
            if let lo = ok.first, let hi = ok.last {
                r.minKelvin = lo
                r.maxKelvin = hi
                r.whiteBalance = true
            }
        }
        return r
    }

    fileprivate static func gainsInRange(_ g: AVCaptureDevice.WhiteBalanceGains, max m: Float) -> Bool {
        [g.redGain, g.greenGain, g.blueGain].allSatisfy { $0.isFinite && $0 >= 1 && $0 <= m }
    }

    /// 手動の色温度と色かぶりの倍率。範囲の外なら nil（そのまま渡すと例外）
    fileprivate func wbGains(_ d: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains? {
        guard let k = manual.kelvin else { return nil }
        let g = d.deviceWhiteBalanceGains(for: .init(temperature: k, tint: manual.tint))
        return Self.gainsInRange(g, max: d.maxWhiteBalanceGain) ? g : nil
    }

    /// 手動の値をカメラに当てる（キューの上で）。手動から自動にした値だけ自動の方式に戻す
    /// （自動のままの値には触らない。タップの AE/AF ロックを外さないため）
    fileprivate func applyManual(_ d: AVCaptureDevice, was: ManualValues) {
        do {
            try d.lockForConfiguration()
        } catch {
            AppLog.error("カメラの設定を変えられませんでした", error)
            announce("カメラの設定を変えられませんでした。少し待ってからもう一度試してください。")
            manual = ManualValues()
            state.pro.manual = manual
            return
        }
        defer { d.unlockForConfiguration() }
        let r = state.pro.ranges
        // ちらつき防止（F33）：シャッター速度が自動のあいだ、明滅の周期の倍数に合わせる（ISO は自動）
        var flickerD = manual.duration == nil && r.exposure ? flickerTarget(d) : nil
        let wasFlicker = flickerApplied
        // 明るさ（F22）。片方だけ手動は、もう片方に autoExposureDuration / autoISO を渡す（iOS 27 の「優先」の方式）。
        // 対応しない組み合わせを渡すと例外で落ちる（Apple の説明）ので、先に supportsExposureModeCustom で確かめる
        if (manual.exposureManual || flickerD != nil) && r.exposure {
            let f = d.activeFormat
            // 絞りを変えられるとき（F36）は、手動でなければ自動に任せる
            let variable = !r.apertureStops.isEmpty
            let aperture = manual.aperture.map { min(max($0, r.minAperture), r.maxAperture) }
                ?? (variable ? AVCaptureDevice.autoLensAperture : AVCaptureDevice.currentLensAperture)
            func clampTime(_ t: CMTime) -> CMTime {
                // 端はフォーマットの値そのもの（範囲の外を渡すと例外）
                if CMTimeCompare(t, f.minExposureDuration) < 0 { return f.minExposureDuration }
                if CMTimeCompare(t, f.maxExposureDuration) > 0 { return f.maxExposureDuration }
                return t
            }
            func clampISO(_ v: Float) -> Float { min(max(v, f.minISO), f.maxISO) }
            func supported(_ t: CMTime, _ i: Float) -> Bool { f.supportsExposureModeCustom(lensAperture: aperture, duration: t, iso: i) }
            var time = manual.duration.map { clampTime(CMTime(seconds: $0, preferredTimescale: 1_000_000_000)) } ?? AVCaptureDevice.autoExposureDuration
            var iso = manual.iso.map(clampISO) ?? AVCaptureDevice.autoISO
            if manual.exposureManual {
                if !supported(time, iso) {
                    // 片方だけ手動（優先）に対応しないフォーマット：自動の側をいまの実測値で固定し、画面でも手動と分かるようにする
                    if manual.duration != nil, manual.iso == nil {
                        iso = clampISO(d.iso)
                        manual.iso = iso
                        announce("このカメラでは片方だけ手動にできないので、ISO をいまの値で固定しました")
                    } else if manual.iso != nil, manual.duration == nil {
                        time = clampTime(d.exposureDuration)
                        manual.duration = CMTimeGetSeconds(time)
                        announce("このカメラでは片方だけ手動にできないので、シャッター速度をいまの値で固定しました")
                    }
                }
                if !supported(time, iso) {
                    // 両方の数値でも対応しない：呼ばずに自動に戻す
                    manual.duration = nil
                    manual.iso = nil
                    manual.aperture = nil
                    announce("このカメラでは、この明るさの組み合わせを使えないので、自動に戻しました")
                    time = AVCaptureDevice.autoExposureDuration
                    iso = AVCaptureDevice.autoISO
                }
            } else if let s = flickerD {
                let t = clampTime(CMTime(seconds: s, preferredTimescale: 1_000_000_000))
                if supported(t, iso) {
                    time = t
                } else {
                    // シャッター速度だけを決める方式に対応しない：ちらつき防止は使わず自動のまま（理由は 1 回だけ）
                    flickerD = nil
                    let key = "\(flicker.rawValue)|priority"
                    if flickerNoteKey != key { announce("このカメラでは、フリッカー低減（\(flicker.name)）のシャッター速度を ISO の自動と組み合わせられないので、自動のままにします") }
                    flickerNoteKey = key
                }
            }
            if (manual.exposureManual || flickerD != nil), variable {
                d.setExposureModeCustom(lensAperture: aperture, duration: time, iso: iso, completionHandler: nil)
            } else if manual.exposureManual || flickerD != nil {
                d.setExposureModeCustom(duration: time, iso: iso, completionHandler: nil)
            } else if d.isExposureModeSupported(.continuousAutoExposure) {
                d.exposureMode = .continuousAutoExposure
            }
        } else if was.exposureManual || wasFlicker, d.isExposureModeSupported(.continuousAutoExposure) {
            d.exposureMode = .continuousAutoExposure
        }
        flickerApplied = flickerD != nil
        state.pro.flickerDuration = flickerD
        // ピント（F23）
        if let p = manual.lensPosition, r.focus {
            // 手動のピントのあいだは追従（F40）を使わない
            stopTracking(d)
            d.setFocusModeLocked(lensPosition: min(max(p, 0), 1), completionHandler: nil)
        } else if was.lensPosition != nil, !cinematicOn, d.isFocusModeSupported(.continuousAutoFocus) {
            d.focusMode = .continuousAutoFocus
        }
        // WB（F24）
        if manual.kelvin != nil, r.whiteBalance, let g = wbGains(d) {
            d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        } else if was.kelvin != nil || manual.kelvin != nil, d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            // 手動の色が範囲の外になったときも自動に戻す（呼ぶ側が先に理由を出している）
            manual.kelvin = nil
            manual.tint = 0
            d.whiteBalanceMode = .continuousAutoWhiteBalance
        }
        state.pro.manual = manual
    }

    /// ちらつき防止で合わせるシャッター速度（秒）。1 コマに 1 周期も収まらない・フォーマットの範囲の外なら nil（理由を 1 回伝える）
    fileprivate func flickerTarget(_ d: AVCaptureDevice) -> Double? {
        guard flicker != .off else { return nil }
        let frame = CMTimeGetSeconds(d.activeVideoMinFrameDuration)
        let f = d.activeFormat
        let key = "\(flicker.rawValue)|\(frame)"
        guard frame.isFinite, frame > 0, let t = flicker.duration(frame: frame),
              t >= CMTimeGetSeconds(f.minExposureDuration), t <= CMTimeGetSeconds(f.maxExposureDuration) else {
            if flickerNoteKey != key { announce("このフレームレートでは、フリッカー低減（\(flicker.name)）のシャッター速度にできません") }
            flickerNoteKey = key
            return nil
        }
        if flickerNoteKey?.hasSuffix("|priority") != true { flickerNoteKey = nil }
        return t
    }

    /// 1 行の知らせ（画面が 1 回出す）
    fileprivate func announce(_ text: String) {
        state.pro.note = text
        state.pro.noteCount += 1
    }

    /// 手動の値を変える（F22〜F24）。範囲に収めてから当てる。WB は倍率が範囲の外なら変えずに理由を出す
    func setManual(_ change: @escaping @Sendable (inout ManualValues) -> Void) {
        queue.async {
            // 手で変えたら、ピント送りの途中でも止める
            self.rackToken += 1
            self.changeManual(change, fromControl: false)
        }
    }

    /// ピント送り（F34）：今のピントから target（0〜1）へ、duration 秒でなめらかに移す。移し終えたら手動のピントにする
    func rackFocus(to target: Float, duration: Double) {
        queue.async {
            guard let d = self.device, self.state.pro.on, self.state.pro.ranges.focus else { return }
            self.rackToken += 1
            let from = self.manual.lensPosition ?? d.lensPosition
            let steps = max(1, Int(duration * 30))
            self.rackStep(token: self.rackToken, from: from, to: min(max(target, 0), 1), step: 1, steps: steps,
                          interval: duration / Double(steps))
        }
    }

    /// ピント送りの 1 歩（キューの上で）。両端をゆっくりにする
    private func rackStep(token: Int, from: Float, to: Float, step: Int, steps: Int, interval: Double) {
        // 手動のピントに対応しないカメラで lensPosition を指定すると例外で落ちる（Apple の説明）
        guard token == rackToken, let d = device, state.pro.on, d.isLockingFocusWithCustomLensPositionSupported else { return }
        if step >= steps {
            changeManual({ $0.lensPosition = to }, fromControl: false)
            return
        }
        let t = Float(step) / Float(steps)
        let p = from + (to - from) * t * t * (3 - 2 * t)
        do {
            try d.lockForConfiguration()
            stopTracking(d)
            d.setFocusModeLocked(lensPosition: p, completionHandler: nil)
            d.unlockForConfiguration()
        } catch {
            rackToken += 1
            AppLog.error("フォーカスを動かせませんでした", error)
            announce("フォーカスを動かせませんでした。")
            publish()
            return
        }
        queue.asyncAfter(deadline: .now() + interval) {
            self.rackStep(token: token, from: from, to: to, step: step + 1, steps: steps, interval: interval)
        }
    }

    /// 手動の値を変える（キューの上で）。カメラコントロールから変えたときは、そのつまみの値を合わせ直さない
    fileprivate func changeManual(_ change: (inout ManualValues) -> Void, fromControl: Bool) {
        guard let d = device, state.pro.on else { return }
        let before = manual
        var next = manual
        change(&next)
        let r = state.pro.ranges
        // 絞りを変えられないレンズ（F36）では絞りを持たない。持つと明るさの組み合わせが使えず、手動の明るさが自動に戻る
        if r.apertureStops.isEmpty { next.aperture = nil }
        if let s = next.duration { next.duration = min(max(s, r.minDuration), r.maxDuration) }
        if let i = next.iso { next.iso = min(max(i, r.minISO), r.maxISO) }
        next.tint = min(max(next.tint, -150), 150)
        manual = next
        if next.kelvin != nil, wbGains(d) == nil {
            manual.kelvin = before.kelvin
            manual.tint = before.tint
            announce("この色温度とティントの組み合わせは、このカメラでは使えません")
        }
        applyManual(d, was: before)
        if !fromControl { syncControl(d) }
        publish()
    }

    // MARK: カメラコントロール（F30）

    /// プロのあいだ、カメラコントロールに値を割り当てる（対応機種だけ。キューの上で、組み直しのあとに呼ぶ）
    fileprivate func configureControls(_ c: CaptureConfig, device d: AVCaptureDevice) {
        state.pro.controlsSupported = session.supportsControls
        guard session.supportsControls else { return }
        if !controlsDelegateSet {
            // Apple の説明：delegate を渡さないとコントロールが働かない
            session.setControlsDelegate(self, queue: queue)
            controlsDelegateSet = true
        }
        session.beginConfiguration()
        for old in session.controls { session.removeControl(old) }
        activeControl = nil
        controlRange = nil
        controlValues = nil
        controlAssignment = c.control
        lensPicker = nil
        lensPickerPresets = []
        if c.pro && state.pro.on && !cinematicOn, let control = makeControl(c.control, d) {
            if session.canAddControl(control) {
                session.addControl(control)
                activeControl = control
            } else {
                announce("カメラコントロールに\(c.control.name)を割り当てられませんでした")
            }
        } else if !c.pro && (c.mode == .photo || c.mode == .video) {
            addSimpleControls(d)
        }
        session.commitConfiguration()
        syncControl(d)
    }

    /// おまかせのカメラコントロール（F66）：ズーム（AVCaptureSystemZoomSlider）とレンズ（AVCaptureIndexPicker。画面の倍率のボタンと同じ 0.5・1・2…）。
    /// プロは今までどおり割り当てた 1 つ（F30）。組み直しの中（beginConfiguration のあと）で呼ぶ。
    /// ズームのスライダーはカメラが勧める範囲で videoZoomFactor を直接変えるので、倍率に決まりがある構成（ポートレートの奥行きの倍率・
    /// シネマティックの範囲・48MP のレンズの持ち替え・空間ビデオの固定）では出さない（範囲の外の倍率は例外になる・画面と合わなくなる）。
    /// https://developer.apple.com/documentation/avfoundation/avcapturesystemzoomslider
    /// https://developer.apple.com/documentation/avfoundation/avcaptureindexpicker
    private func addSimpleControls(_ d: AVCaptureDevice) {
        // 48MP から標準の大きさに持ち替えているあいだ（past48）も出さない（スライダーが倍率を戻しても、48MP のカメラに戻せない）
        let constrained = !depthZoom.isEmpty || in48 || past48 || zoomLocked
        if !constrained && !cinematicOn {
            // action はスライダーが倍率を変えたときだけメインで呼ばれる。ここでは倍率を変えない（Apple の説明）。画面の倍率の表示だけ合わせる
            let slider = AVCaptureSystemZoomSlider(device: d) { [weak self] factor in
                guard let self else { return }
                self.queue.async { self.zoomChangedByControl(factor) }
            }
            if session.canAddControl(slider) { session.addControl(slider) }
        }
        let presets = state.zoomPresets
        if !constrained && presets.count >= 2 {
            let titles = presets.map { Self.zoomTitle($0) }
            let picker = AVCaptureIndexPicker("レンズ", symbolName: "camera", localizedIndexTitles: titles)
            picker.setActionQueue(queue) { [weak self] i in
                guard let self, self.lensPickerPresets.indices.contains(i) else { return }
                self.applyZoom(display: self.lensPickerPresets[i], ramp: true, allowSwitch: false)
                self.publish()
            }
            if session.canAddControl(picker) {
                session.addControl(picker)
                lensPicker = picker
                lensPickerPresets = presets
                syncLensPicker()
            }
        }
    }

    /// レンズの選択の印を、いまの倍率にいちばん近い倍率に合わせる（queue の上で。picker の action と同じキュー。Apple の説明）
    private func syncLensPicker() {
        guard let picker = lensPicker, !lensPickerPresets.isEmpty else { return }
        let now = state.displayZoom
        let nearest = lensPickerPresets.indices.min { abs(lensPickerPresets[$0] - now) < abs(lensPickerPresets[$1] - now) } ?? 0
        if picker.selectedIndex != nearest { picker.selectedIndex = nearest }
    }

    /// ズームのスライダー（F66）が倍率を変えたとき：画面の倍率の表示とボケの目安を合わせる（queue の上で）
    private func zoomChangedByControl(_ factor: CGFloat) {
        let display = Double(factor) * displayScale
        state.displayZoom = display
        lut.setLive(focal35: 24 * max(display, 0.5))
        syncLensPicker()
        publish()
    }

    private static func zoomTitle(_ z: Double) -> String {
        let r = (z * 10).rounded() / 10
        return r == r.rounded() ? "\(Int(r))×" : String(format: "%.1f×", r)
    }

    private func makeControl(_ a: ControlAssignment, _ d: AVCaptureDevice) -> AVCaptureControl? {
        let r = state.pro.ranges
        switch a {
        case .none:
            return nil
        case .bias:
            return AVCaptureSystemExposureBiasSlider(device: d)
        case .iso:
            guard r.exposure, r.maxISO > r.minISO else { return nil }
            controlRange = r.minISO...r.maxISO
            let s = AVCaptureSlider("ISO", symbolName: "camera.aperture", in: r.minISO...r.maxISO)
            s.setActionQueue(queue) { [weak self] v in self?.changeManual({ $0.iso = v }, fromControl: true) }
            return s
        case .shutter:
            // 1/4 秒より速い段だけ（値は秒の逆数。「1/60」の形で出す）
            let denominators = ProStops.within(ProStops.shutter, min: r.minDuration, max: r.maxDuration)
                .filter { $0 <= 0.25 }.map { Float((1 / $0).rounded()) }.sorted()
            guard r.exposure, denominators.count > 1 else { return nil }
            controlRange = (denominators.first ?? 1)...(denominators.last ?? 1)
            controlValues = denominators
            let s = AVCaptureSlider("シャッター速度", symbolName: "timer", values: denominators)
            s.localizedValueFormat = "1/%@"
            s.setActionQueue(queue) { [weak self] v in
                guard v > 0 else { return }
                self?.changeManual({ $0.duration = 1 / Double(v) }, fromControl: true)
            }
            return s
        case .focus:
            guard r.focus else { return nil }
            controlRange = 0...1
            let s = AVCaptureSlider("フォーカス", symbolName: "scope", in: 0...1, step: 0.01)
            s.setActionQueue(queue) { [weak self] v in self?.changeManual({ $0.lensPosition = v }, fromControl: true) }
            return s
        case .kelvin:
            guard r.whiteBalance, r.maxKelvin > r.minKelvin else { return nil }
            controlRange = r.minKelvin...r.maxKelvin
            let s = AVCaptureSlider("色温度", symbolName: "thermometer.medium", in: r.minKelvin...r.maxKelvin, step: 100)
            s.localizedValueFormat = "%@K"
            s.setActionQueue(queue) { [weak self] v in self?.changeManual({ $0.kelvin = v }, fromControl: true) }
            return s
        }
    }

    /// 画面で変えた値をカメラコントロールのつまみに映す（範囲の中だけ。外を渡すと例外）
    fileprivate func syncControl(_ d: AVCaptureDevice) {
        guard let s = activeControl as? AVCaptureSlider, let range = controlRange else { return }
        var v: Float
        switch controlAssignment {
        case .iso: v = manual.iso ?? d.iso
        case .shutter:
            let sec = manual.duration ?? CMTimeGetSeconds(d.exposureDuration)
            guard sec > 0 else { return }
            v = Float(1 / sec)
        case .focus: v = manual.lensPosition ?? d.lensPosition
        case .kelvin:
            guard let k = manual.kelvin else { return }
            v = k
        case .none, .bias: return
        }
        guard v.isFinite else { return }
        v = min(max(v, range.lowerBound), range.upperBound)
        if let list = controlValues, let near = list.min(by: { abs($0 - v) < abs($1 - v) }) { v = near }
        s.value = v
    }

    /// いまの WB の倍率を色温度と色かぶりに直す。temperatureAndTintValues(for:) は、どれかの倍率が 1.0〜maxWhiteBalanceGain の外だと
    /// 例外を投げて落ちる（Apple の説明。ビルド 46 の実機で、プロにしたとき読み取りで落ちた）。実際の倍率は一瞬範囲の外に出ることがあるので、
    /// Apple の手動カメラの見本（AVCamManual の normalizedGains）と同じく範囲に収めてから直す。数でない倍率のときは nil
    static func temperatureAndTint(_ d: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceTemperatureAndTintValues? {
        let g = d.deviceWhiteBalanceGains
        let m = d.maxWhiteBalanceGain
        guard m >= 1, [g.redGain, g.greenGain, g.blueGain].allSatisfy(\.isFinite) else { return nil }
        func clamp(_ v: Float) -> Float { min(max(v, 1), m) }
        let n = AVCaptureDevice.WhiteBalanceGains(redGain: clamp(g.redGain), greenGain: clamp(g.greenGain), blueGain: clamp(g.blueGain))
        return d.temperatureAndTintValues(for: n)
    }

    /// WB を「いまの色で固定」（F24）。いまの倍率を色温度と色かぶりに直して手動の値にする
    func lockWhiteBalanceToCurrent() {
        queue.async {
            guard let d = self.device, self.state.pro.on, self.state.pro.ranges.whiteBalance else { return }
            guard let tt = Self.temperatureAndTint(d), tt.temperature.isFinite, tt.tint.isFinite else {
                self.announce("いまのホワイトバランスを読み取れませんでした")
                self.publish()
                return
            }
            let before = self.manual
            self.manual.kelvin = (tt.temperature / 10).rounded() * 10
            self.manual.tint = tt.tint.rounded()
            if self.wbGains(d) == nil {
                self.manual = before
                self.announce("いまの色は、このカメラで固定できる範囲の外です")
                self.publish()
                return
            }
            self.applyManual(d, was: before)
            self.publish()
        }
    }
}

/// 写真の出力のシャッター音を消す（docs/03 §2.2.3）。撮影の delegate の willCapturePhotoFor で呼ぶ。
/// 本体の撮影（PhotoProcessor）とプロの試験（ProTestProcessor）は、必ずここを通す。
enum ShutterSound {
    static func suppress() {
        // 撮影の直前にシステムのシャッター音（1108）を破棄する。Phase 0 で日本モデルの実機で無音を確かめた方式。
        // Apple の公式資料に無い挙動なので、効かなくなったら動画フレームの切り出し（約 12MP）に差し替える。
        AudioServicesDisposeSystemSoundID(1108)
    }
}

/// 1 枚ごとの撮影の受け取り。無音化はここで行う（docs/03 §2.2.3、方式の差し替えの境界）。
private final class PhotoProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private let willCapture: @MainActor () -> Void
    private let completion: (CaptureResult) -> Void
    private let focus: CGPoint?
    private var photo: CapturedPhoto?
    /// 撮れなかったときの知らせ（CameraModel が出す）
    static let failedText = "写真を撮れませんでした。もう一度押してください。"

    init(willCapture: @escaping @MainActor () -> Void, focus: CGPoint? = nil, completion: @escaping (CaptureResult) -> Void) {
        self.willCapture = willCapture
        self.focus = focus
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        ShutterSound.suppress()
        let cb = willCapture
        Task { @MainActor in cb() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            AppLog.error("写真の処理", error)
        } else if let d = photo.fileDataRepresentation() {
            self.photo = CapturedPhoto(data: d, isProxy: false, isRAW: photo.isRawPhoto, depth: photo.depthData, focus: focus)
        } else {
            AppLog.note("写真のデータを取り出せなかった")
        }
    }

    /// 後から仕上げる方式（24MP）：仮の画像を受け取る。写真アプリに渡すと、写真アプリが仕上げる
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCapturingDeferredPhotoProxy deferredPhotoProxy: AVCaptureDeferredPhotoProxy?, error: Error?) {
        if let error {
            AppLog.error("後から仕上げる写真の処理", error)
        } else if let d = deferredPhotoProxy?.fileDataRepresentation() {
            photo = CapturedPhoto(data: d, isProxy: true)
        } else {
            AppLog.note("後から仕上げる写真のデータを取り出せなかった")
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let photo {
            completion(.success(photo))
        } else {
            if let error { AppLog.error("写真の撮影", error) }
            // システムの文は見せない（記録に残した）。何をすればよいかだけを伝える
            completion(.failure(Self.failedText))
        }
    }
}

// カメラコントロール（F30）。Apple の説明では、delegate を渡さないとコントロールが働かない。
// 全画面の表示のあいだ、画面の操作の帯を閉じる（つまみと重ねない）
extension CaptureEngine: AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}

    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {
        state.pro.controlsFullscreen = true
        publish()
    }

    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {
        state.pro.controlsFullscreen = false
        publish()
    }

    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {
        state.pro.controlsFullscreen = false
        publish()
    }
}

/// 1 回の撮影で何枚も届く撮り方（ブラケット F27・全レンズ F55）の受け取り。無音の処理は本体と同じく ShutterSound を通す
private final class BracketProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private let willCapture: @MainActor () -> Void
    private let each: @MainActor (CapturedPhoto) -> Void
    private let completion: (Int, String?) -> Void
    private var delivered = 0
    private var errorText: String?

    init(willCapture: @escaping @MainActor () -> Void, each: @escaping @MainActor (CapturedPhoto) -> Void,
         completion: @escaping (Int, String?) -> Void) {
        self.willCapture = willCapture
        self.each = each
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        ShutterSound.suppress()
        let cb = willCapture
        Task { @MainActor in cb() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            AppLog.error("続けて届く写真の処理", error)
            errorText = PhotoProcessor.failedText
        } else if let d = photo.fileDataRepresentation() {
            delivered += 1
            let p = CapturedPhoto(data: d, isProxy: false, isRAW: photo.isRawPhoto)
            let cb = each
            Task { @MainActor in cb(p) }
        } else {
            AppLog.note("続けて届く写真のデータを取り出せなかった")
            errorText = PhotoProcessor.failedText
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error { AppLog.error("続けて届く写真の撮影", error) }
        completion(delivered, errorText ?? (error == nil ? nil : PhotoProcessor.failedText))
    }
}

/// プレビューのフレームから紙の四隅を探す（F7）。毎フレームは処理せず、間引いて Vision に渡す（docs/03 §3）
private final class DocumentDetector: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "shizuka.document.detect", autoreleaseFrequency: .workItem)
    var onQuad: (@MainActor (DocQuad?) -> Void)?
    // 下の値はどれもこのキューだけで使う
    /// フレームが縦持ちの向きに回してあるか（回せないときは Vision に向きを伝える）
    private var frameIsUpright = true
    /// 検出の間隔（秒）。端末が熱いあいだは、間をあけて軽くする
    private var interval = DocumentDetector.normalInterval
    private static let normalInterval = 0.12
    private static let hotInterval = 0.3
    private var last = Date.distantPast
    /// 最後に「見つからない」と知らせた（見つかるまで、もう知らせない）
    private var lost = false

    func reset() {
        queue.async {
            self.last = .distantPast
            self.lost = false
        }
    }

    func setUpright(_ on: Bool) {
        queue.async { self.frameIsUpright = on }
    }

    func setHot(_ on: Bool) {
        queue.async { self.interval = on ? Self.hotInterval : Self.normalInterval }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(last) >= interval, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        last = now
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.7
        request.minimumAspectRatio = 0.3
        request.minimumSize = 0.25
        request.quadratureTolerance = 25
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: frameIsUpright ? .up : .right, options: [:])
        var quad: DocQuad?
        if (try? handler.perform([request])) != nil, let o = request.results?.first {
            quad = DocQuad(topLeft: o.topLeft, topRight: o.topRight, bottomRight: o.bottomRight, bottomLeft: o.bottomLeft)
        }
        if quad == nil, lost { return }
        lost = quad == nil
        let cb = onQuad
        Task { @MainActor in cb?(quad) }
    }
}

/// QR の読み取り（F8）。同じ内容は続けて送らない（画面のバナーが点滅しないように、消すのは画面側の時間で決める）
private final class QRReader: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "shizuka.qr", autoreleaseFrequency: .workItem)
    var onRead: (@MainActor (ReadCode) -> Void)?
    /// 追従（F40）で追っている物の範囲（このキューから呼ぶ）
    var onTrackedBounds: ((CGRect?) -> Void)?
    /// 顔・体・犬猫の枠（F63）
    var onSubjects: (@MainActor ([DetectedSubject]) -> Void)?
    /// 枠を最後に送った時刻と、そのとき何かあったか（このキューだけで使う）
    private var subjectsSentAt: CFTimeInterval = 0
    private var subjectsShown = false

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        if output.metadataObjectTypes.contains(where: { DetectedSubject.objectTypes.contains($0) }) {
            let subjects = metadataObjects.compactMap(DetectedSubject.init)
            let now = CACurrentMediaTime()
            // 0.1 秒に 1 回まで。無くなったときはすぐ消す
            if (subjects.isEmpty && subjectsShown) || (!subjects.isEmpty && now - subjectsSentAt >= 0.1) {
                subjectsSentAt = now
                subjectsShown = !subjects.isEmpty
                let cb = onSubjects
                Task { @MainActor in cb?(subjects) }
            }
        }
        if output.metadataObjectTypes.contains(.focusTrackedObject) {
            let tracked = metadataObjects.first { $0 is AVMetadataFocusTrackedObject }
            onTrackedBounds?(tracked?.bounds)
        }
        // 最初に読めたコード 1 つ（QR・バーコード。F53）。中身が無いものは使わない
        let codes = metadataObjects.compactMap { $0 as? AVMetadataMachineReadableCodeObject }
        guard let code = codes.lazy.compactMap({ o -> ReadCode? in
            guard let kind = CodeKind(o.type), let text = o.stringValue, !text.isEmpty else { return nil }
            return ReadCode(kind: kind, text: text)
        }).first else { return }
        let cb = onRead
        Task { @MainActor in cb?(code) }
    }
}

/// 1 本ごとの録画の受け取り
private final class MovieRecorder: NSObject, AVCaptureFileOutputRecordingDelegate {
    private let started: () -> Void
    /// 一時停止した（true）・再開した（false）。F58
    private let paused: (Bool) -> Void
    private let finished: (RecordingResult) -> Void

    init(started: @escaping () -> Void, paused: @escaping (Bool) -> Void, finished: @escaping (RecordingResult) -> Void) {
        self.started = started
        self.paused = paused
        self.finished = finished
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        started()
    }

    // 止めた・戻したのが本当に効いたとき（iOS 18。どのスレッドで呼ばれるかは決まっていない）
    // https://developer.apple.com/documentation/avfoundation/avcapturefileoutputrecordingdelegate/fileoutput(_:didpauserecordingto:from:)
    func fileOutput(_ output: AVCaptureFileOutput, didPauseRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        paused(true)
    }

    // https://developer.apple.com/documentation/avfoundation/avcapturefileoutputrecordingdelegate/fileoutput(_:didresumerecordingto:from:)
    func fileOutput(_ output: AVCaptureFileOutput, didResumeRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        paused(false)
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        guard let error else {
            finished(.recorded(outputFileURL, note: nil))
            return
        }
        let ns = error as NSError
        // 途中で止まっても、そこまでが使えるファイルなら保存する（黙って捨てない）
        if (ns.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) == true {
            let note: String
            switch AVError.Code(rawValue: ns.code) {
            case .diskFull:
                note = "空き容量がなくなったので、録画を止めました。"
            case .maximumFileSizeReached, .maximumDurationReached:
                note = "録画できる長さの上限に達したので、録画を止めました。"
            default:
                AppLog.error("録画が途中で止まった", error)
                note = "録画が途中で止まりました。"
            }
            finished(.recorded(outputFileURL, note: note))
        } else {
            try? FileManager.default.removeItem(at: outputFileURL)
            AppLog.error("録画", error)
            finished(.failure("録画できませんでした。もう一度押してください。"))
        }
    }
}
