import AVFoundation
import CoreLocation
import ImageIO
import Observation
import Photos
import UIKit

/// カメラ画面の状態。CaptureEngine から受け取った状態を持ち、画面の操作を CaptureEngine に頼む。
@MainActor
@Observable
final class CameraModel {
    enum Permission { case unknown, allowed, denied }

    let engine = CaptureEngine()
    /// 前後同時撮影（F16）。オンのあいだは engine を止めて、こちらを動かす。
    /// カメラのセッションと描く仕組みを持つので、初めて使うときに作る（起動のたびに、使わない分まで作らない）
    @ObservationIgnored private(set) lazy var dual = makeDual()
    /// 作ってある同時撮影。作る前に変えた設定は、動かすとき（syncBackend）にまとめて渡す
    @ObservationIgnored private(set) var madeDual: DualCamera?
    /// いま動かしているのが同時撮影か
    private(set) var dualRunning = false
    /// 同時撮影で、前のカメラを大きい画面にしているか（オンにするたびに後ろが大きい画面で始まる）
    private(set) var dualSwapped = false
    /// 同時撮影を写真（F48）の形式で動かしているか
    @ObservationIgnored private var dualPhotoRunning = false
    /// カメラごとの同時撮影（F68。超広角・広角・望遠・前から選んだ 2〜4 つ）。写真の同時で「カメラごと」を選んだとき、dual の代わりに動かす
    @ObservationIgnored private(set) lazy var quad = makeQuad()
    /// 同時撮影のうち、いま動かしているのがカメラごとの同時撮影か（dualRunning も true）
    private(set) var quadRunning = false
    /// プレビューに重ねて出している同時撮影の画（下から順に）。小窓とカメラごとを入れ替えるあいだは、前の最後の画の上に新しい画を重ねる。
    /// やめたあとも、ふつうのカメラの画が出るまで最後の画を残す（黒い画面を挟まない）
    private(set) var dualShown: [DualPreview] = []

    enum DualPreview {
        /// 小窓（F48）
        case window
        /// カメラごと（F68）
        case each
    }
    /// ポートレートの 48MP を撮れないと知らせたカメラ（前なら true。T6）
    @ObservationIgnored private var portrait48Noted: Bool?
    /// カメラごとの同時撮影で、最後に動いた組（選び直した組が負荷で動かなかったとき、ここへ戻す）
    @ObservationIgnored private var quadLastGood: Set<QuadCamera.Lens>?
    let library = PhotoLibrary()
    /// 水準器と、端末が止まっているか（F43 長時間露光・F46 星空）。CMMotionManager はアプリに 1 つにするので、ここで持つ
    let level = LevelMonitor()
    /// 撮影場所（F11。設定でオンにして許可があるときだけ付ける）
    let location = LocationRecorder()
    /// 書類モード（F7）
    let doc = DocumentSession()
    let settings: AppSettings
    /// アプリ本体か、ロック中の拡張か（F10）
    let host: HostActions
    /// ロック中の拡張から開いたアプリで、設定画面を出してほしいとき true
    var wantsSettings = false
    /// ロック中の拡張から開いたアプリで、ビューアを出してほしいとき true
    var wantsViewer = false

    /// カメラの状態。変わった項目を読んでいる画面だけが作り直される（CameraBoard）
    let cam = CameraBoard()

    /// 届いた状態に替える
    private func replaceCam(_ s: CameraState) {
        let wasRunning = cam.running
        var s = s
        // 同時撮影のあいだだけ「ポートレート」やライトのボタンが消えないように
        if s.dual { s.keepDeviceFacts(of: cam.state) }
        cam.set(s)
        // カメラが止まったら（中断・裏へ回った・エラー）タイマーをやめる。止まったカメラでは撮れない（L11）
        if wasRunning, !s.running, countdown != nil {
            cancelCountdown()
            show(notice: "カメラが止まったので、タイマーをやめました")
        }
    }
    /// 記録の向き（写真・ビデオを録る向きと同じ値。90 が縦持ち、0・180 が横持ち）。構図の線と枠（F32）を回すのに使う
    private(set) var captureAngle: Double = 90
    /// いまの記録が横向きか。前後同時撮影（F16）はいつも縦で録るので縦
    var capturesLandscape: Bool {
        guard !dualRunning else { return false }
        let a = captureAngle.truncatingRemainder(dividingBy: 180)
        return abs(a) < 45 || abs(a) > 135
    }
    private(set) var permission: Permission = .unknown
    /// 直近の写真のサムネイル（無ければ空の枠）
    private(set) var thumbnail: UIImage?
    /// フィルム（F70）で現像している枚数（サムネイルに「現像中」を出す）
    private(set) var developing = 0
    /// この機種の背面のカメラで ProRAW を撮れると分かった（フィルム（F70）を使えるか。起動して写真で動いたときに確かめる）
    private(set) var proRAWDevice = false
    /// 仕上げ中（撮ってから保存が終わるまで）の枚数。0 から 1 になったら裏で動き続ける仕事を始め、0 に戻ったら終える
    /// （仕上げの途中でアプリが裏へ回っても、保存まで終える。L8）
    private(set) var inFlight = 0 {
        didSet {
            if oldValue == 0, inFlight > 0, photoBackgroundEnd == nil {
                photoBackgroundEnd = host.beginBackgroundWork("写真の保存")
            } else if inFlight == 0, let end = photoBackgroundEnd {
                photoBackgroundEnd = nil
                end()
            }
        }
    }
    @ObservationIgnored private var photoBackgroundEnd: (@MainActor () -> Void)?
    /// 撮れたときの合図（画面を一瞬暗くする）を出す回数。変わるたびに画面が反応する
    private(set) var flashCount = 0
    /// ピントの枠（画面の座標）と、出した時刻
    private(set) var focusPoint: CGPoint?
    private(set) var focusStamp = Date()
    /// 被写体の追従（F40）で追っている物の枠（画面の座標）。追っていなければ nil
    private(set) var trackedRect: CGRect?
    /// 顔・体・犬猫の枠（F63。画面の座標）。出していなければ空
    private(set) var subjectBoxes: [SubjectBox] = []
    /// プレビューの層（追っている物の位置を画面の座標に直すのに使う）
    @ObservationIgnored private weak var previewLayer: AVCaptureVideoPreviewLayer?
    /// タイマーのカウント中の残り秒
    private(set) var countdown: Int?
    /// 画面の上に一時的に出す知らせ（保存できなかったときなど）
    private(set) var notice: String?
    /// 失敗の知らせ（A7）。時間で消さない（show(failure:)）
    private(set) var failure: String?

    // ビデオ（F2）
    /// 録り始めた時刻（経過時間の表示に使う）。録画中でなければ nil
    private(set) var recordStart: Date?
    /// 録り始めたときの場所。録画中に画面を離れると場所を追うのをやめるので、保存のときに読み直さず、これを使う
    @ObservationIgnored private var recordLocation: CLLocation?
    /// 保存している途中のビデオの数（ビューアが、終わったら読み直すのに使う）
    private(set) var savingVideos = 0
    /// 仕上げ・保存の途中の写真とビデオの数
    var finishing: Int { inFlight + savingVideos }
    /// 録画を止める操作をして、終わるのを待っているあいだ true（recordBusy を戻す目安）
    @ObservationIgnored private var stoppingRecording = false
    /// 録画を一時停止した時刻（F58。止めていなければ nil）。再開したら、止めていた長さだけ recordStart を後ろへずらす
    /// （経過時間・通しのタイムコード・録った長さが止めていたあいだを数えないように）
    private(set) var recordPausedAt: Date?
    /// 録画の開始・終了の処理中（二度押しを防ぐ）
    private(set) var recordBusy = false
    /// 空き容量が少ないときの、録れる残りの分数の見積もり（少なくなければ nil）
    private(set) var lowSpaceMinutes: Int?
    /// 録画が途中で止まったときの知らせ（アラートで出す。design-spec §2）
    var recordingAlert: String?
    /// マイクの許可が無い（録画は音なしで続ける。design-spec §2）
    private(set) var micDenied = false
    /// 写真アプリへの保存を断られている（A5。カメラ画面に帯を出し続ける）
    private(set) var photoSaveDenied = false
    /// タイムラプス（F33）で撮ったコマの数
    private(set) var timelapseFrames = 0
    /// 録画中に画面を暗くしている（F33）。最初に触れると元に戻る（録画は止めない）
    var screenDimmed = false
    /// このテイクの始まりのタイムコード（秒。F35）
    var takeStartTimecode: Double = 0
    /// 直前に録ったテイク（F35。S-03-slate の上）
    var lastTake: TakeRecord?

    /// マイクの抜き差しの知らせ（F17）
    @ObservationIgnored private var routeObserver: NSObjectProtocol?
    /// start() の途中（二重に動かさない）と、呼ばれた回数（続けて呼ばれたら、最後のものだけを進める）
    private var starting = false
    @ObservationIgnored private var startCount = 0
    /// stop() で止めるよう頼んでから、次に start() するまで true。
    /// エンジンは止め終えてから running=false を届けるので、その前に戻ってきた start() が
    /// cam.running（まだ true）を見て何もせず、カメラが止まったままになるのを防ぐ
    private var stopRequested = false
    private var countdownTask: Task<Void, Never>?
    private var pinchBase: Double?
    /// 同時撮影でつまんでいるカメラと、つまみ始めたときの倍率
    private var lensPinch: (lens: QuadCamera.Lens, base: Double)?
    private var dragStartBias: Float = 0
    private var dragging = false
    private var noticeTask: Task<Void, Never>?
    /// 録画中に読まずにためた知らせ（A3。止めたあとにまとめて読む）
    @ObservationIgnored private var pendingAnnouncements: [String] = []
    /// 空き容量の直近の値と、読んだ時刻（C5）
    @ObservationIgnored private var freeCache: Int64?
    @ObservationIgnored private var freeReadAt: Date?
    @ObservationIgnored private var freeReading = false
    /// 追従の枠を最後に画面へ出した時刻（C4）
    @ObservationIgnored private var lastTrackedDraw: CFTimeInterval = 0
    /// 起動してから ProRAW を撮れるかを確かめたか（B9）
    @ObservationIgnored private var rawChecked = false
    /// ポートレート・シネマティックが反対側のカメラで動いていると知らせた（同じことを何度も出さない。D3）
    @ObservationIgnored private var sideFallbackNoted = false
    private var spaceTask: Task<Void, Never>?
    /// 録画中に写真を自動で撮る（F42）
    private var autoStillTask: Task<Void, Never>?
    /// 録画を閉じて写真アプリに入れ終えるまで、裏へ回っても動き続けるための仕事（終えるときに呼ぶ。A3）
    @ObservationIgnored private var recordBackgroundEnd: (@MainActor () -> Void)?
    /// 直近の録画の 1 秒あたりのバイト数（空き容量の見積もりに使う）
    private var bytesPerSecond: Double?

    // 数値の帯（DESIGN.md の案 B。設定「数値を表示」）
    /// いまの露出の値。帯を出していない・読めないときは nil
    private(set) var exposure: ExposureReading?
    /// 下の帯の「残り」の文（例「残り 約 2,400 枚」「残り 約 1 時間 39 分」）
    private(set) var remainingText: String?
    /// 下の帯の電池の残り（F37。例「電池 85%」）。帯を出していない・読めないときは nil
    private(set) var batteryText: String?
    private var hudTask: Task<Void, Never>?
    /// 直近に保存した写真の大きさと、そのときの記録形式（残り枚数の見積もりに使う。形式が変わったら使わない）
    private var lastPhotoBytes: (bytes: Int, key: String)?

    /// 写真 1 枚の大きさが変わる設定（モード・記録形式・縦横比・年代の保存の大きさ）
    private var photoSizeKey: String {
        "\(settings.mode.rawValue)|\(cam.formatLabel)|\(settings.aspect.rawValue)|\(eraPhotoSize?.label ?? "")"
    }

    /// 空き容量の注意を出す目安（録れる残りがこの分数を切ったら）
    static let lowSpaceThresholdMinutes = 15.0

    /// 仕上げ中にさらに撮れる上限（これ以上はシャッターを薄くして待つ。docs/01 §6）
    static let maxInFlight = 3
    var shutterEnabled: Bool {
        permission == .allowed && cam.running && !swappingCameras && inFlight < Self.maxInFlight && (!usesPhotoOutputNow || photoOutputReady)
    }

    // MARK: - 写真の出力の準備（F57）

    /// 写真の出力が次の 1 枚をすぐ受けられるか（AVCapturePhotoOutputReadinessCoordinator が知らせる値）
    private(set) var photoReadiness: AVCapturePhotoOutput.CaptureReadiness = .sessionNotRunning
    @ObservationIgnored private var readinessCoordinator: AVCapturePhotoOutputReadinessCoordinator?
    @ObservationIgnored private var readinessWatcher: ReadinessWatcher?

    /// いまのシャッターが写真の出力で撮るか（写真モードで、コマから作る撮り方・前後同時でないとき）
    /// 無音の備え（F69）では写真の出力を使わない
    private var usesPhotoOutputNow: Bool { !SilentFallback.framesOnly && settings.mode == .photo && !framePhotoOn && !dualRunning }

    /// 写真の出力が受けられない（撮影の準備中・仕上げで詰まっている）あいだはシャッターを押せなくする。
    /// セッションが止まっている値は cam.running で見ているので、ここでは止めない
    /// https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/capturereadiness-swift.enum
    private var photoOutputReady: Bool {
        switch photoReadiness {
        case .ready, .sessionNotRunning: return true
        case .notReadyMomentarily, .notReadyWaitingForCapture, .notReadyWaitingForProcessing: return false
        @unknown default: return true
        }
    }
    var recordEnabled: Bool { permission == .allowed && cam.running && !swappingCameras && !recordBusy }

    /// 空間ビデオを選んでいて、縦に持っている（横に持つまで録らない。Apple の決まり。B9）
    var spatialNeedsLandscape: Bool {
        settings.mode == .video && cam.video?.kind == .spatial && !capturesLandscape
    }

    var isVideo: Bool { settings.mode == .video }
    var isDocument: Bool { settings.mode == .document }
    /// タイムラプス（F33）
    var isTimelapse: Bool { isVideo && timelapseOn }
    /// 縦横比を使うか（F14）。写真のモードで、ProRAW でないとき
    var showsAspect: Bool { settings.mode == .photo && !rawOn && !bayerOn && !panoramaOn }

    /// 画面の設定から作る、カメラに頼む構成
    var config: CaptureConfig {
        // 4:3 以外の縦横比では 24MP（後から仕上げる方式）を切り抜けないので 48MP で撮る（F14。仮の画像は写真アプリが仕上げるため）
        // LUT（F15）も同じ理由（仮の画像には当てられない）で 48MP にする
        // 写り（F19）も同じ
        let needsPixels = settings.aspect != .r4x3 || lutActive || lookActive
        var res: PhotoResolution = (needsPixels && !settings.raw && settings.photoResolution == .mp24) ? .mp48 : settings.photoResolution
        // フィルム（F70）は ProRAW で撮る：48MP を選んでいれば 48MP、それ以外は機種の標準（12MP。ProRAW は 24MP と組めない）
        let film = filmActive
        if film { res = settings.photoResolution }
        let mic = currentMic
        return CaptureConfig(mode: settings.mode, front: settings.front, photoResolution: res, video: videoSpec,
                             raw: (settings.raw || film) && settings.mode == .photo && !portraitOn && !panoramaOn && !SilentFallback.framesOnly,
                             noAudio: mic == .silent, manualAudio: MicRouter.needsManualSession(mic), mixAudio: settings.mixAudio,
                             windNoise: settings.windNoise && MicRouter.isBuiltIn(mic),
                             lut: lutActive, portrait: portraitOn, look: lookActive,
                             previewDepth: portraitOn && lookSelection.lens != nil,
                             portrait48: portraitOn && settings.portrait48,
                             // 無音の備え（F69）：写真はコマから作るので、24MP・48MP を使わない
                             standardPhoto: lockedStandard || eraSmallPhoto || framePhotoOn || allLensesWanted || SilentFallback.framesOnly,
                             pro: proActive, proLens: settings.proLens, pro48: settings.proPhoto48 && !framePhotoOn && !SilentFallback.framesOnly,
                             assist: proActive && assistOptions.any, lutMonitor: lutMonitorOnly,
                             bayer: bayerWanted,
                             // カメラコントロールで写真の ISO・シャッター速度を手動にしない（A1。無音を確かめるまで）
                             control: !manualExposureAllowed && [ControlAssignment.iso, .shutter].contains(settings.controlAssignment) ? ControlAssignment.none : settings.controlAssignment,
                             codec: proCodec, proRes: Experimental.enabled ? settings.proResKind : .hq,
                             bitrate: proVideo && Experimental.enabled ? settings.bitrate : nil,
                             stabilization: proVideo && Experimental.enabled ? settings.stabilization : nil,
                             flicker: proVideo && Experimental.enabled ? settings.flicker : .off,
                             audio: proVideo && Experimental.enabled ? settings.audioRecord : nil,
                             mirrorFront: settings.mirrorFront, distortionCorrection: settings.distortionCorrection,
                             smudgeDetection: settings.smudgeNotice, tracking: proActive && settings.proTracking,
                             night: nightOn, longExposure: longExposureOn, bestShot: bestShotOn, panorama: panoramaOn,
                             coach: coachWanted, allLenses: allLensesWanted,
                             fastBurst: Experimental.enabled && !SilentFallback.framesOnly && settings.burst && settings.mode == .photo && !portraitOn && !framePhotoOn && !dualPhotoOn && !film,
                             contentAwareDistortion: settings.contentAwareDistortion,
                             lowLightNR: settings.lowLightVideoNR, autoFrameRate: settings.autoVideoFrameRate && !proActive,
                             cinematicRefocus: cinematicRefocusOn,
                             micChannels: micChannelsWanted, audioZoom: settings.audioZoom,
                             subjectBoxes: subjectBoxesWanted, lensSwitchOnlyOnZoom: settings.lensSwitchOnlyOnZoom,
                             handSignal: handTimerWanted)
    }

    /// プロの通常のビデオ（F33 の形式・ビットレート・手ぶれ補正・ちらつき防止を使う）
    var proVideo: Bool { proActive && settings.mode == .video && settings.videoKind == .normal }

    /// プロのビデオの形式（F33）。無音を確かめていない H.264・ProRes の種類は Experimental.enabled のときだけ（A1）
    var proCodec: VideoCodecChoice { Experimental.enabled ? settings.videoCodec : .hevc }

    /// 写真で手動の明るさ（シャッター速度・ISO）を使えるか。無音を確かめるまでは Experimental.enabled のときだけ（A1）
    var manualExposureAllowed: Bool { Experimental.enabled || settings.mode != .photo }

    // MARK: - おまかせ／プロ（F21。docs/06 §5.3・§8.2）

    /// プロを出せるモードか：写真・ビデオ・スロー。書類・ポートレート・シネマティック・空間ビデオ・前後同時は出さない。
    /// ロック中の拡張はいつもおまかせで始める（docs/06 §7.5）
    var proAllowedMode: Bool {
        guard !host.locked else { return false }
        switch settings.mode {
        // 写真の前後同時（F48）もプロを出さない（ビデオの同時と同じ。B5）
        case .photo: return !portraitOn && !panoramaOn && !wantsDual
        // タイムラプスは Experimental.enabled のときだけ（T1）
        case .video: return (settings.videoKind == .normal || settings.videoKind == .slow
                             || (settings.videoKind == .timelapse && Experimental.enabled)) && !wantsDual
        case .document: return false
        }
    }

    /// いまプロで撮っている（選んでいて、プロを出せるモードにいる）
    var proActive: Bool { settings.pro && proAllowedMode }

    /// プロの切り替えを出すか。録画中は出さない（docs/06 §8.2）
    var showsProToggle: Bool { Experimental.proOffered && proAllowedMode && !cam.recording && permission == .allowed && cam.running }

    /// おまかせ ↔ プロ。プロに入るときは、いまの倍率に近いレンズにする。値は自動から（手動の値は持ち越さない）
    /// fromSettings：設定（S-07）の「撮り方」から。録画中でなければ、切り替えを出していないモードでも選んだことを覚える
    func setPro(_ on: Bool, fromSettings: Bool = false) {
        guard Experimental.proOffered || !on, fromSettings ? !cam.recording : showsProToggle, settings.pro != on else { return }
        cancelCountdown()
        if burstTask != nil { burstEnd() }
        focusPoint = nil
        settings.pro = on
        if on, proAllowedMode, !cam.front, let near = Self.nearestLens(to: cam.displayZoom, in: cam.lensStops) {
            settings.proLens = near.lens
            applyConfig(zoom: near.zoom)
        } else {
            applyConfig()
        }
        // LUT はプロのときだけ当てる（docs/06 の決定）。選んだ LUT は設定に覚えたまま。applyConfig が LUT の中身も渡し直す
    }

    /// いまの倍率に近いレンズ（倍率の比で比べる）
    static func nearestLens(to zoom: Double, in stops: [LensStop]) -> LensStop? {
        stops.min { abs(log(max($0.zoom, 0.01) / max(zoom, 0.01))) < abs(log(max($1.zoom, 0.01) / max(zoom, 0.01))) }
    }

    /// プロのレンズを選ぶ（倍率のボタン）。ピントは自動に戻す（docs/06 §8.2）
    func chooseProLens(_ stop: LensStop) {
        // 夜（F41）でコマを集めているあいだは替えない（別のレンズのコマが混ざり、固定した明るさも戻せなくなる）
        guard proActive, !cam.recording, nightProgress == nil, cam.pro.lens != stop.lens else { return }
        cancelCountdown()
        focusPoint = nil
        settings.proLens = stop.lens
        applyConfig(zoom: stop.zoom)
        // レンズを替えるとピントは自動に戻る（docs/06 §8.2）。2 秒で消える（design-spec §9）
        show(notice: "\(stop.lens.name)（\(stop.zoom.zoomLabel) 倍）に替えました。フォーカスは AF です", seconds: 2)
    }

    // MARK: - 確認の表示（F25）。プレビューに重ねるだけで記録には写らない

    /// 音声のレベル（F28。プロのビデオで、音を入れるときだけ）
    private(set) var audioLevels: [AudioLevel]?

    /// いま描いている確認の表示（AssistAnalyzer から）
    private(set) var assistFrame: AssistFrame?

    var assistOptions: AssistOptions {
        AssistOptions(peaking: settings.peaking, zebra: settings.zebra,
                      histogram: settings.histogram, waveform: settings.waveform,
                      color: settings.peakingColor, zebraLevel: Double(settings.zebraLevel) / 100,
                      falseColor: settings.falseColor)
    }

    /// 選んだ確認の表示を解析に渡す。出力をつなぐか外すかが変わるときは組み直す（録画中は組み直さない）
    func pushAssist() {
        engine.assist.set(options: proActive ? assistOptions : AssistOptions())
    }

    func assistChanged() {
        pushAssist()
        let want = proActive && assistOptions.any
        if want != cam.pro.assistAttached && !cam.recording { applyConfig() }
    }

    // MARK: - 手動の値（F22〜F24）。アプリでは覚えない（毎回自動から。docs/06 §8.1）

    func setShutter(_ seconds: Double?) {
        guard manualExposureAllowed || seconds == nil else { return }
        engine.setManual { $0.duration = seconds }
    }
    func setISO(_ iso: Float?) {
        guard manualExposureAllowed || iso == nil else { return }
        engine.setManual { $0.iso = iso }
    }
    /// シャッター速度と ISO を両方自動に戻す（露出計の「自動に戻す」）
    func autoExposure() { engine.setManual { $0.duration = nil; $0.iso = nil } }
    func setLensPosition(_ p: Float?) { engine.setManual { $0.lensPosition = p } }
    /// 絞り（F36。絞りを変えられる機種だけ）
    func setAperture(_ a: Float?) {
        guard Experimental.enabled || a == nil else { return }
        engine.setManual { $0.aperture = a }
    }
    func setWhiteBalance(kelvin: Float?, tint: Float) { engine.setManual { $0.kelvin = kelvin; $0.tint = kelvin == nil ? 0 : tint } }
    func lockWhiteBalanceToCurrent() { engine.lockWhiteBalanceToCurrent() }
    /// 明るさの補正（EV の帯。F22）
    func setBias(_ bias: Float) { engine.setExposureBias(bias) }
    /// シャッター速度と ISO が両方手動（EV の場所が露出計になる。design-spec §9）
    /// ProRAW で撮る：選んでいて、いまのカメラで使えるとき。前面など使えないカメラでは、覚えている ProRAW を HEIF として扱う
    var rawOn: Bool { settings.raw && cam.rawAvailable }
    /// RAW（合成なし。F26）で撮る（選んでいて、プロの写真で、ProRAW でない）
    var bayerWanted: Bool { Experimental.enabled && !SilentFallback.framesOnly && proActive && settings.mode == .photo && settings.proBayer && !rawOn }
    /// RAW（合成なし）で撮っている、または撮ろうとしている（LUT・写り・縦横比を当てない）
    var bayerOn: Bool { bayerWanted && cam.pro.bayerAvailable }
    /// 外部ストレージ（F29）
    let external = ExternalStorage()
    /// 外部ストレージに録れる構成か：プロのビデオで、MovieFileOutput で録るとき（LUT・写りを当てる録画は本体）
    var externalRecordable: Bool {
        proActive && settings.mode == .video && external.device != nil && !dualRunning
            // タイムラプスも自前で書く録画なので本体だけ（B1）
            && settings.videoKind != .timelapse
            && !((lutActive && !lutMonitorOnly) || lookActive || cinematicOn)
    }
    /// 次の録画を外部ストレージに録る
    var recordsExternal: Bool { externalRecordable && settings.recordExternal }
    /// 録画中の外部ストレージの場所（終わったら書き込みの許可を返す）
    private var externalRecording: URL?

    /// ブラケット（F27）で撮る
    var bracketOn: Bool { Experimental.enabled && proActive && settings.mode == .photo && settings.bracket && cam.pro.bracketMax >= CaptureEngine.bracketStops.count }
    var meterMode: Bool { proActive && cam.pro.manual.duration != nil && cam.pro.manual.iso != nil }

    // MARK: - 写り（F19）

    /// ポートレートを選んでいる（写真のモードの中の種類。ロック中の拡張では出さない）
    /// 無音の備え（F69）では使わない（奥行きは写真の出力で取るため）
    var portraitOn: Bool { settings.mode == .photo && settings.portrait && !host.locked && !SilentFallback.framesOnly }

    /// ロック中の拡張で、撮ったあとに加工する写真（写り・LUT・4:3 以外の縦横比の切り抜き）を撮る。
    /// 拡張が使えるメモリの上限は Apple の文書に数値が無いので、48MP・24MP の加工は避けて機種の標準の大きさ（12MP）で撮る
    /// （docs/03「F19 写り」）。ProRAW は切り抜かないので、縦横比だけなら抑えない
    var lockedStandard: Bool {
        host.locked && settings.mode == .photo && (lookActive || lutActive || (settings.aspect != .r4x3 && !rawOn))
    }

    /// 「写り」のボタンを出すか：写真（ProRAW 以外）・ポートレート・通常のビデオ（SDR の HEVC。120fps と ProRes Log は除く）・
    /// シネマティックビデオ・前後同時撮影。ロック中の拡張では写真だけ出す（ポートレートとシネマティックは拡張に無い。ビデオは L13）。
    /// スロー・空間ビデオ・書類・計算のもと（カーネル）を読めない機種では出さない（docs/02 F19 の表）
    var lookAllowed: Bool {
        guard LookKernels.shared != nil else { return false }
        switch settings.mode {
        case .photo:
            // 夜（重ね撮り。F41）・長時間露光（F43）のあいだは使わない（重ねた画に当てる作りにしていない）
            return portraitOn || (!rawOn && !bayerOn && !framePhotoOn)
        case .video:
            // ロック中の拡張では写りの録画（AVAssetWriter）を出さない（拡張のメモリで重い。夜・パノラマと同じ扱い。L13）
            if host.locked { return false }
            // シネマティックビデオは 30fps の SDR なので、写りを当てられる（あとからピント直しの形（F61）では当てない）
            if cinematicOn { return !cinematicRefocusOn }
            guard settings.videoKind == .normal else { return false }
            if wantsDual { return true }
            // 60fps までは帯を出す（上限を超えるときは lookLimitNote で理由を伝える）
            // プロで ProRes（Log でない）を選んでいるときも出さない（写りの録画は HEVC で書くので、選んだ形式と食い違う。B10）
            return !settings.video.log && settings.video.fps <= 60 && !(proActive && proCodec == .prores)
        case .document:
            return false
        }
    }

    /// ビデオで写りを当てられるフレームレートの上限。4K・1080p とも 30（docs/02 F19 では仮に 1080p 60 としていたが、
    /// ビルド 47 の実機で 1080p 60 にプロの確認の表示を重ねると 208 コマ落ちて録画が止まったので 30 にした。2026-12-11）
    static func lookMaxFps(_ r: VideoResolution) -> Int { 30 }

    /// ビデオで、選んでいる解像度・フレームレートでは写りが間に合わないときの説明（帯に出す）。使えるときは nil。
    /// 録画の途中で写りを外すのではなく、録る前に使えないと伝える
    var lookLimitNote: String? {
        guard settings.mode == .video, settings.videoKind == .normal, !wantsDual else { return nil }
        // 平成デジカメ風・ガラケー風は 1080p の 24／30fps で録るので、上限にかからない（F20）
        if let b = settings.lookBody, b.era?.isSmall == true, eraBlockedNote(b) == nil { return nil }
        let v = settings.video
        let limit = Self.lookMaxFps(v.resolution)
        guard v.fps > limit else { return nil }
        return "\(v.resolution.rawValue) \(v.fps) では使えません（\(v.resolution.rawValue) \(limit) まで）"
    }

    /// 前後同時撮影のあいだ、レンズの写りを使えない理由（帯に出す）。使えるときは nil
    var lensBlockedNote: String? {
        // 写真の同時（F48）も合成した 1 枚に本体だけ当てる（B6）
        (settings.mode == .video || settings.mode == .photo) && wantsDual ? "同時撮影のあいだ、レンズの写りは使えません。" : nil
    }

    /// 年代の写り（F20）の 1 つを、いまの撮り方で使えない理由（平成デジカメ風・ガラケー風はポートレートとシネマティックで使えない）。
    /// 使えるときは nil
    func eraBlockedNote(_ b: BodyLook) -> String? {
        guard b.era?.isSmall == true else { return nil }
        if portraitOn { return "ポートレートでは使えません。" }
        if cinematicOn { return "シネマティックでは使えません。" }
        return nil
    }

    /// フィルム（F70）の帯を出すか（実機で無音を確かめるまで Experimental.enabled のときだけ）
    var filmShown: Bool { Experimental.enabled && FilmKernels.shared != nil }

    /// フィルム（F70）を、いまの撮り方で使えない理由。使えるときは nil。
    /// ProRAW で撮って現像するので、写真（通常の 1 枚）の背面のカメラで、ProRAW を撮れる機種だけ
    func filmBlockedNote(_ b: BodyLook) -> String? { filmBlockedNote(b, ignoringLUT: false) }

    /// ignoringLUT：LUT のほかに使えない理由があるか（LUT のせいで休んでいるだけかを見分ける。A1）
    private func filmBlockedNote(_ b: BodyLook, ignoringLUT: Bool) -> String? {
        guard b.film != nil else { return nil }
        if !filmShown { return "この写りは使えません。" }
        if settings.mode != .photo { return "写真だけで使えます。" }
        if host.locked { return "ロック中は使えません。" }
        if portraitOn { return "ポートレートでは使えません。" }
        if wantsDual { return "同時撮影では使えません。" }
        if settings.front { return "前面カメラでは使えません（ProRAW が要ります）。" }
        if !proRAWDevice { return "この機種では使えません（ProRAW が要ります）。" }
        if rawOn { return "ProRAW を選んでいるあいだは使えません。" }
        if lutActive && !ignoringLUT { return "LUT を使っているあいだは使えません。" }
        return nil
    }

    /// LUT を当てているせいで休んでいるフィルム（A1。LUT を「なし」にすると戻る）。無ければ nil
    var filmRestingForLUT: BodyLook? {
        guard lutActive, lookAllowed, let b = settings.lookBody, b.film != nil, filmBlockedNote(b, ignoringLUT: true) == nil else { return nil }
        return b
    }

    /// 選んであるが、いまの撮り方では当てていない本体と、その理由（A5。帯で「休み」と出す）。無ければ nil
    var restingBody: (look: BodyLook, why: String)? {
        guard lookAllowed, let b = settings.lookBody, lookSelection.body != b else { return nil }
        let why = lookLimitNote ?? eraBlockedNote(b) ?? filmBlockedNote(b) ?? "いまの撮り方では使えません。"
        return (b, why)
    }

    /// 選んであるが、いまの撮り方では当てていないレンズと、その理由（A5）。無ければ nil
    var restingLens: (look: LensLook, why: String)? {
        guard lookAllowed, let l = settings.lookLens, lookSelection.lens != l else { return nil }
        let why = lookLimitNote ?? lensBlockedNote ?? computedLensBlockedNote(l) ?? "いまの撮り方では使えません。"
        return (l, why)
    }

    /// 「写り」のボタンを薄くして残すときの理由（A2。押すと知らせに出す）。使えるとき・ボタンを出さない撮り方（書類など）では nil
    var lookOffReason: String? {
        guard !lookAllowed, LookKernels.shared != nil else { return nil }
        switch settings.mode {
        case .photo:
            if rawOn { return "ProRAW では、写りを使えません" }
            if bayerOn { return "Bayer RAW では、写りを使えません" }
            if let name = framePhotoName ?? (panoramaOn ? "パノラマ" : nil) { return "\(name)では、写りを使えません" }
            return nil
        case .video:
            if host.locked { return nil }
            switch settings.videoKind {
            case .slow: return "スローでは、写りを使えません"
            case .spatial: return "空間ビデオでは、写りを使えません"
            case .timelapse: return "タイムラプスでは、写りを使えません"
            case .cinematic: return cinematicRefocusOn ? "「撮影後にピントを変更」がオンのあいだは、写りを使えません" : nil
            case .normal:
                if settings.video.log { return "ProRes Log では、写りを使えません" }
                if settings.video.fps > 60 { return "\(settings.video.fps)fps では、写りを使えません" }
                if proActive && proCodec == .prores { return "ProRes では、写りを使えません" }
                return nil
            }
        case .document:
            return nil
        }
    }

    /// LUT のボタンを薄くして残すときの理由（A2）。LUT はプロだけなので、おまかせでは nil（ボタンを出さない）
    var lutOffReason: String? {
        guard proActive, !lutAllowed else { return nil }
        switch settings.mode {
        case .photo:
            if rawOn { return "ProRAW では、LUT を使えません" }
            if bayerOn { return "Bayer RAW では、LUT を使えません" }
            if let name = framePhotoName ?? (panoramaOn ? "パノラマ" : nil) { return "\(name)では、LUT を使えません" }
            return nil
        case .video:
            if host.locked { return nil }
            switch settings.videoKind {
            case .slow: return "スローでは、LUT を使えません"
            case .spatial: return "空間ビデオでは、LUT を使えません"
            case .timelapse: return "タイムラプスでは、LUT を使えません"
            case .cinematic: return cinematicRefocusOn ? "「撮影後にピントを変更」がオンのあいだは、LUT を使えません" : nil
            case .normal: return nil
            }
        case .document:
            return nil
        }
    }

    /// レンズ（計算）F71 の帯を出すか（実機で確かめるまで Experimental.enabled のときだけ）
    var computedLensShown: Bool { Experimental.enabled && LensKernels.shared != nil }

    /// レンズ（計算）の 1 つを、いまの撮り方で使えない理由。使えるときは nil（写真だけ。ロック中の拡張では使わない）
    func computedLensBlockedNote(_ l: LensLook) -> String? {
        guard l.computed != nil else { return nil }
        if !computedLensShown { return "この写りは使えません。" }
        if settings.mode != .photo { return "写真だけで使えます。" }
        if host.locked { return "ロック中は使えません。" }
        return nil
    }

    /// レンズ（計算）の F 値（選んだ値。無ければ開放）。計算するレンズでなければ nil
    func lookAperture(_ l: LensLook) -> Double? {
        guard let d = l.computed else { return nil }
        let v = settings.lookStrengths[LookSelection.apertureKey(l)] ?? d.maxAperture
        return d.stops.contains(v) ? v : d.maxAperture
    }

    /// レンズ（計算）の F 値を選ぶ。録画中は変えない
    func setLookAperture(_ v: Double) {
        guard !cam.recording, let l = settings.lookLens, let d = l.computed, d.stops.contains(v) else { return }
        settings.lookStrengths[LookSelection.apertureKey(l)] = v
        pushLook()
    }

    /// フィルム（F70）を当てている（写真を ProRAW で撮って現像する）
    var filmActive: Bool { lookSelection.body?.film != nil }

    /// フィルムのあいだの記録形式の文字（「フィルム 12MP」）。そのほかは nil
    var filmPhotoLabel: String? {
        guard settings.mode == .photo, filmActive else { return nil }
        return cam.raw && cam.photoWidth > 0 ? "フィルム \(cam.rawMegapixels)MP" : "フィルム"
    }

    /// いま当てる写り（使えない撮り方では空。選んでいた写りと強さ・日付のオン／オフは設定に覚えたまま）
    var lookSelection: LookSelection {
        guard lookAllowed, lookLimitNote == nil else { return LookSelection() }
        let lens = lensBlockedNote == nil ? settings.lookLens.flatMap { computedLensBlockedNote($0) == nil ? $0 : nil } : nil
        let body = settings.lookBody.flatMap { eraBlockedNote($0) == nil && filmBlockedNote($0) == nil ? $0 : nil }
        return LookSelection(body: body, bodyStrength: body.map(settings.lookStrength) ?? 1,
                             lens: lens, lensStrength: lens.map(settings.lookStrength) ?? 1,
                             date: settings.eraDate && body?.era?.allowsDate == true,
                             aperture: lens.flatMap(lookAperture))
    }

    /// 平成デジカメ風・ガラケー風を当てている（写真は小さく保存、ビデオは 1080p・SDR で見た目だけ。F20）
    var eraSmallActive: Bool { lookSelection.body?.era?.isSmall == true }

    /// 平成デジカメ風・ガラケー風の写真は機種の標準（12MP）で撮って縮める（48MP は要らない。F20）
    private var eraSmallPhoto: Bool { settings.mode == .photo && eraSmallActive }

    /// 平成デジカメ風・ガラケー風の写真の保存の大きさ（記録形式のボタンとシート）。そのほかは nil
    var eraPhotoSize: (label: String, width: Int, height: Int)? {
        // 写真の同時撮影（F48）は合成したコマの大きさで保存する（当時の画素数に縮めない）
        guard settings.mode == .photo, !dualPhotoOn, let spec = lookSelection.body?.era, let label = spec.photoLabel, let long = spec.saveLong else { return nil }
        // 4:3 の横長の寸法から、縦横比で切り抜いた寸法（縦持ちでは縦横が入れ替わる）
        let size = EraRender.saveSize(full: CGSize(width: long * 4, height: long * 3), aspect: settings.aspect, long: long)
        return (label, Int(size.width), Int(size.height))
    }

    var lookActive: Bool { !lookSelection.isEmpty }

    /// シネマティックビデオを選んでいる（F19 の段階 4。ロック中の拡張では出さない）
    var cinematicOn: Bool { settings.mode == .video && settings.videoKind == .cinematic && !host.locked }

    /// 内蔵マイクの録り方（F62）：おまかせの通常のビデオ（MovieFileOutput で録る）で、内蔵マイクのときだけ。
    /// プロは音の記録の設定（F35）があるので使わない。写り・LUT・前後同時の録画も使わない
    var micChannelsWanted: MicChannelMode {
        guard settings.mode == .video, settings.videoKind == .normal, !proActive, !lookActive, !lutActive, !wantsDual,
              MicRouter.isBuiltIn(currentMic) else { return .mono }
        return settings.micChannels
    }

    /// シネマティックをあとからピント直しできる形で録る（F61）。写り・LUT は当てない（MovieFileOutput で録るため）
    var cinematicRefocusOn: Bool { cinematicOn && settings.cinematicRefocus }

    /// シネマティックビデオのボケの量：選んだレンズの絞り値 ÷ 強さ（強さを下げるとボケが小さくなる）。
    /// レンズを選んでいなければ機種の標準（nil）。機種が出せる範囲には、カメラの側で収める
    private var cinematicFNumber: Double? {
        guard cinematicOn, let lens = lookSelection.lens else { return nil }
        return lens.spec.fNumber / max(lookSelection.lensStrength, 0.05)
    }

    /// ポートレートで、背景のボケを当てられる状態か（レンズを選んでいて、奥行きを取れる）
    var bokehReady: Bool { cam.portrait && cam.depth && lookSelection.lens != nil }

    private func pushLook() {
        let look = lookSelection
        // ビデオはコマの全体に掛ける（写真の縦横比の枠は使わない）
        engine.setLook(look, aspect: settings.mode == .photo ? settings.aspect : nil)
        madeDual?.setLook(body: look.body, strength: look.bodyStrength, date: look.date, aspect: settings.mode == .photo ? settings.aspect : nil)
        engine.setCinematicAperture(cinematicFNumber)
    }

    /// 本体を選ぶ。録画中は変えない（1 本の中で見た目が変わらないように）。
    /// 年代の写り（F20）の平成デジカメ風・ガラケー風は撮る大きさ・記録形式が変わるので、構成が変わるときは組み直す
    func chooseBody(_ b: BodyLook?) {
        guard !cam.recording else { return }
        if let b, eraBlockedNote(b) != nil || filmBlockedNote(b) != nil { return }
        let before = config
        settings.lookBody = b
        pushLook()
        if before != config { applyConfig() }
    }

    /// 日付の写し込み（F20）のオン／オフ。録画中は変えない
    func setEraDate(_ on: Bool) {
        guard !cam.recording else { return }
        settings.eraDate = on
        pushLook()
    }

    /// レンズを選ぶ。「mm」の付くレンズは、選んだときに 1 回だけ倍率を動かす（そのあとは自由に変えられる）
    func chooseLens(_ l: LensLook?) {
        guard !cam.recording, lensBlockedNote == nil else { return }
        if let l, computedLensBlockedNote(l) != nil { return }
        let before = config
        let changed = settings.lookLens != l
        settings.lookLens = l
        pushLook()
        // 写りを当て始める・やめるときと、ポートレートで粗い奥行き（プレビューのボケ）をつなぐ・外すときに組み直す
        let reconfigured = before != config
        let z = changed && !cam.front ? l?.spec.zoom : nil
        // 組み直すときは、その倍率で組む（組んでから動かすと、画角が 2 回変わる）
        if reconfigured { applyConfig(zoom: z) }
        if let l, let z {
            // 倍率を黙って変えない（A5）。いまと同じ倍率なら出さない
            if abs(cam.displayZoom - z) >= 0.05 { show(notice: "\(l.name)に合わせて、倍率を \(z.zoomLabel)× にしました", seconds: 3) }
            if !reconfigured { selectZoom(z) }
        }
    }

    /// 帯で見ている側（本体／レンズ）の強さを変える。「なし」のときは何もしない
    func setLookStrength(_ v: Double, lens: Bool) {
        guard !cam.recording else { return }
        let value = min(max(v, 0), 1)
        guard let key = lens ? settings.lookLens.map(LookSelection.key) : settings.lookBody.map(LookSelection.key),
              settings.lookStrengths[key] != value else { return }
        settings.lookStrengths[key] = value
        pushLook()
    }

    /// モードの列の「ポートレート」／「写真」
    func setPortrait(_ on: Bool) {
        guard !cam.recording, panoramaStatus == nil, !(settings.mode == .photo && settings.portrait == on && !settings.panorama) else { return }
        // 写真の仕上げ中に奥行きの出力を付け外しすると、撮っている写真の奥行きが消える（D5）。終わるまで待ってもらう
        guard !photosPending() else { return }
        settings.portrait = on
        settings.panorama = false
        if settings.mode == .photo {
            cancelCountdown()
            focusPoint = nil
            applyConfig()
        } else {
            setMode(.photo)
        }
    }

    /// モードの列の「写真」（B1）。ポートレートだけを外す。パノラマなどの撮影方法は変えない（倍率の左のボタンで選ぶ）。
    /// 写真のモードでもう一度押したときは、パノラマをやめて通常の写真に戻す（押しても何も起きなかったため。2026-12-22）
    func setPhoto() {
        if !cam.recording, panoramaStatus == nil, settings.mode == .photo, !settings.portrait, settings.panorama {
            guard !photosPending() else { return }
            settings.panorama = false
            cancelCountdown()
            focusPoint = nil
            applyConfig()
            show(notice: "パノラマをやめて、通常の写真に戻しました")
            return
        }
        guard !cam.recording, panoramaStatus == nil, !(settings.mode == .photo && !settings.portrait) else { return }
        // setPortrait と同じ（D5）
        guard !photosPending() else { return }
        settings.portrait = false
        if settings.mode == .photo {
            cancelCountdown()
            focusPoint = nil
            applyConfig()
        } else {
            setMode(.photo)
        }
    }

    /// 撮った写真がまだ届いていない（仕上げ中）なら知らせて true（D5）
    private func photosPending() -> Bool {
        guard inFlight > 0 else { return false }
        show(notice: "写真の仕上げが終わってから切り替えてください")
        return true
    }

    // MARK: - LUT（F15）

    /// LUT のボタンを出すか：写真（ProRAW 以外）と通常のビデオ。書類・スロー・空間ビデオでは使わない
    var lutAllowed: Bool {
        // LUT はプロのときだけ（docs/06 の決定。おまかせではボタンを出さず、当てない）
        guard proActive else { return false }
        switch settings.mode {
        case .photo: return !rawOn && !bayerOn && !framePhotoOn
        // ロック中の拡張では LUT の録画（AVAssetWriter）を出さない（L13）
        case .video: return !host.locked && (settings.videoKind == .normal || (cinematicOn && !cinematicRefocusOn))
        case .document: return false
        }
    }

    /// 選んでいる LUT（中身が読めるものだけ）
    var lutInfo: LUTInfo? {
        guard let id = settings.lut, LUTStore.shared.cube(id) != nil else { return nil }
        return LUTStore.shared.info(id)
    }

    /// いま LUT を当てているか
    var lutActive: Bool { lutAllowed && lutInfo != nil }

    /// Log で録りながら、プレビューだけ LUT の色で見る（F28。プロの通常のビデオで、記録形式が Log のとき）
    var lutMonitorOnly: Bool {
        lutActive && settings.mode == .video && settings.videoKind == .normal && settings.video.log
            && settings.lutLogMode == .monitor && !wantsDual
    }

    /// 記録形式が Log で、LUT の当て方を選べるか（LUT の帯に「LUT の当て方」を出す）
    var lutLogChoice: Bool { lutAllowed && settings.mode == .video && settings.videoKind == .normal && settings.video.log && !wantsDual }

    var lutStrength: Double { settings.lut.map(settings.lutStrength) ?? 1 }

    /// カメラに LUT の中身と強さを渡す（当てないときは nil）
    private func pushLUT() {
        let cube = lutActive ? settings.lut.flatMap { LUTStore.shared.cube($0) } : nil
        engine.setLUT(cube, strength: lutStrength)
        madeDual?.setLUT(cube, strength: lutStrength)
    }

    // MARK: - 前後同時撮影（F16）

    /// 「同時」のボタンを出すか：通常のビデオ、または写真（F48。ポートレート・パノラマ以外）で、機種が対応するとき。録画中は出さない。
    /// 写真の同時撮影はロック中の拡張では出さない（1200 万画素のコマを 2 つのカメラから受け取るので、拡張のメモリでは重い。夜と同じ判断）
    var dualAvailable: Bool {
        guard DualCamera.isSupported else { return false }
        switch settings.mode {
        // ロック中の拡張では同時撮影を出さない（2 つのカメラと合成は拡張のメモリで重い。L13）
        case .video: return settings.videoKind == .normal && !host.locked
        case .photo: return !portraitOn && !panoramaOn && !host.locked
        case .document: return false
        }
    }

    /// 同時撮影にするか（設定と今のモードから）。写真とビデオで別に覚える
    private var wantsDual: Bool { (settings.mode == .photo ? settings.dualPhoto : settings.dual) && dualAvailable }

    /// 写真で同時撮影にしているか（F48）
    var dualPhotoOn: Bool { settings.mode == .photo && wantsDual }

    /// 写真の同時に「カメラごと」（F68）を出すか：機種の組み合わせに同時に使える 2 つ以上のカメラがあるとき。
    /// 2026-12-19 利用者の決定で、提出用のビルドにも出す（それまでは Experimental.enabled のときだけ）。
    /// ロック中の拡張では写真の同時そのものを出さない（dualAvailable）
    var quadAvailable: Bool { dualPhotoOn && QuadCamera.isSupported }

    /// 「カメラごと」で使うカメラ。まだ選んでいなければ機種の既定の組（4 つが使えれば 4 つ）
    var quadLenses: Set<QuadCamera.Lens> {
        if let raw = settings.dualLenses { return Set(raw.compactMap(QuadCamera.Lens.init(rawValue:))) }
        return QuadCamera.defaultLenses ?? []
    }

    /// いまカメラごとの同時撮影にしているか（F68）。選んでいる組が使えないときは小窓のまま（記録形式のシートに理由を出す）
    var quadOn: Bool { quadAvailable && settings.dualQuad && QuadCamera.usable(quadLenses) == .ok }

    /// 写真の同時を「小窓」（F48）と「カメラごと」（F68）で切り替える
    func setQuad(_ on: Bool) {
        guard quadAvailable, settings.dualQuad != on, !recordBusy else { return }
        if on && QuadCamera.usable(quadLenses) != .ok { return }
        settings.dualQuad = on
        syncBackend()
    }

    /// 「カメラごと」で使うカメラを入れる・外す。機種で同時に使えない組になるとき（QuadCamera.blockReason）は変えない。
    /// 動いていれば、新しい組でつなぎ直す
    func setQuadLens(_ lens: QuadCamera.Lens, on: Bool) {
        guard quadAvailable, !recordBusy, quadLenses.contains(lens) != on,
              QuadCamera.blockReason(toggling: lens, in: quadLenses) == nil else { return }
        var next = quadLenses
        if on { next.insert(lens) } else { next.remove(lens) }
        settings.dualLenses = next.map(\.rawValue).sorted()
        guard quadRunning else { return syncBackend() }
        beginSwitch(flip: false, swap: true)
        // 前のセッションが止まるのを待っているところなら、止まったあとに新しい組で動く
        if !swapWaiting { startDual() }
    }

    /// 写真の「同時」を入れる前の撮り方・形式。やめたときに戻す
    private struct BeforeDual: Codable {
        let raw, proBayer, burst, bracket, night, longExposure, bestShot, allLenses: Bool

        private static let key = "dualPhoto.before"

        /// 同時のままアプリを閉じて、次に開いてからやめたときも戻せるように、端末に残す
        static func load() -> BeforeDual? {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(BeforeDual.self, from: $0) }
        }

        static func save(_ b: BeforeDual?) {
            guard let b, let data = try? JSONEncoder().encode(b) else { return UserDefaults.standard.removeObject(forKey: key) }
            UserDefaults.standard.set(data, forKey: key)
        }

        /// 休ませるものの名前（知らせに出す）
        var names: [String] {
            [(raw, "ProRAW"), (burst, "連写"), (bracket, "ブラケット"), (night, "ナイトモード"), (longExposure, "長時間露光"),
             (bestShot, "ベストショット"), (allLenses, "全レンズ")].filter(\.0).map(\.1)
        }
    }

    @ObservationIgnored private var beforeDual = BeforeDual.load() {
        didSet { BeforeDual.save(beforeDual) }
    }

    private func rememberBeforeDual() {
        beforeDual = BeforeDual(raw: settings.raw, proBayer: settings.proBayer, burst: settings.burst, bracket: settings.bracket,
                                night: settings.night, longExposure: settings.longExposure, bestShot: settings.bestShot,
                                allLenses: settings.allLenses)
    }

    /// 同時をやめた（動かせずに戻ったときも）：入れる前の撮り方・形式に戻す
    private func restoreBeforeDual() {
        guard let b = beforeDual else { return }
        beforeDual = nil
        settings.raw = b.raw
        settings.proBayer = b.proBayer
        settings.burst = b.burst
        settings.bracket = b.bracket
        settings.night = b.night
        settings.longExposure = b.longExposure
        settings.bestShot = b.bestShot
        settings.allLenses = b.allLenses
    }

    func toggleDual() {
        // 録画を始める・止める途中（recordBusy）も組み直さない（B3）
        guard dualAvailable, !cam.recording, !recordBusy else { return }
        if settings.mode == .photo {
            settings.dualPhoto.toggle()
            if settings.dualPhoto {
                rememberBeforeDual()
                // 写真の同時撮影（F48）は合成したコマから HEIF を作るので、いっしょに使えない撮り方・形式を外す
                // （解像度の設定は変えずに覚えておき、同時をやめると元に戻る）
                settings.raw = false
                settings.proBayer = false
                settings.burst = false
                settings.bracket = false
                settings.night = false
                settings.longExposure = false
                settings.bestShot = false
                settings.allLenses = false
                // 使うカメラの選び方が分からないと言われた（2026-12-22）。動かなかったときは、その知らせに替わる
                let off = beforeDual?.names ?? []
                let pause = off.isEmpty ? "" : "\(off.joined(separator: "・"))は、同時撮影をやめるまで使えません"
                if quadAvailable {
                    show(notice: "使うカメラは、左上の「HEIF」のボタンで選べます" + (pause.isEmpty ? "" : "。" + pause), seconds: 6)
                } else if !pause.isEmpty {
                    show(notice: pause)
                }
            } else {
                restoreBeforeDual()
            }
        } else {
            settings.dual.toggle()
        }
        dualSwapped = false
        syncBackend()
    }

    /// 前後の入れ替え（録画中もできる。記録にもそのまま入る）
    func swapDual() {
        guard dualRunning, !quadRunning else { return }
        dualSwapped.toggle()
        dual.set(swap: dualSwapped, corner: settings.dualCorner)
    }

    /// 小窓の置き場所（録画中もできる）。ドラッグのあいだは画だけ動かし、離したときに save で覚える
    func moveDual(to corner: PiPSpot, save: Bool) {
        if save { settings.dualCorner = corner }
        dual.set(swap: dualSwapped, corner: corner)
    }

    /// セッションの入れ替えで、動いていたほうが止まるのを待っているところ。止まったら、そのときの設定で次を動かす（startWanted）ので、
    /// 待つあいだは、どのカメラも動かさない・組み直さない（同じカメラを 2 つのセッションで同時に触らない）
    @ObservationIgnored private var swapWaiting = false

    /// 動いているセッションを stop で止め、止まったら次を動かす。もう待っているところなら、その「止まったあと」に任せる
    private func swapSessions(stopping stop: (@escaping @MainActor () -> Void) -> Void) {
        guard !swapWaiting else { return }
        swapWaiting = true
        stop { [weak self] in self?.startWanted() }
    }

    /// 前のセッションが止まった：いまの設定で次を動かす
    private func startWanted() {
        swapWaiting = false
        // 待つあいだにアプリを離れた・設定などを開いたときは動かさない（戻ったときに start() が動かす）
        guard !stopRequested else { return }
        if dualRunning {
            startDual()
        } else {
            pushLUT()
            pushLook()
            startEngine()
        }
    }

    /// ふつうのカメラを、いまの設定で動かす。書類は 1 倍で始める（超広角の歪みで四隅がずれないように。setMode と同じ。B13）
    private func startEngine() {
        let c = config
        engine.start(config: c, zoom: settings.mode == .document ? 1 : settings.zoom, torch: settings.torch, number: ask(c))
    }

    /// 指の操作の途中と、ピントの枠を捨てる（画の並びが変わるとき）
    private func resetTouch() {
        focusPoint = nil
        lensPinch = nil
        pinchBase = nil
        dragging = false
    }

    /// 設定に合わせて、通常のカメラと同時撮影を入れ替える。同時撮影のまま写真とビデオを行き来したら、後ろのカメラの形式を当て直す
    private func syncBackend() {
        guard permission == .allowed, !cam.recording else { return }
        if wantsDual && dualRunning && quadRunning != quadOn {
            // 小窓（F48）とカメラごと（F68）を入れ替える
            let wasQuad = quadRunning
            beginSwitch(flip: false, swap: true)
            quadRunning = !wasQuad
            dualShown = quadRunning ? [.window, .each] : [.each, .window]
            resetTouch()
            swapSessions { if wasQuad { quad.stop(then: $0) } else { dual.stop(then: $0) } }
        } else if wantsDual && dualRunning && !quadRunning && dualPhotoRunning != (settings.mode == .photo) {
            beginSwitch(flip: false, swap: true)
            if !swapWaiting { startDual() }
        } else if wantsDual && !dualRunning {
            beginSwitch(flip: false, swap: true)
            dualRunning = true
            quadRunning = quadOn
            dualShown = [quadRunning ? .each : .window]
            resetTouch()
            dual.set(swap: dualSwapped, corner: settings.dualCorner)
            dual.setCaptureOptions(mirrorFront: settings.mirrorFront, distortionCorrection: settings.distortionCorrection)
            pushLUT()
            pushLook()
            swapSessions { engine.stop(then: $0) }
        } else if !wantsDual && dualRunning {
            // 同時撮影の最後の画は、ふつうのカメラの画が出るまで残す（apply(_:) で外す）。止まっていたときは残さない
            beginSwitch(flip: false, swap: true)
            if !switching { dualShown = [] }
            stopDual()
        }
    }

    /// 同時撮影を止める。止まったら、いまの設定で次を動かす
    private func stopDual() {
        let wasQuad = quadRunning
        dualRunning = false
        quadRunning = false
        resetTouch()
        swapSessions { if wasQuad { quad.stop(then: $0) } else { dual.stop(then: $0) } }
    }

    /// 同時撮影を動かす（動いていれば、写真とビデオの切り替えだけ当てる）。写真では音を録らないので、マイクをつながない
    private func startDual() {
        let photo = settings.mode == .photo
        dualPhotoRunning = photo
        // 同時撮影が同じカメラの形式・フレームレート・拡大を変えるので、ふつうのカメラに戻るときに当て直させる（C3）
        engine.deviceTouchedElsewhere()
        if quadRunning {
            // カメラごとの同時撮影（F68）：写真だけ。音は録らない。
            // 選び直した組が負荷で動かなければ、前に動いた組へ戻す。それ以外で断られたら小窓の同時に戻す
            let tried = quadLenses
            quad.start(lenses: tried, mirrorFront: settings.mirrorFront) { [weak self] why in
                // 待つあいだに組を選び直した・同時をやめた・入り直したときは、新しいほうの結果に任せる
                guard let self, self.quadRunning, !self.swapWaiting, self.quadLenses == tried else { return }
                self.show(notice: why)
                if QuadCamera.usable(tried) == .overload, let good = self.quadLastGood, good != tried, QuadCamera.usable(good) == .ok {
                    self.settings.dualLenses = good.map(\.rawValue).sorted()
                    self.startDual()
                } else {
                    self.settings.dualQuad = false
                    self.syncBackend()
                }
            }
            return
        }
        pushLook()
        let mic = currentMic
        dual.start(photo: photo, withAudio: !photo && mic != .silent, manualAudio: !photo && MicRouter.needsManualSession(mic),
                   mixAudio: settings.mixAudio, windNoise: settings.windNoise && MicRouter.isBuiltIn(mic)) { [weak self] why in
            // 待つあいだに写真とビデオを替えた・同時をやめた・入り直したときは、新しいほうの結果に任せる
            guard let self, self.dualRunning, !self.quadRunning, !self.swapWaiting, self.dualPhotoRunning == photo else { return }
            self.show(notice: why)
            if photo {
                self.settings.dualPhoto = false
                self.restoreBeforeDual()
            } else { self.settings.dual = false }
            self.syncBackend()
        }
    }

    /// LUT を選ぶ（nil は「なし」）。ビデオでは記録の経路が変わるので組み直す
    func chooseLUT(_ id: String?) {
        guard !cam.recording else { return }
        let wasActive = lutActive
        let hadFilm = filmActive
        settings.lut = id
        pushLUT()
        if wasActive != lutActive { applyConfig() }
        // フィルムと LUT は組めない。黙って外さない・黙って戻さない（A1）
        if hadFilm, let b = filmRestingForLUT {
            show(notice: "LUT のあいだ、フィルム「\(b.name)」は休みます")
        } else if !hadFilm, filmActive, let b = lookSelection.body {
            show(notice: "フィルム「\(b.name)」に戻しました")
        }
    }

    /// 設定の LUT の管理（S-09）で LUT を消す。カメラで選んでいた LUT なら「なし」にして、
    /// chooseLUT と同じく LUT の中身を外し、記録の経路も組み直す（消した LUT の色で録らない）。
    /// 設定は録画中に開けないので、録画の途中で LUT が変わることはない
    func deleteLUT(_ id: String) throws {
        // 消すと lutActive が変わるので、消す前の状態を覚えておく
        let wasActive = lutActive
        try LUTStore.shared.delete(id)
        guard settings.lut == id else { return }
        settings.lut = nil
        pushLUT()
        if wasActive != lutActive { applyConfig() }
    }

    func setLUTStrength(_ v: Double) {
        guard let id = settings.lut else { return }
        settings.lutStrengths[id] = min(max(v, 0), 1)
        pushLUT()
    }

    /// 読めなくなった LUT（消えた・壊れた）は「なし」にする（design-spec §2）
    private func validateLUT() {
        if let id = settings.lut, LUTStore.shared.cube(id) == nil { settings.lut = nil }
    }

    /// ビデオの種類を当てた記録形式（スロー・空間ビデオは決まった形式。F13）
    private var videoSpec: VideoSpec {
        switch settings.videoKind {
        case .slow: return .slow
        case .spatial: return .spatial
        // ロック中はシネマティックを使わない（cinematicOn と同じ。D11）。通常のビデオの形式にする
        case .cinematic where !host.locked: return .cinematic(settings.cinematic4K ? .uhd : .hd)
        case .timelapse where Experimental.enabled:
            // タイムラプス（F33）：タイムラプス用に選んだ解像度（通常のビデオとは別に覚える。T10）の 30fps・SDR
            return VideoSpec(resolution: settings.timelapseResolution, fps: VideoSpec.timelapseFps, hdr: false, kind: .timelapse)
        // タイムラプスは無音を確かめるまで Experimental.enabled のときだけ。提出用のビルドでは通常のビデオにする（T1）
        case .normal, .cinematic, .timelapse:
            var v = settings.video
            v.kind = .normal
            // 細かいフレームレート（F33）と全面 4:3（F36）はプロだけ。おまかせでは近い呼び名の値にする（設定は覚えたまま）
            if !proActive {
                v.ntsc = false
                if !VideoSpec.frameRates.contains(v.fps) {
                    v.fps = VideoSpec.frameRates.min { abs($0 - v.fps) < abs($1 - v.fps) } ?? 30
                }
            }
            // オープンゲートは無音を確かめるまで Experimental.enabled のときだけ（A1）
            if (!proActive || !Experimental.enabled) && v.resolution == .openGate { v.resolution = .uhd }
            // LUT を当てる記録は SDR の HEVC だけ（F15）。設定の形式は変えずに覚えておき、LUT をやめたら戻る
            // 写り（F19）も同じ（HDR を選んでいても SDR で録る）
            // Log で LUT を「表示だけ」に当てるときは、記録は Log のまま（F28）
            if (lutActive && !lutMonitorOnly) || lookActive {
                v.hdr = false
                v.log = false
                // LUT・写りを当てる録画は 24・30fps。1 コマずつ当てて書くので、60fps 以上は間に合わない
                // （ビルド 47 で 1080p 60 の写り、ビルド 69 で 4K 60 の LUT に確認の表示を重ねて、どちらもコマが大量に落ちた。2026-12-12）。
                // ほかの値はいちばん近いものにする（25→24、48 以上→30）。理由は writerRateNote で帯に出す
                v.fps = Self.writerFps(v.fps)
                // LUT・写りを当てる録画は 16:9 で書く
                if v.resolution == .openGate { v.resolution = .uhd }
            }
            // HDR は HEVC だけ（F33）
            if proActive && proCodec != .hevc { v.hdr = false }
            // 平成デジカメ風・ガラケー風は 1080p の 24／30fps（60 は当時らしく見えないので選べない。F20）
            if eraSmallActive {
                v.resolution = .hd
                if v.fps != 24 && v.fps != 30 { v.fps = 30 }
            }
            return v
        }
    }

    /// LUT・写りを当てる録画で録れるフレームレート（T4）
    static let writerFrameRates = [24, 30]

    /// LUT・写りを当てる録画のフレームレート：録れる値のうち、いちばん近いもの（同じ近さなら小さいほう）
    static func writerFps(_ fps: Int) -> Int {
        writerFrameRates.min { abs($0 - fps) < abs($1 - fps) } ?? 30
    }

    /// LUT・写りを当てて録るので、選んだフレームレートと違う値で録るときの説明（LUT の帯に出す。T4）。同じなら nil
    var writerRateNote: String? {
        guard settings.mode == .video, settings.videoKind == .normal, !wantsDual, (lutActive && !lutMonitorOnly) || lookActive else { return nil }
        let want = settings.video.fps
        let got = Self.writerFps(want)
        guard got != want else { return nil }
        return "\(Experimental.naming("LUT・写り", "写り"))を当てるあいだは \(want)fps では録れないので、\(got)fps で録ります"
    }

    /// LUT を当てて録るとき、選んだ形式（ProRes・H.264・Log）ではなく HEVC で録る（T3）
    var lutRecordsHEVC: Bool {
        settings.mode == .video && lutActive && !lutMonitorOnly && !wantsDual
    }

    /// いまの録画で使う形式（LUT のあいだは HEVC。T3）
    var recordedCodec: VideoCodecChoice? { lutRecordsHEVC ? .hevc : cam.pro.codec }

    /// LUT の帯に出す説明（T3・T4）。無ければ nil
    var lutStripNote: String? {
        var notes: [String] = []
        if lutRecordsHEVC, proActive, proCodec != .hevc, !settings.video.log { notes.append("LUT のあいだは HEVC で録ります") }
        if let r = writerRateNote { notes.append(r) }
        if let b = filmRestingForLUT { notes.append("LUT のあいだ、フィルム「\(b.name)」は休みます。LUT を「なし」にすると戻ります") }
        return notes.isEmpty ? nil : notes.joined(separator: "\n")
    }

    /// 選んだマイク。保存した id のマイクがつながっていなければ内蔵（自動）
    var currentMic: MicChoice {
        if settings.mic == MicChoice.silent.id { return .silent }
        // 自動（既定）なら、つながっているマイクを調べるまでもない
        if settings.mic == MicChoice.auto.id { return .auto }
        return MicRouter.find(settings.mic) ?? .auto
    }

    /// マイクを選ぶ（F17）。録画中は変えない
    func chooseMic(_ c: MicChoice) {
        guard !cam.recording else { return }
        if let msg = MicRouter.apply(c, mix: settings.mixAudio) {
            show(notice: msg)
            return
        }
        settings.mic = c.id
        // 録音の設定にするのはビデオのあいだだけ。写真などで選んだときは、選べると確かめたところで戻す
        // （戻さないと、ほかのアプリの音楽が止まったままになる。ビデオに入ると restoreMic が当て直す）
        if settings.mode != .video { _ = MicRouter.release() }
        // 外付けのマイクどうしの差し替えは構成に表れないので、いつも組み直す
        applyConfig(always: true)
    }

    /// 前回選んだマイクに戻す。つながっていなければ内蔵（自動）にして知らせる。
    /// 内蔵（自動）以外では音声を録音の設定にして有効にする（ほかのアプリの音が止まる）ので、ビデオのモードに入ったときだけ呼ぶ
    private func restoreMic() {
        let id = settings.mic
        guard id != MicChoice.auto.id, id != MicChoice.silent.id else { return }
        // 入力の一覧は録音できる設定のときに出るので、先に設定する
        MicRouter.prepare(mix: settings.mixAudio)
        if let c = MicRouter.find(id), MicRouter.apply(c, mix: settings.mixAudio) == nil { return }
        settings.mic = MicChoice.auto.id
        _ = MicRouter.apply(.auto, mix: settings.mixAudio)
        show(notice: "マイクが見つからないので、内蔵マイクにしました")
    }

    /// マイクの抜き差し（F17）。選んだマイクが外れたら内蔵（自動）に戻して知らせる
    private func routeChanged() {
        let id = settings.mic
        // 写真・書類では音声を録音の設定にしていない（入力の一覧に外付けのマイクが出ない）ので、見ない。
        // 外れていれば、ビデオに入ったときの restoreMic が内蔵に戻して知らせる
        guard settings.mode == .video, id != MicChoice.auto.id, id != MicChoice.silent.id, MicRouter.find(id) == nil else { return }
        settings.mic = MicChoice.auto.id
        _ = MicRouter.apply(.auto, mix: settings.mixAudio)
        show(notice: "マイクが外れたので、内蔵マイクに戻しました")
        if !cam.recording { applyConfig(always: true) }
    }

    init(settings: AppSettings, host: HostActions, lockedStore: LockedStore? = nil) {
        self.settings = settings
        self.host = host
        library.lockedStore = lockedStore
        // 同時をやめる途中でアプリが終わっていたら、入れる前の撮り方に戻す
        if !settings.dualPhoto { restoreBeforeDual() }
        // 前に落ちたときなどに一時フォルダに残った録画を、ファイルアプリへ移す（L12）。
        // 起動してすぐに録り始めた分を取り上げないように、起動より前に作られたものだけにする
        if !host.locked {
            let launched = Date()
            Task.detached(priority: .utility) { [weak self] in
                let n = CameraModel.rescueStaleRecordings(before: launched)
                guard n > 0 else { return }
                await self?.show(notice: "保存できなかったビデオ \(n) 本を、ファイルアプリの「Sotto」に移しました", seconds: 8)
            }
        }
        // ロック中の拡張は、録画を置き場へ直接書く（拡張が途中で終わらされても、書いた所まで残る。L6）
        if let lockedStore {
            engine.setRecordingDirectory { try lockedStore.newVideoURL() }
        }
        engine.onState = { [weak self] s in
            guard let self, !StoreDemo.active else { return }
            guard !self.dualRunning else {
                // 同時撮影のあいだは、機種で決まる値だけを受け取る（同時撮影のまま開いても、ポートレートなどのボタンが出るように）
                var now = self.cam.state
                now.keepDeviceFacts(of: s)
                self.cam.set(now)
                return
            }
            self.apply(s)
        }
        engine.assist.onFrame = { [weak self] f in
            self?.assistFrame = f
        }
        engine.onCaptureAngle = { [weak self] angle in
            self?.captureAngle = angle
        }
        engine.onCoach = { [weak self] o in
            self?.coachObserved(o)
        }
        engine.timelapse.onFrame = { [weak self] n in
            self?.timelapseFrames = n
        }
        engine.onDocument = { [weak self] q in
            guard let self else { return }
            self.doc.update(q, auto: self.settings.docAuto && self.settings.mode == .document && !self.reviewingDocument,
                            canCapture: self.shutterEnabled && !self.doc.retaking)
        }
        engine.onQR = { [weak self] code in
            self?.qrSeen(code)
        }
        engine.onTracked = { [weak self] r in
            self?.tracked(r)
        }
        engine.onSubjects = { [weak self] list in
            self?.subjectsSeen(list)
        }
        engine.onHandSignal = { [weak self] in
            self?.handSignaled()
        }
        doc.onAutoCapture = { [weak self] in
            self?.takeDocument()
        }
        // 直したページ（F67）は写真アプリに新しい 1 枚として保存する（撮ったときの写真は消さない）
        doc.onSaveEdited = { [weak self] jpeg, location in
            guard let self else { return false }
            do {
                // 撮ったときの場所を使う（直したときにいる場所ではない。A4）。撮ったときに持っていなければ付けない
                try await self.library.savePhoto(CapturedPhoto(data: jpeg, isProxy: false), location: location)
                return true
            } catch {
                // カメラの画面は隠れているので、まとめの画面で知らせる
                self.doc.problem = self.saveFailureText(error)
                return false
            }
        }
        // 写真の出力の準備（F57）。知らせはメインキューに届く（Apple の説明）。最初の値は delegate を付けたときに届く
        let coordinator = engine.makeReadinessCoordinator()
        let watcher = ReadinessWatcher { [weak self] r in
            self?.photoReadiness = r
        }
        coordinator.delegate = watcher
        readinessCoordinator = coordinator
        readinessWatcher = watcher
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.routeChanged() }
        }
    }

    private func makeDual() -> DualCamera {
        let d = DualCamera()
        d.onState = { [weak self] s in
            guard let self, self.dualRunning, !self.quadRunning else { return }
            let wasRecording = self.cam.recording
            self.replaceCam(s)
            // 続けて替えたときは、最後に頼んだ形（写真かビデオか）で動くまでぼかしを外さない
            if s.running, s.mode == (self.dualPhotoRunning ? .photo : .video) { self.endSwitch(whenDrawnBy: self.dual.presenter) }
            if wasRecording && !s.recording { self.flushAnnouncements() }
        }
        d.onNotice = { [weak self] text in
            self?.show(notice: text)
        }
        madeDual = d
        return d
    }

    private func makeQuad() -> QuadCamera {
        let q = QuadCamera()
        q.onState = { [weak self] s in
            guard let self, self.dualRunning, self.quadRunning else { return }
            if s.running {
                self.quadLastGood = Set(s.quadLenses)
            }
            self.replaceCam(s)
            // 続けて組を替えたときは、最後に選んだ組で動くまでぼかしを外さない
            if s.running, Set(s.quadLenses) == self.quadLenses { self.endSwitch(whenDrawnBy: self.quad.presenter) }
            self.offerLensHint()
        }
        return q
    }

    /// 記録形式のシートを出しているあいだ true（カメラの画面が書く）。閉じたら、待たせていた案内を出す
    @ObservationIgnored var formatSheetOpen = false {
        didSet { if !formatSheetOpen { offerLensHint() } }
    }

    /// 画ごとに操作できることは、見ただけでは分からないので 1 回だけ知らせる。
    /// シートの裏で消えたり、ほかの知らせを消したりしないように、どちらも無くなってから出す
    private func offerLensHint() {
        let key = "hint.lensTouch"
        guard quadRunning, cam.running, !formatSheetOpen, notice == nil, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        show(notice: "それぞれの画をタップでピント、ピンチでズーム", seconds: 6)
    }

    private func apply(_ s: CameraState) {
        // プレビューのボケをやめたときは、理由を知らせる（黙ってやめない）。撮った写真には今までどおり付く
        if s.bokehPreview != cam.bokehPreview {
            if s.bokehPreview == .slow || s.bokehPreview == .failed {
                show(notice: "プレビューではぼけませんが、写真ではぼけます")
            }
        }
        // 録画の一時停止（F58）：本当に止まった・戻ったとき（録画の delegate）に時刻を合わせる
        if s.recordingPaused != cam.recordingPaused {
            if s.recordingPaused {
                recordPausedAt = Date()
            } else if let at = recordPausedAt {
                recordStart = recordStart.map { $0.addingTimeInterval(Date().timeIntervalSince(at)) }
                recordPausedAt = nil
            }
        }
        // カメラがピントと明るさを自動に戻したら（被写体が大きく変わった・組み直した）、タップした所の枠も外す
        if s.focusResets != cam.focusResets, focusPoint != nil { focusPoint = nil }
        let wasRecording = cam.recording
        replaceCam(s)
        if wasRecording && !s.recording { flushAnnouncements() }
        // 録画を止める操作のあとで録画がもう終わっていたら、止める途中の印を外す（終わった知らせを待つものが残っていない）
        if !s.recording && recordBusy && stoppingRecording && recordStart == nil {
            recordBusy = false
            stoppingRecording = false
        }
        // 起動して最初に背面のカメラで写真を動かしたとき、ProRAW を撮れない機種（別の機種から設定を移したときなど）なら
        // 覚えている ProRAW を外す（ProRAW のつもりで 24MP の切り抜き・RAW（合成なし）が止まらないように。B9）
        // フィルム（F70）：背面の写真で ProRAW を撮れると分かったら使えるようにする。選んであれば ProRAW の構成に組み直す
        if !proRAWDevice, s.running, s.mode == .photo, !s.front, s.rawAvailable {
            proRAWDevice = true
            if settings.lookBody?.film != nil, filmActive { applyConfig() }
        }
        if !rawChecked, s.running, s.mode == .photo, !s.front, !proActive, !portraitOn, !panoramaOn, !wantsDual, !host.locked {
            rawChecked = true
            if settings.raw && !s.rawAvailable { settings.raw = false }
        }
        // 同時撮影をやめるところでは、まだ動き出していない知らせでぼかしを外さない。
        // 続けて切り替えたときは、最後に頼んだ構成が組めるまで外さない（途中の画を一瞬見せない）
        if let g = switchFrom, s.configGeneration != g, s.running || !swappingCameras,
           (s.built?.number ?? 0) >= (asked?.number ?? 0) { endSwitch() }
        // ふつうのカメラが動いたので、残していた同時撮影の最後の画を外す
        if s.running, !dualShown.isEmpty { dualShown = [] }
        // 撮る向きの固定（F33）はプロのあいだだけ。おまかせに戻ったら外す
        if s.pro.orientationLocked && !proActive { engine.setOrientationLock(false) }
        // スロー・空間ビデオを録れないと分かったら、通常のビデオに戻す（F13：出せないものは出さない）
        // 黙って戻さない（シネマティックと同じ。T11）
        if s.running, s.mode == .video,
           (settings.videoKind == .slow && !s.slowAvailable) || (settings.videoKind == .spatial && !s.spatialAvailable) {
            let name = settings.videoKind == .slow ? "スロー" : "空間ビデオ"
            settings.videoKind = .normal
            show(notice: "\(name)を使えません。通常のビデオにします")
            applyConfig()
        }
        // シネマティックビデオを使えないと分かったら、通常のビデオに戻して知らせる（黙って戻さない）。
        // 選んだ側のカメラで有効にできなかったときも同じ（反対側が対応していても、そちらへ黙って移らない）
        if s.running, s.mode == .video, settings.videoKind == .cinematic, !s.cinematicAvailable || s.cinematicFailed {
            settings.videoKind = .normal
            show(notice: "シネマティックを使えません。通常のビデオにします")
            applyConfig()
        }
        // 全レンズ（F55）をこの機種・構成で使えないと分かったら、1 枚に戻して知らせる（黙って 1 枚にしない）
        if s.running, s.mode == .photo, settings.allLenses, !s.allLensesAvailable {
            settings.allLenses = false
            show(notice: "全レンズを使えません。1 枚ずつ撮ります")
            applyConfig()
        }
        // あとからピント直し（F61）の情報をこの機種で入れられないと分かったら、ぼかして録る形に戻して知らせる
        if s.running, settings.cinematicRefocus, !s.cinematicRefocusAvailable {
            settings.cinematicRefocus = false
            show(notice: "「撮影後にピントを変更」は使えません。背景をぼかして録画します")
            applyConfig()
        }
        // ポートレートを使えない機種（奥行きを取れるカメラが無い）と分かったら、写真に戻す（F19：出せないものは出さない）
        if s.running, settings.portrait, !s.portraitAvailable {
            settings.portrait = false
            // 黙って写真に戻さない（シネマティックと同じ。D9）
            if s.mode == .photo { show(notice: "ポートレートを使えません。通常の写真にします") }
            if s.mode == .photo { applyConfig() }
        }
        // ポートレートの 48MP を撮れないカメラでは（奥行きつきの 48MP のフォーマットが無い・断られた）、12MP で撮って知らせる（D8）。
        // 設定は書き換えない（前のカメラに無くても、後ろのカメラに戻れば 48MP で撮る。T6）。知らせはカメラごとに 1 回
        if s.running, s.mode == .photo, s.portrait, settings.portrait48, !s.portrait48Available {
            if portrait48Noted != s.front {
                portrait48Noted = s.front
                show(notice: "ポートレートは 12MP で撮ります（48MP は使えません）")
            }
        } else if s.portrait48Available {
            portrait48Noted = nil
        }
        // ポートレート・シネマティックを選んだ側のカメラで使えず、反対側で動いているときは知らせる（黙って移らない。D3）。
        // 切り替えの途中（前の構成の知らせ）では判断しない
        if s.running, switchFrom == nil {
            let fellBack = (s.portrait || s.cinematic) && s.front != settings.front
            if fellBack && !sideFallbackNoted {
                sideFallbackNoted = true
                // 何が使えないのかを名前で伝える（ポートレート・シネマティック）
                let feature = s.cinematic ? "シネマティック" : "ポートレート"
                show(notice: s.front ? "\(feature)は、前面カメラで撮ります" : "\(feature)は、背面カメラで撮ります")
            } else if !fellBack {
                sideFallbackNoted = false
            }
        }
        // スロー・空間ビデオと書類は背面で撮るので、前面の設定は書き換えない
        // （書き換えると、書類から写真に戻ったときに前面を選んでいたのに背面になる）
        // ポートレート・シネマティックも、選んだ側で使えないときは反対側のカメラで動くので書き換えない
        // （利用者がこの中で前後を切り替えたときは、switchCamera で設定を書き換える）
        // カメラを組む前の状態（前後は初めの値）・頼んだ構成を組み終える前の状態でも書き換えない。
        // 同時撮影で開いてすぐに離れたり、切り替えの途中でモードを替えたりすると、選んだ前後が元に戻ってしまう
        if let built = s.built, built.config != nil, built.number >= (asked?.number ?? 0),
           !(s.mode == .video && (settings.videoKind == .slow || settings.videoKind == .spatial)), s.mode != .document,
           !s.portrait, !s.cinematic, settings.front != s.front {
            // 本当に変わったときだけ書く（D3）
            settings.front = s.front
        }
        // 書類は 1 倍で撮るので、写真・ビデオの倍率は書き換えない（戻ったときに元の倍率にする）
        if s.running && s.mode != .document { settings.zoom = s.displayZoom }
    }

    // MARK: - 開始

    /// 初回案内のあと・起動のたびに呼ぶ。カメラの許可を求めてから動かす。
    func start() async {
        // 画面が出たときと active の合図の両方から呼ばれるので、動いている・動かし始めたところなら何もしない
        // プロの試験のあいだは試験のセッションがカメラを使うので動かさない
        // ビューア・書類のまとめ・設定を出しているあいだは止めておく（閉じたら resumeFromOverlay で動かす。C1）
        // 動かし始めたあとで止めた（すぐ離れてすぐ戻った）ときは、もう一度動かす
        guard !proTesting, !overlayPaused, !starting || stopRequested,
              !(permission == .allowed && cam.running && !stopRequested) else { return }
        // App Store のスクリーンショット用の場面（シミュレータだけ。実機では scene は nil）
        if let scene = StoreDemo.scene { applyStoreDemo(scene); return }
        starting = true
        startCount += 1
        let mine = startCount
        // エンジン・同時撮影のキューは順に処理するので、止める途中でも、このあとの start は止めたあとで動く
        stopRequested = false
        defer { if startCount == mine { starting = false } }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permission = .allowed
        case .notDetermined:
            permission = await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        default:
            permission = .denied
        }
        // 許可を待つあいだにアプリを離れた・入り直したときは、あとの start に任せる
        guard permission == .allowed, startCount == mine, !stopRequested else { return }
        refreshMicStatus()
        refreshSaveStatus()
        // 音声の設定（録音の設定にして有効にする）はビデオのときだけ。写真で開いただけでほかのアプリの音を止めない
        if settings.mode == .video { restoreMic() }
        // 提出用のビルド（Experimental.enabled が false）では、前に選んでいたタイムラプスを使わない（A1）
        if !Experimental.enabled && settings.videoKind == .timelapse { settings.videoKind = .normal }
        validateLUT()
        pushTimelapse()
        pushLUT()
        pushLook()
        if wantsDual {
            dualRunning = false
            syncBackend()
        } else if !swapWaiting {
            startEngine()
        }
        await loadLatestThumbnail()
    }

    /// ビューア・書類のまとめ・設定を出しているあいだ、カメラを止めている（C1）
    @ObservationIgnored private var overlayPaused = false

    /// ビューア・書類のまとめ・設定を出したとき：見えていないカメラを止める（電池と熱）。録画中・録画の開始と停止の途中は止めない。
    /// ロック中の拡張はカメラを動かし続けないとシステムに終了させられるので止めない
    func pauseForOverlay() {
        guard !host.locked, !overlayPaused, !cam.recording, !recordBusy, permission == .allowed else { return }
        overlayPaused = true
        stop()
    }

    /// 閉じたとき：止めていたカメラを動かす（閉じているあいだに変えた設定は、動かすときの構成に入る）
    func resumeFromOverlay() {
        guard overlayPaused else { return }
        overlayPaused = false
        // applyConfig が止めていたあいだの分（LUT・写り・タイムラプス・確認の表示・前後同時の左右と歪み補正）を渡してから動かす。
        // 設定画面でプロ ↔ おまかせを替えたとき、動かし直す前に LUT の有無を渡しておく（start でも渡すが、組み直しより先に確実に渡すため）
        pushTimelapse()
        pushLUT()
        pushLook()
        pushAssist()
        madeDual?.setCaptureOptions(mirrorFront: settings.mirrorFront, distortionCorrection: settings.distortionCorrection)
        Task { await start() }
    }

    func stop() {
        stopRequested = true
        cancelCountdown()
        if burstTask != nil { burstEnd() }
        location.setActive(false)
        engine.stop()
        // 次に start() したときに同時撮影から動かし直す
        if dualRunning { stopDual() }
    }

    // MARK: - プロの試験（docs/06 §13 の 1。提出の前に消す）

    /// 試験の専用のセッションがカメラを使っているあいだ true。本体のカメラを動かさない
    private(set) var proTesting = false

    /// 本体のカメラ（と前後同時撮影）を止めてから ready を呼ぶ
    func beginProTest(_ ready: @escaping @MainActor () -> Void) {
        proTesting = true
        let wasDual = dualRunning
        let wasQuad = quadRunning
        stop()
        // エンジン・同時撮影のキューは順に処理するので、この then は上の停止のあとで呼ばれる
        engine.stop { [weak self] in
            guard let self else { return }
            if wasQuad {
                self.quad.stop(then: ready)
            } else if wasDual {
                self.dual.stop(then: ready)
            } else {
                ready()
            }
        }
    }

    /// 試験のセッションを止めたあとで呼ぶ。本体のカメラを動かし直す
    func endProTest() {
        proTesting = false
        Task { await start() }
    }

    // MARK: - モード・記録形式（F2・F3）

    /// ビデオの種類（通常・スロー・タイムラプス・空間ビデオ・シネマティック。F13）。倍率の左のボタンから（案1。プロは記録形式のシートの「種類」から）
    func setVideoKind(_ k: VideoKind) {
        guard Experimental.enabled || k != .timelapse else { return }
        guard !cam.recording, !recordBusy, !(settings.mode == .video && settings.videoKind == k) else { return }
        settings.videoKind = k
        if settings.mode == .video {
            applyConfig()
        } else {
            setMode(.video)
        }
    }

    /// モードの列の「ビデオ」。ビデオのモードでもう一度押したときは、スローなどをやめて通常のビデオに戻す
    func setVideo() {
        guard settings.mode == .video else { return setMode(.video) }
        guard !cam.recording, !recordBusy, settings.videoKind != .normal else { return }
        let was = settings.videoKind.kindName
        setVideoKind(.normal)
        show(notice: "\(was)をやめて、通常のビデオに戻しました")
    }

    func setMode(_ m: CaptureMode) {
        guard m != settings.mode, !cam.recording, !recordBusy else { return }
        // ポートレートを出るときも同じ（D5）
        if portraitOn, photosPending() { return }
        let fromDocument = settings.mode == .document
        cancelCountdown()
        if burstTask != nil { burstEnd() }
        focusPoint = nil
        doc.reset()
        settings.mode = m
        // ビデオに入ったときに、前回選んだマイクに戻す（構成の音声の扱いが変わることがあるので、組み直しより先に）
        if m == .video { restoreMic() }
        // 書類は 1 倍で（超広角の歪みで四隅がずれないように）
        if dualRunning {
            // ほかのモードへ移ると同時撮影は止まる（ビデオに戻るとオンに戻る。design-spec §2）
            syncBackend()
        } else if m == .document {
            pushLUT()
            pushLook()
            guard !swapWaiting else { return }
            beginSwitch(flip: false)
            let c = config
            engine.apply(config: c, zoom: 1, number: ask(c))
        } else {
            // 書類から戻るときは、書類の 1 倍ではなく前に使っていた倍率で組み直す
            applyConfig(zoom: fromDocument ? settings.zoom : nil)
        }
    }

    /// エンジンに最後に頼んだ構成と、その番号。エンジンは組み終えると cam.built に同じ番号を返す
    @ObservationIgnored private var asked: (config: CaptureConfig, number: Int)?
    @ObservationIgnored private var askCount = 0

    private func ask(_ c: CaptureConfig) -> Int {
        askCount += 1
        asked = (c, askCount)
        return askCount
    }

    /// いまと同じ構成か（もう組んである、または、同じ構成をいま組んでいるところ）
    private func alreadyBuilt(_ c: CaptureConfig) -> Bool {
        guard cam.running, let asked, asked.config == c else { return false }
        guard let built = cam.built, built.number >= asked.number else { return true }
        return built.config == c
    }

    /// 設定（モード・解像度・ビデオの記録形式）を変えたあとに呼ぶ。次に撮る分から効く。
    /// カメラの組み方が変わらない設定（1:1 → 16:9 など）では組み直さない（組み直すと、そのたびにプレビューが止まってぼけるため）。
    /// 倍率を渡したとき・always のとき（マイクの差し替えなど、構成に表れない変化）は、同じ構成でも組み直す
    func applyConfig(zoom: Double? = nil, always: Bool = false) {
        // 録画を始める・止める途中（recordBusy）に組み直すと、録画の開始・保存とぶつかる（B3）
        // 止めているあいだ（C1）は組み直さない。閉じて動かすときに、そのときの構成で動かす
        guard permission == .allowed, !cam.recording, !recordBusy, !overlayPaused, !StoreDemo.active else { return }
        pushTimelapse()
        pushLUT()
        pushLook()
        pushAssist()
        madeDual?.setCaptureOptions(mirrorFront: settings.mirrorFront, distortionCorrection: settings.distortionCorrection)
        // 写真で手動の明るさを使えないとき（A1）は、ビデオで決めたシャッター速度・ISO を自動に戻す
        if !manualExposureAllowed && (cam.pro.manual.duration != nil || cam.pro.manual.iso != nil) { autoExposure() }
        if wantsDual || dualRunning {
            let leaving = dualRunning
            syncBackend()
            if dualRunning { return }
            // 同時撮影をやめるところ：同じカメラを 2 つのセッションで同時に使えないので、止まったあとで syncBackend がいまの構成で動かす
            if leaving { return }
        }
        if swapWaiting { return }
        let c = config
        if !always, zoom == nil, alreadyBuilt(c) { return }
        beginSwitch(flip: false)
        engine.apply(config: c, zoom: zoom, number: ask(c))
    }

    /// 写真アプリへの保存を断られているか（A5。ロック中の拡張は撮った分を自分の置き場に残すので出さない）
    func refreshSaveStatus() {
        photoSaveDenied = !host.locked && library.saveDenied
    }

    /// 写真アプリへの保存に失敗したとき。何をすればよいかを添えて知らせる（A5・D8）。
    /// 文は PhotoLibrary.SaveError が持つ（許可がない・ビデオをどこに残したか）。reason は録画を止めた理由（あれば前に添える）
    func saveFailed(_ error: Error, reason: String? = nil) {
        let text = saveFailureText(error)
        show(failure: [reason, text].compactMap { $0 }.joined())
    }

    /// 保存の失敗を知らせる文（許可がないときは、撮る前の注意も出す）
    func saveFailureText(_ error: Error) -> String {
        if let e = error as? PhotoLibrary.SaveError {
            if e.isNotAllowed { photoSaveDenied = !host.locked }
            return e.errorDescription ?? PhotoLibrary.photoFailedText
        }
        AppLog.error("写真アプリに保存する", error)
        return PhotoLibrary.photoFailedText
    }

    private func refreshMicStatus() {
        let s = AVCaptureDevice.authorizationStatus(for: .audio)
        micDenied = s == .denied || s == .restricted
    }

    func loadLatestThumbnail() async {
        // 保存の途中の写真はまだアルバムに無い。出してある新しいサムネイルを、前の写真に戻さない
        guard inFlight == 0 else { return }
        let library = library
        let shown = thumbnail
        // 写真ライブラリに聞くのは待つことがあるので、起動の画面を止めないように別のスレッドで聞く
        let found = await Task.detached(priority: .userInitiated) { library.latestAsset() }.value
        guard let latest = found.asset else {
            // 最後の 1 枚をビューアで消したあと、消した写真を出したままにしない
            if found.known, thumbnail === shown { thumbnail = nil }
            return
        }
        guard let image = await library.thumbnail(for: latest, size: CGSize(width: 144, height: 144)) else { return }
        // 待つあいだに撮った写真のサムネイルを、前の写真で上書きしない
        if thumbnail === shown { thumbnail = image }
    }

    // MARK: - 撮影（F1・F6 のタイマー）

    func shutterPressed() {
        if settings.mode == .document {
            // 撮り直しの 1 枚を仕上げているあいだは、次を撮らない（終わるとまとめが開く）
            guard shutterEnabled, !doc.retaking else { return }
            doc.markCaptured()
            takeDocument()
            return
        }
        if countdown != nil {
            cancelCountdown()
            return
        }
        if panoramaOn {
            panoramaShutter()
            return
        }
        // 夜（重ね撮り）・長時間露光でコマを集めているあいだにもう一度押したら、やめる
        if nightProgress != nil {
            cancelNight()
            return
        }
        guard shutterEnabled, !photoStoreBlocked() else { return }
        if settings.timer > 0 {
            startCountdown(settings.timer)
        } else {
            takePhoto()
        }
    }

    /// 写真アプリへの保存を断られていれば、撮らずに知らせる（撮っても残らないため。ビデオの canStore と同じ。L9）
    private func photoStoreBlocked() -> Bool {
        refreshSaveStatus()
        guard photoSaveDenied else { return false }
        show(notice: "写真に保存できません。設定アプリで許可してください")
        return true
    }

    private func startCountdown(_ seconds: Int) {
        countdown = seconds
        countdownTask = Task { [weak self] in
            var left = seconds
            while left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                left -= 1
                if left > 0 { self.countdown = left }
            }
            guard let self, !Task.isCancelled else { return }
            self.countdown = nil
            // 数えているあいだに撮れない状態（カメラが止まった・仕上げが詰まった）になっていたら撮らない（L11）
            guard self.shutterEnabled else {
                self.show(notice: "いまは撮れないので、タイマーをやめました")
                return
            }
            self.takePhoto()
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    // MARK: - 連写（F13）

    /// 連写で撮った枚数（連写中だけ）
    private(set) var burstCount: Int?
    private var burstTask: Task<Void, Never>?
    /// 連写の間隔の下限（秒）。仕上げ中の枚数が上限に届いたら空くまで待つ（1 枚ずつ順に撮る。Phase 0 の T7c）
    static let burstInterval = 0.12

    /// シャッターを押し続けたとき（連写がオンのとき）
    func burstBegin() {
        // ポートレートは 1 枚ずつ（奥行きつきの写真は続けて撮らない）
        guard settings.mode == .photo, !portraitOn, !framePhotoOn, !dualRunning, settings.burst, burstTask == nil, countdown == nil, shutterEnabled else { return }
        guard !photoStoreBlocked() else { return }
        // フィルム（F70）は 1 枚ずつ ProRAW から現像するので、連写しない（押し続けても 1 枚）
        if filmActive {
            show(notice: "フィルムでは連写を使えません")
            return
        }
        burstCount = 0
        burstTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.shutterEnabled {
                    self.takePhoto()
                    self.burstCount = (self.burstCount ?? 0) + 1
                }
                try? await Task.sleep(for: .seconds(Self.burstInterval))
            }
        }
    }

    /// 指を離したとき
    func burstEnd() {
        burstTask?.cancel()
        burstTask = nil
        if let n = burstCount, n > 0 { show(notice: "\(n) 枚撮りました") }
        burstCount = nil
    }

    /// シャッターを押した時点の写り・LUT・縦横比・撮影場所。仕上げ（finish）は撮ったあとで時間がかかるので、
    /// そのあいだに利用者が設定を変えても、押したときの設定で保存する
    private struct ShotStyle {
        let look: LookSelection
        let lutID: String?
        let lutStrength: Double
        /// 切り抜く縦横比。縦横比を選べるのは写真のときだけなので、ビデオ中の静止画などでは 4:3（切り抜かない）
        let aspect: AspectRatio
        let bokeh: Bool
        let focal35: Double
        let location: CLLocation?
        /// 写し込む日付（F20）。押した時点の日付
        let dateText: String?
        /// 押した時点の記録形式（残り枚数の見積もりに使う）
        let sizeKey: String
    }

    private func currentStyle() -> ShotStyle {
        ShotStyle(look: lookSelection,
                  lutID: lutActive ? settings.lut : nil,
                  lutStrength: lutStrength,
                  // パノラマ（F45）は切り抜かない
                  aspect: settings.mode == .photo && !panoramaOn ? settings.aspect : .r4x3,
                  bokeh: cam.portrait && lookSelection.lens != nil,
                  focal35: 24 * max(cam.displayZoom, 0.5),
                  location: shotLocation,
                  dateText: lookSelection.date ? EraDate.text(for: Date()) : nil,
                  sizeKey: photoSizeKey)
    }

    private func takePhoto() {
        if quadRunning {
            takeQuadPhoto()
            return
        }
        if dualRunning {
            takeDualPhoto()
            return
        }
        if nightOn {
            // 星空（F46）：押す前の 1 秒、三脚に載せたように止まっていれば、15 秒まで集める
            let tripod = level.stillSeconds >= Self.stillForAstro
            takeStack(tripod ? .astro(seconds: Self.astroSeconds) : .night)
            return
        }
        if bestShotOn {
            takeBestShot()
            return
        }
        if longExposureOn {
            // 止まっていれば（三脚・置いた状態）位置を合わせない。合わせる補間で柔らかくならず、計算も軽い
            let still = level.stillSeconds >= Self.stillForLongExposure
            takeStack(.longExposure(seconds: Double(settings.longExposureSeconds), align: !still))
            return
        }
        if bracketOn {
            takeBracket()
            return
        }
        if allLensesWanted && cam.allLenses {
            takeAllLenses()
            return
        }
        inFlight += 1
        let style = currentStyle()
        engine.capturePhoto(willCapture: { [weak self] in
            self?.signalCaptured()
        }, done: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let photo):
                Task { await self.finish(photo, style) }
            case .failure(let text):
                self.inFlight -= 1
                self.show(failure: text)
            }
        })
    }

    /// 写真の前後同時撮影（F48）：いま画面に出している合成を、元の大きさで作り直して 1 枚の HEIF にする。
    /// 写り（本体）・LUT・日付・縦横比の切り抜きは合成のときに済ませてある
    private func takeDualPhoto() {
        inFlight += 1
        signalCaptured()
        let style = currentStyle()
        dual.snapshotPhoto { [weak self] data in
            guard let self else { return }
            guard let data else {
                self.inFlight -= 1
                self.show(failure: "写真を撮れませんでした")
                return
            }
            var photo = CapturedPhoto(data: data, isProxy: false)
            photo.finished = true
            Task { await self.finish(photo, style) }
        }
    }

    /// カメラごとの同時撮影（F68）：いま動いているカメラの最後のコマを 1 枚ずつ HEIF にし、通常の写真と同じ仕上げ（写り・縦横比・撮影場所）で保存する。
    /// 写真の出力は使わない（コマから作るので、シャッターの音の決まりに関わらない）
    private func takeQuadPhoto() {
        // 何枚になるかはコマを読んでから分かるので、まず 1 つ数えておき、届いた枚数に合わせて直す
        inFlight += 1
        signalCaptured()
        let style = currentStyle()
        quad.snapshot { [weak self] shots, missing in
            guard let self else { return }
            self.inFlight += shots.count - 1
            if !missing.isEmpty {
                self.show(failure: shots.isEmpty ? "写真を撮れませんでした" : "\(missing.map(\.name).joined(separator: "・"))のカメラでは撮れませんでした")
            }
            for shot in shots {
                Task { await self.finish(CapturedPhoto(data: shot.data, isProxy: false), style) }
            }
        }
    }

    /// ブラケット（F27）：3 枚続けて撮り、1 枚ずつ仕上げて保存する
    private func takeBracket() {
        let n = CaptureEngine.bracketStops.count
        inFlight += n
        let style = currentStyle()
        engine.captureBracket(willCapture: { [weak self] in
            self?.signalCaptured()
        }, each: { [weak self] photo in
            guard let self else { return }
            Task { await self.finish(photo, style) }
        }, done: { [weak self] got, error in
            guard let self else { return }
            // 届かなかった分を戻す
            self.inFlight -= max(0, n - got)
            if let error { self.show(failure: got > 0 ? "AE ブラケットの一部を撮れませんでした" : error) }
        })
    }

    // MARK: - 後ろのレンズ全部で同時（F55）

    /// 全レンズで撮りたい（写真で選んでいて、使える撮り方のとき）。カメラに頼む構成はこれで決める（撮れるかはカメラの状態 cam.allLenses）。
    /// 背面のまとめたカメラを機種の標準の大きさで使うので、前面・プロ（レンズ 1 本）・ポートレート・パノラマ・前後同時・ProRAW・
    /// フィルム（ProRAW で撮って現像する）・コマから作る撮り方・ロック中の拡張では使わない
    var allLensesWanted: Bool {
        Experimental.enabled && !SilentFallback.framesOnly && settings.mode == .photo && settings.allLenses && !settings.front && !portraitOn && !panoramaOn && !dualPhotoOn
            && !host.locked && !proActive && !settings.raw && !filmActive && !framePhotoOn
    }

    /// 全レンズ（F55）：1 回押すと、レンズごとの写真を 1 枚ずつ仕上げて保存する（写り・縦横比は 1 枚ずつ当てる）
    private func takeAllLenses() {
        let n = cam.allLensesCount
        inFlight += n
        let style = currentStyle()
        engine.captureAllLenses(count: n, willCapture: { [weak self] in
            self?.signalCaptured()
        }, each: { [weak self] photo in
            guard let self else { return }
            Task { await self.finish(photo, style) }
        }, done: { [weak self] got, error in
            guard let self else { return }
            self.inFlight -= max(0, n - got)
            if let error {
                self.show(failure: got > 0 ? "一部のレンズで撮れませんでした" : error)
            } else {
                self.show(notice: "\(got) つのレンズで 1 枚ずつ撮りました", seconds: 2)
            }
        })
    }

    // MARK: - 夜（重ね撮り。F41）

    /// 夜を選べるか：写真（ポートレート・ProRAW・RAW（合成なし）以外）。ロック中の拡張では使わない（重ねるのに大きなメモリを使うため）。
    /// 計算のもと（カーネル）を読めない機種では出さない
    var nightAllowed: Bool { nightChoice && !rawOn && !bayerWanted }

    /// 記録形式のシートに夜の切り替えを出すか（ProRAW・RAW（合成なし）を選んでいても出し、オンにしたらそれを外す）
    var nightChoice: Bool {
        settings.mode == .photo && !host.locked && !portraitOn && !panoramaOn && !dualPhotoOn && NightKernels.shared != nil
    }

    /// いま夜で撮るか
    var nightOn: Bool { settings.night && nightAllowed }

    /// いま長時間露光（F43）で撮るか。夜と同じ条件（写真・ポートレート以外・ProRAW と RAW（合成なし）以外・ロック中の拡張以外）。
    /// 夜と同時には選べない（選ぶときに片方を外す。両方が残っていたら夜を使う）
    var longExposureOn: Bool { settings.longExposure && nightAllowed && !nightOn }

    /// いまベストショット（F44）で撮るか。夜と同じ条件で、夜・長時間露光を選んでいないとき
    var bestShotOn: Bool { settings.bestShot && nightAllowed && !nightOn && !longExposureOn }

    /// プレビューと同じ流れのコマから写真を作る撮り方（夜・長時間露光・ベストショット）。写真の出力を使わず、写り・LUT・連写・48MP を使わない
    var framePhotoOn: Bool { nightOn || longExposureOn || bestShotOn || panoramaOn }

    /// コマから写真を作る撮り方の名前（記録形式のシートと説明に出す）。使っていなければ nil
    var framePhotoName: String? {
        if nightOn { return "ナイトモード" }
        if longExposureOn { return "長時間露光" }
        if bestShotOn { return "ベストショット" }
        if panoramaOn { return "パノラマ" }
        return nil
    }

    // MARK: - 構図のアドバイス（F47）

    /// 構図のアドバイスを使う：設定でオンにしていて、写真（パノラマ以外）。ロック中の拡張では出さない（設定を渡していない）
    var coachWanted: Bool { settings.compositionCoach && settings.mode == .photo && !panoramaOn && !host.locked }

    /// いま出している助言（1 つだけ）
    private(set) var coachHint: String?
    /// 直前に見た場面で出したい助言（2 回続けて同じなら出す。一瞬の動きで出さない）
    @ObservationIgnored private var coachCandidate: String?
    /// 助言ごとの、最後に出した時刻（同じ助言を続けて出さない）
    @ObservationIgnored private var coachShown: [String: Date] = [:]
    @ObservationIgnored private var coachHide: Task<Void, Never>?
    /// 1 つの助言を出しておく秒数と、同じ助言を次に出すまでの秒数
    static let coachShowSeconds = 3.0
    static let coachRepeatSeconds = 12.0

    /// 撮っている・録っている・数えているあいだは出さない
    private var coachQuiet: Bool {
        cam.recording || countdown != nil || nightProgress != nil || panoramaStatus != nil || bestShotBusy || burstCount != nil || !cam.running
    }

    private func coachObserved(_ o: CoachObservation) {
        guard coachWanted, !coachQuiet else {
            clearCoach()
            return
        }
        let hint = Self.coachAdvice(o, tilt: level.flat ? nil : level.angle)
        // 出している助言の場面でなくなったら消す
        if let shown = coachHint, shown != hint { clearCoach() }
        defer { coachCandidate = hint }
        guard let hint, hint == coachCandidate, coachHint == nil else { return }
        if let at = coachShown[hint], Date().timeIntervalSince(at) < Self.coachRepeatSeconds { return }
        coachShown[hint] = Date()
        coachHint = hint
        coachHide?.cancel()
        coachHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.coachShowSeconds))
            guard !Task.isCancelled else { return }
            self?.coachHint = nil
        }
    }

    private func clearCoach() {
        coachHide?.cancel()
        coachHide = nil
        coachHint = nil
    }

    /// 場面から助言を 1 つ選ぶ（傾き → 頭の上 → 端が切れている → 三分割の順）。言うことが無ければ nil。
    /// tilt は水準器の傾き（度。正は右に傾いている）。画面が上か下を向いているときは nil
    nonisolated static func coachAdvice(_ o: CoachObservation, tilt: Double?) -> String? {
        if let t = tilt, abs(t) >= 1.5, abs(t) <= 10 {
            // 10 度を超える傾きは、わざと傾けていると見て何も言わない
            return t > 0 ? "少し右に傾いています" : "少し左に傾いています"
        }
        // 顔の上の端が画面の上の端に近い（頭の上が切れる・詰まる）
        if o.faces.contains(where: { $0.maxY > 0.95 && $0.height < 0.5 }) {
            return "頭の上が詰まっています"
        }
        guard let s = o.subject else { return nil }
        let area = s.width * s.height
        // 画面の大半を占める物・小さすぎる物は、端や位置を言わない
        guard area >= 0.02, area <= 0.6 else { return nil }
        if (s.minX < 0.02 || s.maxX > 0.98) && s.width < 0.8 {
            return "被写体の端が切れています"
        }
        // 目立つ物が 1 つで小さめのとき、横の位置が中央でも三分割の線でもなければ
        guard o.subjectCount == 1, area <= 0.35 else { return nil }
        let x = s.midX
        let fromCenter = abs(x - 0.5)
        let fromThird = min(abs(x - 1.0 / 3), abs(x - 2.0 / 3))
        if fromCenter > 0.08 && fromThird > 0.07 {
            return "被写体を三分割の線に寄せると落ち着きます"
        }
        return nil
    }

    // MARK: - パノラマ（F45）

    /// パノラマを選んでいる（写真のモードの中の種類。ロック中の拡張では出さない）
    /// 後ろのカメラだけ（動かす向きの決まりが後ろのカメラの向きで作ってある。前のカメラでは出さない。C10）
    var panoramaOn: Bool { settings.mode == .photo && settings.panorama && !settings.front && !portraitOn && !host.locked }

    /// 撮っているあいだの様子（撮っていなければ nil）
    private(set) var panoramaStatus: PanoramaStatus? {
        didSet { panoramaActive = panoramaStatus != nil }
    }
    /// パノラマを撮っているところか（進み具合は細かく変わるので、始まりと終わりだけを見たい画面はこちらを読む）
    private(set) var panoramaActive = false {
        didSet { collecting = panoramaActive || nightProgress != nil }
    }

    /// 続けてコマを集めているところか（夜・長時間露光・星空・パノラマ）。そのあいだは、画角・ピント・撮り方が変わる操作を受けない
    /// （途中で変わると、重ねる・つなぐ画がそろわなくなる）。やめる・終えるのはシャッターと「やめる」だけ
    private(set) var collecting = false

    /// パノラマをやめる（ほかの撮影方法を選んだとき。setShoot から）
    func clearPanorama() {
        guard !cam.recording, panoramaStatus == nil, settings.panorama else { return }
        settings.panorama = false
        if settings.mode == .photo {
            cancelCountdown()
            focusPoint = nil
            applyConfig()
        }
    }

    /// 撮影方法の「パノラマ」を選んだとき（setShoot から）
    func setPanorama() {
        guard !cam.recording, !panoramaOn else { return }
        settings.portrait = false
        settings.panorama = true
        if settings.mode == .photo {
            cancelCountdown()
            if burstTask != nil { burstEnd() }
            focusPoint = nil
            applyConfig()
        } else {
            setMode(.photo)
        }
    }

    /// パノラマのシャッター：撮っていなければ始め、撮っていれば終えて保存する（タイマーは使わない）
    private func panoramaShutter() {
        if panoramaStatus != nil {
            engine.finishPanorama()
            return
        }
        guard shutterEnabled, !photoStoreBlocked() else { return }
        guard cam.panoramaReady else {
            show(notice: "パノラマの準備ができていません")
            return
        }
        inFlight += 1
        panoramaStatus = PanoramaStatus(fraction: 0, warning: nil)
        let style = currentStyle()
        engine.startPanorama(progress: { [weak self] status in
            guard let self, self.panoramaStatus != nil else { return }
            self.panoramaStatus = status
        }, done: { [weak self] result in
            guard let self else { return }
            self.panoramaStatus = nil
            switch result {
            case .done(let photo, let width, let height, let note):
                self.signalCaptured()
                self.show(notice: note.map { "\($0)（\(width) × \(height)）" } ?? "パノラマを保存します（\(width) × \(height)）")
                Task { await self.finish(photo, style) }
            case .failure(let text):
                self.inFlight -= 1
                self.show(failure: text)
            case .cancelled:
                self.inFlight -= 1
                self.show(notice: "パノラマをやめました")
            }
        })
    }

    /// パノラマをやめる（保存しない）
    func cancelPanorama() {
        guard panoramaStatus != nil else { return }
        engine.cancelPanorama()
    }

    /// ベストショットで選んでいる最中（押してから保存に回すまで）
    private(set) var bestShotBusy = false

    /// ベストショット（F44）：押した前後のコマから 1 枚を選んで保存する
    private func takeBestShot() {
        guard !bestShotBusy else { return }
        guard cam.bestShotReady else {
            show(notice: "ベストショットの準備ができていません")
            return
        }
        inFlight += 1
        bestShotBusy = true
        let style = currentStyle()
        engine.captureBestShot { [weak self] result in
            guard let self else { return }
            self.bestShotBusy = false
            switch result {
            case .done(let photo, let candidates, let faces):
                self.signalCaptured()
                self.show(notice: faces ? "\(candidates) 枚から、顔とぶれで選びました" : "\(candidates) 枚から、ぶれの少ない 1 枚を選びました")
                Task { await self.finish(photo, style) }
            case .failure(let text):
                self.inFlight -= 1
                self.show(failure: text)
            }
        }
    }

    /// 長時間露光で「止まっている」とみなす秒数（これだけ続けて止まっていたら位置を合わせない）
    static let stillForLongExposure = 0.5
    /// 夜で「三脚に載っている」とみなす秒数と、そのとき集める秒数（星空。F46）
    static let stillForAstro = 1.0
    static let astroSeconds = 15.0

    /// 端末が止まっているかを見るか（カメラが動いていて、使う撮り方を選んでいるあいだだけ）
    var motionWanted: Bool { cam.running && (longExposureOn || nightOn || coachWanted) }

    /// コマを集めているあいだの様子（集めていなければ nil）
    struct StackProgress: Equatable {
        var plan: StackPlan
        /// 重ねた数と目標の数
        var done: Int
        var total: Int
        /// 時間で終わる撮り方（長時間露光・星空）の始まりと終わり
        var span: ClosedRange<Date>?
    }

    /// コマを集めているあいだの、重ねた数と目標の数（集めていなければ nil）
    private(set) var nightProgress: StackProgress? {
        didSet { collecting = panoramaActive || nightProgress != nil }
    }

    /// 夜・長時間露光で撮る（コマを集めて重ねる）
    private func takeStack(_ plan: StackPlan) {
        guard nightProgress == nil else { return }
        guard cam.nightReady else {
            show(notice: "\(plan.name)の準備ができていません")
            return
        }
        inFlight += 1
        var span: ClosedRange<Date>?
        switch plan {
        case .longExposure(let seconds, _), .astro(let seconds):
            let now = Date()
            span = now...now.addingTimeInterval(seconds)
        case .night:
            break
        }
        nightProgress = StackProgress(plan: plan, done: 0, total: plan.target, span: span)
        let style = currentStyle()
        engine.captureNight(plan: plan, progress: { [weak self] n, total in
            guard let self, self.nightProgress != nil else { return }
            self.nightProgress?.done = n
            self.nightProgress?.total = total
        }, done: { [weak self] result in
            guard let self else { return }
            self.nightProgress = nil
            switch result {
            case .done(let photo, let frames, let skipped):
                self.signalCaptured()
                let extra = skipped > 0 ? "（ぶれのため \(skipped) 枚は除きました）" : ""
                if case .astro(let seconds) = plan {
                    self.show(notice: "三脚で \(Int(seconds)) 秒、\(frames) 枚を合成しました\(extra)")
                } else {
                    self.show(notice: "\(frames) 枚を合成しました\(extra)")
                }
                Task { await self.finish(photo, style) }
            case .failure(let text):
                self.inFlight -= 1
                self.show(failure: text)
            case .cancelled:
                self.inFlight -= 1
                self.show(notice: "\(plan.name)をやめました")
            }
        })
    }

    /// 夜（重ね撮り）・長時間露光をやめる（保存しない）
    func cancelNight() {
        guard nightProgress != nil else { return }
        engine.cancelNight()
    }

    // MARK: - QR（F8）

    /// 読み取った QR・バーコード（F53）の内容（バナーに出す）。見えなくなって少し経ったら消す
    private(set) var readCode: ReadCode?
    private var qrLastSeen = Date.distantPast
    private var qrTask: Task<Void, Never>?
    /// QR が見えなくなってからバナーを消すまで（秒）。同じ内容のあいだは出したまま（点滅させない）
    static let qrHold = 1.5

    private func qrSeen(_ code: ReadCode) {
        guard settings.mode == .photo else { return }
        qrLastSeen = Date()
        if readCode != code { readCode = code }
        if qrTask == nil {
            qrTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard let self else { return }
                    if Date().timeIntervalSince(self.qrLastSeen) > Self.qrHold || self.settings.mode != .photo {
                        self.readCode = nil
                        self.qrTask = nil
                        return
                    }
                }
            }
        }
    }

    func copyQR() {
        guard let t = readCode?.text else { return }
        UIPasteboard.general.string = t
        show(notice: "コピーしました")
    }

    func openQR() {
        guard let u = readCode?.url else { return }
        host.openURL(u)
    }

    // MARK: - ボタンで撮る（F10）

    /// 音量ボタン・カメラコントロールで撮る。画面のシャッター・録画ボタンと同じ動き
    func hardwareShutter() {
        switch settings.mode {
        case .video: recordPressed()
        case .photo, .document: shutterPressed()
        }
    }

    /// 音量を上げるボタン（F65。onCameraCaptureEvent の secondary）。設定の役をする。録画中・タイマー中は切り替えずにシャッターと同じにする
    /// （録画を止める・タイマーをやめる手段を残すため）
    func hardwareSecondary() {
        // 夜・パノラマ・ベストショット・連写の途中も切り替えない（途中のコマが別の構成に混ざる。B7）
        let busy = cam.recording || countdown != nil || recordBusy
            || nightProgress != nil || panoramaStatus != nil || bestShotBusy || burstCount != nil
        switch settings.volumeUp {
        case .shutter:
            hardwareShutter()
        case .toggleMode:
            if busy { hardwareShutter(); return }
            guard settings.mode != .document else { return }
            setMode(settings.mode == .photo ? .video : .photo)
            show(notice: settings.mode == .photo ? "写真" : "ビデオ", seconds: 1.5)
        case .switchCamera:
            if busy { hardwareShutter(); return }
            guard permission == .allowed, cam.running else { return }
            switchCamera()
        }
    }

    // MARK: - 手の形でタイマー（F65）

    /// 手の形でタイマーを使うか：写真（パノラマ・前後同時以外）で、設定がオン。ロック中の拡張では使わない（重い処理を入れない）
    var handTimerWanted: Bool {
        settings.handTimer && settings.mode == .photo && !panoramaOn && !wantsDual && !host.locked
    }

    /// 開いた手のひらを 0.5 秒見せたとき：タイマー（設定の秒数、0 なら 3 秒）を始める。撮っている途中・タイマー中は何もしない
    private func handSignaled() {
        guard handTimerWanted, cam.handSignal, countdown == nil, burstCount == nil, nightProgress == nil,
              !bestShotBusy, shutterEnabled, !photoStoreBlocked() else { return }
        let seconds = settings.timer > 0 ? settings.timer : 3
        if settings.haptic { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        show(notice: "手のひらを見つけました。\(seconds) 秒後に撮ります", seconds: 2)
        startCountdown(seconds)
    }

    // MARK: - 書類（F7）

    /// S-05（書類のまとめ）を開いているあいだは自動で撮らない
    var reviewingDocument = false

    /// 書類を 1 枚撮って補正し、ページに足す。補正したページは写真アプリにも保存する（S-05 の注記）
    private func takeDocument() {
        let quad = doc.quad
        // 撮った場所は押した時点のもの（直したページの保存にも使う。A4）
        let location = shotLocation
        // 押した時点から数える（撮っているあいだに S-05 で PDF を作って、このページが抜けないように）
        let shot = doc.beginShot()
        inFlight += 1
        engine.capturePhoto(willCapture: { [weak self] in
            self?.signalCaptured()
        }, done: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let photo):
                Task {
                    if let page = await self.doc.add(photoData: photo.data, fallback: quad, shot: shot, location: location) {
                        do {
                            try await self.library.savePhoto(CapturedPhoto(data: page.jpeg, isProxy: false), location: location)
                            self.doc.markSaved(page.id)
                        } catch {
                            self.saveFailed(error)
                        }
                    } else {
                        // 補正できなくても、撮った写真は失わない
                        do {
                            try await self.library.savePhoto(photo, location: location)
                            self.show(failure: "書類を補正できなかったので、撮ったままの写真を保存しました")
                        } catch {
                            self.saveFailed(error)
                        }
                    }
                    self.inFlight -= 1
                }
            case .failure(let text):
                self.doc.cancelShot(shot)
                self.inFlight -= 1
                self.show(failure: text)
            }
        })
    }

    /// 撮れたときの振動
    @ObservationIgnored private lazy var shotHaptic = UIImpactFeedbackGenerator(style: .light)

    /// シャッターに指が触れたとき：撮れた瞬間に遅れずに震えるよう、先に用意しておく（用意は数秒で切れる。Apple の説明）
    /// https://developer.apple.com/documentation/uikit/uifeedbackgenerator/prepare()
    func shutterTouched() {
        if settings.haptic && !cam.recording { shotHaptic.prepare() }
    }

    /// 撮れたときの合図（音の代わり）：軽い振動と画面を一瞬暗くする。どちらも設定で切れる。
    private func signalCaptured() {
        // 録画中は震わせない（振動の音がマイクに入るため。録画中の静止画。S3）
        if settings.haptic && !cam.recording { shotHaptic.impactOccurred() }
        if settings.dim { flashCount += 1 }
    }

    private func finish(_ original: CapturedPhoto, _ style: ShotStyle) async {
        var photo = original
        // 写り（F19）：レンズ → 本体 → LUT の順に当て、縦横比の切り抜きも一緒に行う。ProRAW と仮の画像（24MP）には当てない。
        // 当てられなかったら、当てずに下の LUT・切り抜きへ進む（撮った写真は必ず残す）
        let look = style.look
        if let body = look.body, let stock = body.film {
            // フィルム（F70）：ProRAW を現像して HEIF だけを保存する（DNG は保存しない）。縦横比の切り抜きとレンズも現像の中で行う
            if photo.isRAW {
                developing += 1
                let job = FilmJob(dng: photo.data, stock: stock, strength: look.bodyStrength, lens: look.lens,
                                  lensStrength: look.lensStrength, aperture: look.aperture, focal35: style.focal35, aspect: style.aspect)
                let result = await FilmWorker.shared.develop(job)
                developing -= 1
                switch result {
                case .success(let out):
                    photo = CapturedPhoto(data: out, isProxy: false, finished: true)
                case .failure(let error):
                    // 撮ったものは失わない：DNG のまま保存して、理由を知らせる
                    show(failure: error.message + "ProRAW（DNG）のまま保存します")
                }
            } else {
                show(failure: "ProRAW で撮れなかったので、フィルムを当てずに保存します")
            }
        } else if !look.isEmpty && !photo.isRAW && !photo.isProxy && !photo.finished {
            let cube = style.lutID.flatMap { LUTStore.shared.cube($0) }
            let job = LookJob(data: photo.data, look: look, aspect: style.aspect, lut: cube, lutStrength: style.lutStrength,
                              depth: photo.depth, wantsBokeh: style.bokeh, focus: photo.focus,
                              fallbackFocal35: style.focal35, dateText: style.dateText)
            switch await LookWorker.shared.run(job) {
            case .done(let out, let note):
                photo = CapturedPhoto(data: out, isProxy: false, finished: true)
                if let note { show(notice: note) }
            case .failed:
                show(failure: "写りを当てられなかったので、そのまま保存します")
            }
        }
        // LUT（F15）：当てた画素だけを保存する。ProRAW と仮の画像（24MP）には当てない。
        // 縦横比（F14）の切り抜きも一緒に行う（展開・書き直しを 1 回にする。A9）
        if !photo.isRAW && !photo.isProxy && !photo.finished, let id = style.lutID, let cube = LUTStore.shared.cube(id) {
            let src = photo.data
            let strength = style.lutStrength
            // 1 枚ずつ順に（48MP を同時にいくつも展開しない）
            if let out = await LookWorker.shared.applyLUT(src, cube: cube, strength: strength, aspect: style.aspect) {
                photo = CapturedPhoto(data: out, isProxy: false, finished: true)
            } else {
                show(failure: "LUT を当てられなかったので、そのまま保存します")
            }
        }
        // 縦横比（F14）：4:3 以外は中央を切り抜く。ProRAW と仮の画像（24MP）は切り抜かない
        let aspect = style.aspect
        if aspect != .r4x3 && !photo.isRAW && !photo.isProxy && !photo.finished {
            let src = photo.data
            if let cropped = await LookWorker.shared.crop(src, to: aspect) {
                photo = CapturedPhoto(data: cropped, isProxy: false)
            } else {
                show(failure: "\(aspect.rawValue) に切り抜けなかったので、4:3 のまま保存します")
            }
        }
        // サムネイルは保存を待たずに出す（体感で待たせない。F1）
        let data = photo.data
        if !photo.isProxy { lastPhotoBytes = (data.count, style.sizeKey) }
        let thumb = await Task.detached(priority: .userInitiated) { Self.makeThumbnail(data) }.value
        if let thumb { thumbnail = thumb }
        do {
            try await library.savePhoto(photo, location: style.location)
        } catch {
            saveFailed(error)
        }
        inFlight -= 1
    }

    nonisolated private static func makeThumbnail(_ data: Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // 写真に入っている縮小画像があればそれを使う（12MP〜48MP を展開し直さない。C6）
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 200,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: - 録画（F2）

    /// 録画ボタン。録画中なら止める。
    func recordPressed() {
        if cam.recording {
            // 録画の終わり（recordingFinished で recordStart が nil）が、cam.recording が false になる知らせより先に届くことがある。
            // そのあいだに押されても止めるものは無く、終わった知らせも来ないので recordBusy が戻らなくなる（組み直しも録画もできなくなる）
            guard !recordBusy, recordStart != nil else { return }
            recordBusy = true
            stoppingRecording = true
            if dualRunning { dual.stopRecording() } else { engine.stopRecording() }
            return
        }
        guard recordEnabled else { return }
        // 空間ビデオは横向きでだけ録る（B9）
        if spatialNeedsLandscape {
            show(notice: CaptureEngine.spatialLandscapeNote)
            return
        }
        recordBusy = true
        Task { await beginRecording() }
    }

    private func beginRecording() async {
        // 外部ストレージに録る設定なのに、つながっていない：本体に録ることを先に知らせる（黙って本体に録らない。T7）
        if proActive, settings.recordExternal, external.device == nil {
            show(notice: "外部ストレージが無いので、この iPhone に録ります")
        }
        // 録ったあとで保存できないと分かるのを防ぐため、先に保存の許可を確かめる。
        // 外部ストレージ・ファイルアプリに入れるときは写真アプリを使わないので確かめない（T7）
        let toPhotos = !recordsExternal && !(proVideo && !dualRunning && settings.videoDestination == .files)
        let canStore = toPhotos ? await library.canStore() : true
        guard canStore else {
            recordBusy = false
            refreshSaveStatus()
            show(notice: "写真に保存できません。設定アプリで許可してください")
            return
        }
        // マイクの許可は初めて録るときに求める（design-spec §2）。断られたら音なしで録る
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            if await AVCaptureDevice.requestAccess(for: .audio) {
                if dualRunning {
                    // 同時撮影は別のセッションなので、そちらにマイクをつなぎ直す（録画の開始より先に、同じキューで行う）
                    dual.refreshAudio(withAudio: currentMic != .silent)
                } else {
                    engine.refreshAudio()
                }
            }
        }
        refreshMicStatus()
        if recordsExternal {
            // 外部ストレージ（F29）：保存先を作ってから録り始める。作れなければ録らずに理由を出す（本体に黙って録らない）
            do {
                let url = try await external.nextMovieURL()
                externalRecording = url
                engine.setExternalDestination(url)
            } catch {
                recordBusy = false
                // 何をすればよいかを添える（D8）。許可の理由はすでに「設定アプリで許可してください」まで書いてある
                if case ExternalStorage.Failure.denied = error {
                    show(failure: error.localizedDescription)
                } else {
                    show(failure: "\(error.localizedDescription)つなぎ直すか、記録形式の「保存先」を「この iPhone」にしてください")
                }
                return
            }
        }
        // スレートとタイムコード（F35）をファイルに入れる（プロの通常のビデオ）
        if proVideo && !dualRunning { engine.setNextMetadata(recordMetadata()) }
        // 録画の決まり（F37）：録画を始めたら色を固定する・コマが落ちたときの動き
        if dualRunning {
            dual.setRecordOptions(lockWB: settings.lockWBOnRecord, dropAction: settings.dropAction)
        } else {
            engine.setRecordOptions(lockWB: settings.lockWBOnRecord, dropAction: settings.dropAction)
        }
        // 録画を閉じて写真アプリに入れ終えるまでは、途中で裏へ回っても止められないようにする（A3）。
        // 止めたのが利用者でも、着信やアプリの切り替えでも同じ（recordingFinished で終える）
        recordBackgroundEnd?()
        recordBackgroundEnd = host.beginBackgroundWork("録画の保存")
        let start = dualRunning ? dual.startRecording : engine.startRecording
        start({ [weak self] in
            guard let self else { return }
            self.recordStart = Date()
            self.recordLocation = self.shotLocation
            self.takeStartTimecode = self.currentTimecodeSeconds(at: Date())
            self.recordBusy = false
            if self.settings.haptic { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            self.watchSpace()
            self.startAutoStill()
        }, { [weak self] result in
            guard let self else { return }
            Task { await self.recordingFinished(result) }
        })
    }

    /// 録画の一時停止・再開（F58）。止められる録画（MovieFileOutput の通常のビデオ）のときだけ
    func toggleRecordPause() {
        guard cam.recording, cam.recordPausable, !dualRunning else { return }
        // 再開する側では録画が動き出すので震わせない。止める側も、止まりきる前の音が入りうるので震わせない（S3）
        engine.setRecordingPaused(!cam.recordingPaused)
    }

    /// 録画中に写真を自動で撮る（F42）。録画中の白い丸のボタンと同じ道を通るので、音は鳴らない
    private func startAutoStill() {
        autoStillTask?.cancel()
        autoStillTask = nil
        let interval = settings.autoStill
        // あとからピント直しのシネマティック（F61）は、録画中の静止画を撮れない（写真の出力もコマの出力もつながない）
        // 写り・LUT を当てないシネマティック（D1）も撮れない（stillWhileRecordingAvailable と同じ）
        if interval > 0, settings.videoKind != .timelapse, cam.cinematicRefocus || !stillWhileRecordingAvailable {
            show(notice: "この記録形式では、録画中の写真は撮れません", seconds: 6)
        }
        guard interval > 0, settings.videoKind != .timelapse, !cam.cinematicRefocus, stillWhileRecordingAvailable else { return }
        show(notice: interval < 60 ? "\(Int(interval)) 秒ごとに写真を撮ります" : "\(Int(interval / 60)) 分ごとに写真を撮ります")
        autoStillTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self, self.cam.recording else { return }
                // 録画を一時停止しているあいだは撮らない（F58）
                if self.cam.recordingPaused { continue }
                // 前の写真の仕上げが詰まっているときは、その回は飛ばす（stillDuringRecording も同じ上限で止める）
                if self.inFlight < Self.maxInFlight { self.stillDuringRecording() }
            }
        }
    }

    private func recordingFinished(_ original: RecordingResult) async {
        var result = original
        if lowSpaceStopped {
            lowSpaceStopped = false
            if case .recorded(let url, let note) = original {
                result = .recorded(url, note: [note, Self.lowSpaceStopNote].compactMap { $0 }.joined(separator: "\n"))
            }
        }
        // 保存（写真アプリ・外部ストレージ）が終わったら、裏で動き続ける仕事を終える（A3）
        let backgroundEnd = recordBackgroundEnd
        recordBackgroundEnd = nil
        defer { backgroundEnd?() }
        autoStillTask?.cancel()
        autoStillTask = nil
        spaceTask?.cancel()
        spaceTask = nil
        savingVideos += 1
        defer { savingVideos -= 1 }
        // 録り始めにまだ分からなかったときは、いまの場所を付ける
        let place = recordLocation ?? shotLocation
        recordLocation = nil
        // 一時停止のまま止めたときは、止めていたあいだを数えない（F58）
        let takeSeconds = recordStart.map { (recordPausedAt ?? Date()).timeIntervalSince($0) } ?? 0
        recordStart = nil
        recordPausedAt = nil
        recordBusy = false
        stoppingRecording = false
        screenDimmed = false
        if settings.haptic { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        if let ext = externalRecording {
            // 外部ストレージ（F29）：写真アプリには入れない。どこに保存したかを伝える
            externalRecording = nil
            defer { ext.stopAccessingSecurityScopedResource() }
            switch result {
            case .recorded(let url, let note):
                if let note { recordingAlert = note }
                show(notice: "\(external.name)に保存しました（\(url.lastPathComponent)）", seconds: 6)
            case .failure(let text):
                show(failure: text)
            }
            return
        }
        switch result {
        case .recorded(let url, let note):
            if let thumb = await Self.videoThumbnail(url) { thumbnail = thumb }
            // 「録画を保存しました」の知らせ（止めた理由など）は、保存できたあとでだけ出す。
            // 保存できなかったときは、止めた理由を保存の失敗の知らせの前に添える
            var saved = false
            var extra: [String] = []
            if proVideo && !dualRunning {
                // プロの通常のビデオ（F35）：ファイル名・保存先・プロキシ・スレート
                (saved, extra) = await finishProTake(url, seconds: takeSeconds, reason: note, location: place)
            } else {
                do {
                    try await library.saveVideo(url, location: place)
                    saved = true
                } catch {
                    saveFailed(error, reason: note)
                }
            }
            if saved {
                let lines = (note.map { [$0] } ?? []) + extra
                if !lines.isEmpty { recordingAlert = lines.joined(separator: "\n") }
            }
            updateLowSpace()
        case .failure(let text):
            show(failure: text)
        }
        // ProRes 用の領域（F60）を使った録画なら、写真アプリに入れ終えたので領域を戻す（使っていなければ何もしない）
        engine.replenishProVideoStorageIfUsed()
    }

    // MARK: - 撮影場所

    /// 写真・ビデオに付ける場所。設定がオンで許可があるときだけ。ロック中の拡張では付けない（許可を求められないため）
    var shotLocation: CLLocation? {
        guard settings.location, !host.locked else { return nil }
        return location.current
    }

    /// カメラが動いているあいだだけ場所を追う
    func syncLocation() {
        let want = settings.location && !host.locked && permission == .allowed && cam.running
        // 「1 度だけ許可」はアプリを使い終えると未決定に戻る。設定はオンのままなので、使い始めたときに許可を求め直す
        // （求めないと、オンの表示のまま場所が付かない）
        if want { location.requestIfNeeded() }
        location.setActive(want)
    }

    // MARK: - 数値の帯

    /// 帯を出すあいだだけ、0.5 秒ごとに露出を読み、2 秒ごとに残りを見積もる
    func setNumbers(_ on: Bool) {
        hudTask?.cancel()
        hudTask = nil
        // 電池の残り（F37）は帯を出しているあいだだけ見る
        UIDevice.current.isBatteryMonitoringEnabled = on
        guard on else {
            exposure = nil
            remainingText = nil
            batteryText = nil
            return
        }
        hudTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                if self.permission == .allowed && !self.dualRunning {
                    self.engine.readExposure { [weak self] r in self?.exposure = r }
                    // 音声のレベル（F28）：プロのビデオだけ
                    if self.proActive && self.settings.mode == .video {
                        self.engine.readAudioLevels { [weak self] l in self?.audioLevels = l }
                    } else if self.audioLevels != nil {
                        self.audioLevels = nil
                    }
                } else {
                    self.exposure = nil
                }
                if tick % 4 == 0 {
                    self.updateRemaining()
                    self.updateBattery()
                }
                tick += 1
                // プロのあいだは露出計（F22）を追えるように速く読む
                try? await Task.sleep(for: .milliseconds(self.proActive ? 250 : 500))
            }
        }
    }

    /// 残りの見積もり。写真は直近の 1 枚の大きさ（まだ撮っていなければ画素数からの目安）、
    /// ビデオは録画中の増え方（録る前は記録形式からの目安）で、空き容量を割る。どれも目安なので「約」を付ける
    private func updateRemaining() {
        guard let free = freeSpace(), free > 0 else { remainingText = nil; return }
        switch settings.mode {
        case .photo:
            let pixels = Double(cam.photoWidth) * Double(cam.photoHeight)
            // 目安：HEIF は 1 画素あたり約 0.15 バイト、ProRAW は約 1.6 バイト（実機の写真の大きさで置き換わる）
            // 記録形式を変えたあと（ProRAW・48MP など）は、前の形式の 1 枚の大きさを使わない
            let last = lastPhotoBytes.flatMap { $0.key == photoSizeKey ? Double($0.bytes) : nil }
            let per = last ?? (pixels > 0 ? pixels * (cam.raw ? 1.6 : 0.15) : 0)
            guard per > 0 else { remainingText = nil; return }
            let n = Int(Double(free) / per)
            remainingText = "残り 約 \(n.formatted()) 枚"
        case .video:
            guard let v = cam.video else { remainingText = nil; return }
            let rate: Double
            let w = cam.videoWidth > 0 ? Double(cam.videoWidth) : Double(v.resolution.width)
            let h = cam.videoHeight > 0 ? Double(cam.videoHeight) : Double(v.resolution.height)
            if cam.recording, let r = bytesPerSecond, r > 0 {
                rate = r
            } else if v.kind == .timelapse {
                // タイムラプス：1 コマ約 0.1 ビット/画素を、間隔ごとに 1 コマ
                rate = w * h * 0.1 / 8 / settings.timelapseInterval
            } else {
                // 目安：HEVC は 1 画素 1 コマあたり約 0.1 ビット、ProRes 422 HQ は約 3.2 ビット。プロは形式とビットレートから（F33）
                let bits: Double
                if let k = cam.pro.proResKind, recordedCodec == .prores {
                    bits = k.bitsPerPixel
                } else if let b = cam.pro.bitrate {
                    bits = b.bitsPerPixel
                } else {
                    bits = v.log ? 3.2 : 0.1
                }
                rate = w * h * v.rate * bits / 8
            }
            let minutes = Int(Double(free) / rate / 60)
            remainingText = minutes >= 60 ? "残り 約 \(minutes / 60) 時間 \(minutes % 60) 分" : "残り 約 \(minutes) 分"
        case .document:
            remainingText = nil
        }
    }

    /// 電池の残り（F37）。読めない（-1）ときは出さない
    private func updateBattery() {
        let level = UIDevice.current.batteryLevel
        batteryText = level >= 0 ? "バッテリー \(Int((level * 100).rounded()))%" : nil
    }

    /// 録画中、ファイルの増え方から録れる残りの時間を見積もり、少なければ注意を出す
    private func watchSpace() {
        spaceTask?.cancel()
        spaceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                let progress = self.dualRunning ? self.dual.progress : self.engine.recordingProgress
                progress { [weak self] size, seconds in
                    guard let self, seconds >= 3, size > 0 else { return }
                    self.bytesPerSecond = Double(size) / seconds
                    self.updateLowSpace()
                }
            }
        }
    }

    /// 空きの注意は時間では消さない。録画を止めても、空きが少ないあいだは出したまま（design-spec §2）
    private func updateLowSpace() {
        guard let rate = bytesPerSecond, rate > 0, let free = freeSpace() else { return }
        let minutes = Double(free) / rate / 60
        lowSpaceMinutes = minutes < Self.lowSpaceThresholdMinutes ? Int(minutes) : nil
        // 本体に録っていて空きが残りわずかになったら、書けなくなる前に止めて保存する（外部ストレージへの録画は本体の空きと関係ない。L3）
        if cam.recording, externalRecording == nil, free < Self.stopRecordingFreeBytes, !recordBusy {
            lowSpaceStopped = true
            recordPressed()
        }
    }

    /// 録画を止める本体の空き（L3）
    static let stopRecordingFreeBytes: Int64 = 300 * 1024 * 1024
    /// 空きが少ないので録画を止めた（保存したあとで知らせる。L3）
    @ObservationIgnored private var lowSpaceStopped = false
    static let lowSpaceStopNote = "空き容量が少なくなったので、録画を止めました。"

    /// 空き容量。問い合わせはメインスレッドを止めないように別のスレッドで、10 秒に 1 回まで（C5）。
    /// 返すのは直近に読めた値（まだ読めていなければ nil）。古ければ読み直しを始める
    private func freeSpace() -> Int64? {
        let now = Date()
        if !freeReading, freeReadAt.map({ now.timeIntervalSince($0) >= Self.freeSpaceInterval }) ?? true {
            freeReading = true
            freeReadAt = now
            Task.detached(priority: .utility) { [weak self] in
                let value = Self.freeBytes()
                await self?.storeFreeSpace(value)
            }
        }
        return freeCache
    }

    private func storeFreeSpace(_ value: Int64?) {
        freeCache = value
        freeReading = false
    }

    /// 空き容量を読み直す間隔（秒）
    static let freeSpaceInterval = 10.0

    /// 一時フォルダに残った、起動より前の録画（shizuka-*.mov）を「保存できなかったビデオ」へ移す。中身が空のものは消す。
    /// 移した数を返す（L12）
    nonisolated private static func rescueStaleRecordings(before launched: Date) -> Int {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        let keys: Set<URLResourceKey> = [.fileSizeKey, .creationDateKey]
        let files = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: Array(keys))) ?? []
        var moved = 0
        for url in files where url.lastPathComponent.hasPrefix("shizuka-") && url.pathExtension == "mov" {
            let info = try? url.resourceValues(forKeys: keys)
            if let made = info?.creationDate, made >= launched { continue }
            if (info?.fileSize ?? 0) == 0 {
                try? fm.removeItem(at: url)
                continue
            }
            if (try? VideoFiles.moveTo(url, folder: PhotoLibrary.rescueFolder, name: VideoFiles.defaultName(for: url))) != nil { moved += 1 }
        }
        return moved
    }

    nonisolated private static func freeBytes() -> Int64? {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
        return (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    nonisolated private static func videoThumbnail(_ url: URL) async -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 200, height: 200)
        guard let result = try? await gen.image(at: .zero) else { return nil }
        return UIImage(cgImage: result.image)
    }

    /// 録画中の静止画を撮れるか。無音の備え（F69）では、コマの出力をつながない録画（スロー・空間ビデオ）では撮れない
    /// （同時・写り・シネマティックは記録しているコマから作るので撮れる）
    var stillWhileRecordingAvailable: Bool {
        // スロー（240fps）の録画中は出さない（B13）
        if cam.video?.kind == .slow { return false }
        // 写り・LUT を当てないシネマティックは MovieFileOutput で録る（D1）。写真の出力もコマの出力もつながないので出さない
        if plainCinematicRecording { return false }
        // 記録しているコマから作る（写真の出力を使わない）
        if dualRunning || framePathRecording { return true }
        // 無音の備え（F69）：写真もコマの出力から作る
        if SilentFallback.framesOnly { return cam.frameStill }
        // 写真の出力で撮るのは、無音を確かめた録り方（MovieFileOutput の SDR・60fps まで・ProRes でない・通常のビデオ）のときだけ（S1）
        return photoOutputStillSafe
    }

    /// 録画中の静止画を、記録しているコマから作る録り方（写り・LUT を当てた AVAssetWriter の録画、シネマティック。S1）
    private var framePathRecording: Bool {
        cam.writerRecording || lookActive || (lutActive && !lutMonitorOnly) || cam.cinematic
    }

    /// 録画中に写真の出力で撮ってよい録り方か。Phase 0 で無音を確かめたのは MovieFileOutput の 4K30 SDR だけなので、
    /// HDR・Log（ProRes）・ProRes・100fps 以上・スロー・空間ビデオでは撮らない（S1）
    private var photoOutputStillSafe: Bool {
        guard let v = cam.video else { return false }
        return v.kind == .normal && !v.hdr && !v.log && v.fps <= 60 && cam.pro.codec != .prores
    }

    /// 写り・LUT を当てずにシネマティックで録っている（MovieFileOutput で録る。D1）
    private var plainCinematicRecording: Bool {
        cam.cinematic && !lookActive && !(lutActive && !lutMonitorOnly)
    }

    /// 録画中の静止画（録画の音は鳴らない。Phase 0 の T7）
    func stillDuringRecording() {
        guard cam.recording, inFlight < Self.maxInFlight, !cam.cinematicRefocus, stillWhileRecordingAvailable else { return }
        if dualRunning {
            // 合成した画面をそのまま撮る（F16 の決定）
            inFlight += 1
            signalCaptured()
            let style = currentStyle()
            dual.snapshot { [weak self] data in
                guard let self else { return }
                guard let data else {
                    self.inFlight -= 1
                    self.show(failure: "写真を撮れませんでした")
                    return
                }
                var photo = CapturedPhoto(data: data, isProxy: false)
                photo.finished = true
                Task { await self.finish(photo, style) }
            }
            return
        }
        if framePathRecording {
            // 写り・LUT を当てて録っているあいだは、記録しているコマを画面のまま撮る（docs/02 F19。写真の出力は使わない）
            // シネマティックビデオも同じ（背景のボケが付いたコマをそのまま撮る）
            inFlight += 1
            signalCaptured()
            let style = currentStyle()
            engine.snapshotRecording { [weak self] data in
                guard let self else { return }
                guard let data else {
                    self.inFlight -= 1
                    self.show(failure: "写真を撮れませんでした")
                    return
                }
                var photo = CapturedPhoto(data: data, isProxy: false)
                photo.finished = true
                Task { await self.finish(photo, style) }
            }
            return
        }
        takePhoto()
    }

    /// 失敗の知らせ（保存できなかった・撮れなかったなど。A7）。時間では消さず、次の知らせにも上書きされない琥珀の帯に出す。
    /// 利用者が閉じるか、次の失敗で入れ替わるまで残す
    func show(failure text: String) {
        failure = text
        announce(text)
    }

    func clearFailure() { failure = nil }

    func show(notice text: String, seconds: Double = 4) {
        notice = text
        announce(text)
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.notice = nil
            self?.offerLensHint()
        }
    }

    /// 画面の知らせは VoiceOver でも読む（チップは時間で消えるので、読み上げないと伝わらない）。
    /// マイクで録っているあいだは読み上げの声が録画に入るので、止めたあとにまとめて読む（A3）
    private func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        if recordingWithMic {
            if !pendingAnnouncements.contains(text) { pendingAnnouncements.append(text) }
        } else {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    /// マイクで音を録っている（タイムラプス・マイクなし・マイクの許可が無いときは音を録らない）
    private var recordingWithMic: Bool {
        cam.recording && currentMic != .silent && !micDenied && !timelapseOn
    }

    /// 録画を止めたあとに、録画中にためた知らせをまとめて読む（A3）
    private func flushAnnouncements() {
        guard !pendingAnnouncements.isEmpty else { return }
        let text = pendingAnnouncements.joined(separator: "。")
        pendingAnnouncements = []
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    // MARK: - ピント・明るさ（F4）

    /// プレビューの層を受け取る（エンジンにも渡す）
    func attach(previewLayer layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        engine.attach(previewLayer: layer)
    }

    /// 追従（F40）で追っている物の範囲が届いた（メタデータの出力の座標）。画面の座標の枠にして出し、
    /// 明るさを測る場所をその中心（カメラの座標）に寄せる
    /// 顔・体・犬猫の枠（F63）を出すか：設定（プロのときだけ／いつも）。前後同時・ロック中の拡張では出さない
    var subjectBoxesWanted: Bool {
        guard !wantsDual, !host.locked else { return false }
        switch settings.subjectBoxes {
        case .off: return false
        case .pro: return proActive
        case .always: return true
        }
    }

    /// 見つけた顔・体・犬猫を画面の座標に直す（F63）
    private func subjectsSeen(_ list: [DetectedSubject]) {
        guard cam.subjectBoxes, !dualRunning, let layer = previewLayer else {
            if !subjectBoxes.isEmpty { subjectBoxes = [] }
            return
        }
        subjectBoxes = list.enumerated().compactMap { i, s in
            let r = layer.layerRectConverted(fromMetadataOutputRect: s.bounds)
            guard r.width > 0, r.height > 0 else { return nil }
            return SubjectBox(id: i, rect: r, kind: s.kind, objectID: s.objectID)
        }
    }

    /// タップした所にある枠（重なっていれば小さいほう。顔は体の中にあるので顔を選ぶ）。少し外れても拾う
    private func subjectBox(at p: CGPoint) -> SubjectBox? {
        guard cam.subjectBoxes, !dualRunning else { return nil }
        return subjectBoxes.filter { $0.rect.insetBy(dx: -12, dy: -12).contains(p) }
            .min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
    }

    private func tracked(_ r: CGRect?) {
        guard let r, let layer = previewLayer, !dualRunning else {
            trackedRect = nil
            return
        }
        let rect = layer.layerRectConverted(fromMetadataOutputRect: r)
        guard rect.width > 0, rect.height > 0 else {
            trackedRect = nil
            return
        }
        // 画面の枠は 1 秒に 12 回までにする（届くたびにカメラ画面を描き直さない。C4）。明るさを合わせるのはエンジンの側で間引いている
        let now = CACurrentMediaTime()
        if trackedRect == nil || now - lastTrackedDraw >= 1.0 / 12 {
            trackedRect = rect
            lastTrackedDraw = now
        }
        if focusPoint != nil { focusPoint = nil }
        engine.exposeTracked(at: layer.captureDevicePointConverted(fromLayerPoint: CGPoint(x: rect.midX, y: rect.midY)))
    }

    func tap(at viewPoint: CGPoint, devicePoint: CGPoint) {
        guard !dualRunning else { return focusLens(at: viewPoint) }
        guard permission == .allowed, !collecting else { return }
        if cam.locked {
            // ロック中のタップは解除（F4）
            focusPoint = nil
            engine.unlock()
            return
        }
        // 顔・体・犬猫の枠（F63）をタップしたら、その物にピントと明るさを合わせる。
        // シネマティックは見つけた物の番号で追う（カメラが物を追い続ける）。ほかは枠の中心で合わせる（プロの追従（F40）がオンならその物を追う）
        if let box = subjectBox(at: viewPoint), let layer = previewLayer {
            let center = CGPoint(x: box.rect.midX, y: box.rect.midY)
            focusPoint = center
            focusStamp = Date()
            if cam.cinematic && box.objectID >= 0 {
                engine.focusCinematic(objectID: box.objectID)
            } else {
                engine.focus(at: layer.captureDevicePointConverted(fromLayerPoint: center), lock: false)
            }
            return
        }
        focusPoint = viewPoint
        focusStamp = Date()
        engine.focus(at: devicePoint, lock: false)
    }

    func longPress(at viewPoint: CGPoint, devicePoint: CGPoint) {
        // 同時撮影では固定（AE/AF ロック）はせず、タップと同じように合わせる
        guard !dualRunning else { return focusLens(at: viewPoint) }
        guard permission == .allowed, !collecting else { return }
        focusPoint = viewPoint
        focusStamp = Date()
        engine.focus(at: devicePoint, lock: true)
        if settings.haptic { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }

    /// 上になぞると明るく、下になぞると暗く。150pt で 1EV。
    func verticalDrag(_ dy: CGFloat, ended: Bool) {
        // 同時撮影のあいだは明るさの補正をしない（タップした所には合わせる。focusLens）
        guard !dualRunning else { return }
        guard permission == .allowed, !collecting else { return }
        // シャッター速度と ISO が両方手動のあいだは明るさが決まっているので、なぞっても変えない（露出計。F22）
        guard !meterMode else { return }
        if !dragging {
            dragging = true
            // 枠が出ていないと、変えた明るさの数字も見えない。真ん中に枠を出して数字を見せる（合わせる場所は変えない）
            if focusPoint == nil, let b = previewLayer?.bounds, b.width > 0 {
                focusPoint = CGPoint(x: b.midX, y: b.midY)
                focusStamp = Date()
            }
            dragStartBias = cam.exposureBias
        }
        let bias = dragStartBias - Float(dy / 150)
        engine.setExposureBias(bias)
        if ended { dragging = false }
    }

    // MARK: - 倍率（F5）

    func selectZoom(_ value: Double) {
        guard !collecting else { return }
        // プロ：倍率のボタンはレンズを選ぶもの。いまのレンズのボタンなら、そのレンズの 1 倍に戻す
        if cam.pro.lens != nil, let stop = cam.pro.lenses.first(where: { abs($0.zoom - value) < 0.05 }) {
            if stop.lens != cam.pro.lens {
                chooseProLens(stop)
            } else {
                engine.setZoom(display: stop.zoom, ramp: true)
            }
            return
        }
        // 48MP の 0.5 倍は別のカメラ（超広角）に付け替えるので、ほかの切り替えと同じ見せ方にする（F3）
        if zoomSwitchesCamera(to: value, byButton: true) {
            beginSwitch(flip: false)
        }
        engine.setZoom(display: value, ramp: true)
    }

    /// 48MP の写真（F3）で、この倍率にするとカメラを持ち替えるか（持ち替えのあいだ、ほかの切り替えと同じぼかしを出す）
    private func zoomSwitchesCamera(to value: Double, byButton: Bool) -> Bool {
        guard let now = cam.stage48, settings.mode == .photo, !cam.recording else { return false }
        return Zoom48.needsSwitch(from: now, to: value, byButton: byButton, ultra48: cam.ultraWideIn48)
    }

    // MARK: - 同時撮影のカメラごとのピントと拡大

    /// 画面のその場所に出ているカメラと、その画の中の場所（0〜1）、画の幅 ÷ 高さ。画の外なら nil
    private func lensTarget(at p: CGPoint) -> (lens: QuadCamera.Lens, point: CGPoint, aspect: CGFloat)? {
        guard permission == .allowed, cam.running, let size = previewLayer?.bounds.size, size.width > 0, size.height > 0 else { return nil }
        if quadRunning {
            for (lens, cell) in zip(cam.quadLenses, QuadCamera.cells(count: cam.quadLenses.count, size: size)) {
                let r = QuadCamera.fitted(cell)
                guard r.contains(p), r.width > 0, r.height > 0 else { continue }
                return (lens, CGPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height), r.width / r.height)
            }
            return nil
        }
        return (dualSwapped ? .front : .wide, CGPoint(x: p.x / size.width, y: p.y / size.height), size.width / size.height)
    }

    /// 触ったカメラだけ、その場所にピントと明るさを合わせる
    private func focusLens(at p: CGPoint) {
        guard let t = lensTarget(at: p) else { return }
        focusPoint = p
        let stamp = Date()
        focusStamp = stamp
        if quadRunning { quad.focus(t.lens, at: t.point, aspect: t.aspect) } else { dual.focus(t.lens, at: t.point, aspect: t.aspect) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.focusStamp == stamp, self.dualRunning else { return }
            self.focusPoint = nil
        }
    }

    /// そのカメラだけ拡大する（1 でそのカメラの元の画角）
    func zoomLens(_ lens: QuadCamera.Lens, to z: Double) {
        let refused: @MainActor () -> Void = { [weak self] in
            // つまんでいるあいだは何度も届くので、出ているあいだは出し直さない
            let text = "この機種の同時撮影では、\(lens.longName)をズームできません"
            guard let self, self.notice != text else { return }
            self.show(notice: text)
        }
        if quadRunning { quad.setZoom(lens, to: z, refused: refused) } else { dual.setZoom(lens, to: z, refused: refused) }
    }

    private func pinchLens(_ scale: CGFloat, at p: CGPoint, ended: Bool) {
        if lensPinch == nil, let t = lensTarget(at: p) { lensPinch = (t.lens, cam.lensZoom[t.lens] ?? 1) }
        guard let now = lensPinch else { return }
        if ended { lensPinch = nil }
        zoomLens(now.lens, to: min(max(now.base * Double(scale), 1), LensControl.maxZoom))
    }

    func pinch(_ scale: CGFloat, at point: CGPoint, ended: Bool) {
        guard !dualRunning else { return pinchLens(scale, at: point, ended: ended) }
        guard !collecting else {
            pinchBase = nil
            return
        }
        let base = pinchBase ?? cam.displayZoom
        pinchBase = ended ? nil : base
        let value = base * Double(scale)
        // 48MP で撮れる倍率の外へ出る・戻るときは、カメラを持ち替える（F3）。画面の状態が届くまでのあいだ、何度も始めない
        if !switching, zoomSwitchesCamera(to: value, byButton: false) {
            beginSwitch(flip: false)
        }
        engine.setZoom(display: value, ramp: false)
    }

    /// ボタンで選ばれている倍率（ピンチで間の値のときは一番近い下のボタン）
    var activePreset: Double {
        let z = (cam.displayZoom * 10).rounded() / 10
        return cam.zoomPresets.last { $0 <= z + 0.05 } ?? cam.zoomPresets.first ?? 1
    }

    // MARK: - 設定を最初に戻す（F37）

    /// 設定を既定に戻して、カメラに当て直す。録画中はしない（設定の画面でもボタンを押せなくしている）。
    /// 残すもの（プリセット・スレート・通しのタイムコード・初回案内、LUT のファイル、ロック中に撮った分）は AppSettings.resetToDefaults の説明
    func resetSettings() {
        guard !cam.recording else { return }
        cancelCountdown()
        if burstTask != nil { burstEnd() }
        focusPoint = nil
        // ライトは消してから（設定だけ「オフ」にすると、点いたままになる）
        if cam.torchOn { engine.setTorch(false) }
        let oldMic = settings.mic
        settings.resetToDefaults()
        // マイクを選んでいたときは、内蔵（自動）に戻す
        if oldMic != settings.mic, let msg = MicRouter.apply(.auto, mix: settings.mixAudio) { show(notice: msg) }
        dualSwapped = false
        // 同時を入れる前の撮り方も、いっしょに忘れる（あとで同時をやめたときに、戻す前の設定が出てこないように）
        beforeDual = nil
        applyConfig(zoom: settings.zoom)
    }

    // MARK: - トグル（F6）

    func toggleTorch() {
        let on = !cam.torchOn
        // 点けられなかったとき（熱いときなど）に「オン」を覚えると、次に開いたときにいきなり点くので、結果を覚える
        engine.setTorch(on) { [weak self] actual in
            self?.settings.torch = actual
            if on && !actual { self?.show(notice: "いまはライトを点けられません") }
        }
    }

    func switchCamera() {
        // 夜（F41）でコマを集めているあいだは替えない（別のカメラのコマが混ざる）
        // ポートレート・シネマティックで反対側のカメラが使えないときは替えない（ボタンも出さない。D3）
        // 同時撮影が止まるのを待っているあいだも替えない（同じカメラを 2 つのセッションで触らない）
        guard !cam.recording, !recordBusy, !dualRunning, !swappingCameras, !swapWaiting, nightProgress == nil, panoramaStatus == nil, cam.flipAvailable else { return }
        cancelCountdown()
        focusPoint = nil
        settings.torch = false
        // 利用者が選んだ前後を覚える。ポートレート・シネマティックでは apply(_:) が前後を書き換えないので、ここで書く。
        // まだ組んでいる途中なら、頼んである側の反対にする（すばやく 2 回押したら元に戻る）
        let building = asked.flatMap { (cam.built?.number ?? 0) < $0.number ? $0.config.front : nil }
        settings.front = !(building ?? cam.front)
        if settings.mode == .photo, settings.panorama {
            show(notice: settings.front ? "パノラマは背面カメラだけで撮れます。前面カメラでは通常の写真になります" : "パノラマに戻りました")
        }
        beginSwitch(flip: true)
        let c = config
        engine.switchCamera(to: c, number: ask(c))
    }

    // MARK: - 切り替えの見せ方

    /// カメラを組み直しているあいだ、プレビューに直前の画をぼかして出す（いきなり止まって飛ぶように見せない）
    private(set) var switching = false
    /// 前後の切り替え（裏返す動きを付ける）
    private(set) var switchFlip = false
    /// 同時撮影に入る・出る・組を替えるところ（セッションを入れ替えている）。カメラが止まっているので、画が出るまでシャッターを受けない
    private(set) var swappingCameras = false
    @ObservationIgnored private var switchFrom: Int?
    @ObservationIgnored private var switchTimeout: Task<Void, Never>?
    @ObservationIgnored private var switchCount = 0

    /// swap：セッションごと入れ替えるとき。1 つのカメラの組み直しより長くかかる
    private func beginSwitch(flip: Bool, swap: Bool = false) {
        guard permission == .allowed, cam.running else { return }
        switchFlip = flip
        switching = true
        // 入れ替えの途中に設定を変えたときも、画が出るまで入れ替えの扱いのまま（シャッターを受けない）
        let swap = swap || swappingCameras
        swappingCameras = swap
        switchFrom = cam.configGeneration
        switchCount += 1
        switchTimeout?.cancel()
        // 組み直しに失敗して合図が来なくても、ぼかしたままにしない。
        // 撮った直後は、カメラが写真を受け取り終わるまで組み直しを待つので（CaptureEngine.waitForShots）、その分も待つ
        let limit = (swap ? 5 : 1.5) + (inFlight > 0 ? CaptureEngine.shotWait : 0)
        switchTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(limit))
            guard !Task.isCancelled, let self else { return }
            self.endSwitch()
            // ふつうのカメラが動かないままなら、止まった同時撮影の画を見せ続けない
            if !self.dualRunning { self.dualShown = [] }
        }
    }

    private func endSwitch() {
        switchFrom = nil
        switchTimeout?.cancel()
        switchTimeout = nil
        switching = false
        swappingCameras = false
        // 小窓とカメラごとを入れ替えたときは、下に残していた前の画を外す
        if dualShown.count > 1 { dualShown.removeFirst(dualShown.count - 1) }
    }

    /// 同時撮影：動き出しただけではまだ画が無いので、合成した最初の 1 コマが画面に出てからぼかしを外す
    private func endSwitch(whenDrawnBy presenter: FramePresenter) {
        guard switching, swappingCameras else { return }
        let count = switchCount
        presenter.whenDrawn { [weak self] in
            Task { @MainActor in
                guard let self, self.switchCount == count else { return }
                self.endSwitch()
            }
        }
    }

    func openSystemSettings() {
        host.openSystemSettings()
    }
}

/// 写真の出力の準備の知らせを受ける（F57）。delegate は weak なので CameraModel が持つ
/// https://developer.apple.com/documentation/avfoundation/avcapturephotooutputreadinesscoordinatordelegate/readinesscoordinator(_:capturereadinessdidchange:)
private final class ReadinessWatcher: NSObject, AVCapturePhotoOutputReadinessCoordinatorDelegate {
    private let onChange: @MainActor (AVCapturePhotoOutput.CaptureReadiness) -> Void

    init(onChange: @escaping @MainActor (AVCapturePhotoOutput.CaptureReadiness) -> Void) {
        self.onChange = onChange
    }

    /// いつもメインキューで呼ばれる（Apple の説明）
    func readinessCoordinator(_ coordinator: AVCapturePhotoOutputReadinessCoordinator,
                              captureReadinessDidChange captureReadiness: AVCapturePhotoOutput.CaptureReadiness) {
        MainActor.assumeIsolated { onChange(captureReadiness) }
    }
}

/// 画面に出す顔・体・犬猫の枠（F63）
struct SubjectBox: Identifiable, Equatable {
    let id: Int
    /// 画面の座標
    let rect: CGRect
    let kind: DetectedSubject.Kind
    /// 見つけた物の番号（シネマティックでピントを合わせる。無ければ −1）
    let objectID: Int
}

// MARK: - App Store のスクリーンショット用の場面（シミュレータだけ。StoreDemo）

extension CameraModel {
    /// カメラを動かさずに、決めた状態を画面に出す。値は Pro の機種の背面カメラで通常に出るもの。モードは ShizukaCameraApp.init で決めてある
    func applyStoreDemo(_ scene: Int) {
        permission = .allowed
        var s = CameraState()
        s.running = true
        s.zoomPresets = [0.5, 1, 2, 4]
        s.minDisplayZoom = 0.5
        s.maxDisplayZoom = 40
        s.torchAvailable = true
        s.photoOptions = [.mp24, .mp48]
        s.photoResolution = .mp24
        s.photoWidth = 5712
        s.photoHeight = 4284
        switch scene {
        case 2:
            let v = VideoSpec(resolution: .uhd, fps: 30, hdr: false)
            s.mode = .video
            s.videoOptions = [v]
            s.video = v
            s.videoWidth = 3840
            s.videoHeight = 2160
            s.audio = true
            s.recording = true
            recordStart = Date().addingTimeInterval(-12)
        case 4:
            s.mode = .document
            doc.storeDemo(quad: DocQuad(topLeft: CGPoint(x: 0.17, y: 0.83), topRight: CGPoint(x: 0.84, y: 0.86),
                                        bottomRight: CGPoint(x: 0.88, y: 0.17), bottomLeft: CGPoint(x: 0.12, y: 0.14)))
        case 5:
            readCode = ReadCode(kind: .qr, text: "https://example.com/menu")
        case 9:
            // 画面の見た目を確かめる場面（CI の ui-review）。選んである設定に合わせた、Pro の機種の状態
            proRAWDevice = true
            s.mode = settings.mode
            s.front = settings.front
            if settings.front { s.zoomPresets = [1] }
            s.torchAvailable = !settings.front && !wantsDual
            s.rawAvailable = true
            s.raw = config.raw
            s.slowAvailable = true
            s.spatialAvailable = true
            s.cinematicAvailable = true
            s.portraitAvailable = true
            s.allLensesAvailable = true
            s.portrait = portraitOn
            s.depth = portraitOn
            s.locked = StoreDemo.review("-reviewLocked") != nil
            // 上の行に入りきるかを確かめられるように、撮り方ごとの大きさと名前も実機と同じ長さの文字になる値にする
            if wantsDual || config.standardPhoto || config.raw {
                s.photoResolution = nil
                s.photoWidth = 4032
                s.photoHeight = 3024
            }
            if !panoramaOn {
                s.nightWidth = 4032
                s.nightHeight = 3024
            }
            s.dual = wantsDual
            s.allLenses = allLensesWanted
            s.allLensesCount = allLensesWanted ? 3 : 0
            if StoreDemo.review("-reviewQuad") != nil {
                s.quad = true
                s.quadLenses = [.ultraWide, .wide, .tele]
            }
            if settings.mode == .video {
                let v = wantsDual ? VideoSpec(resolution: .hd, fps: 30, hdr: false)
                    : settings.videoKind == .slow ? VideoSpec(resolution: .hd, fps: 240, hdr: false, kind: .slow)
                    : VideoSpec(resolution: .uhd, fps: 30, hdr: false, kind: settings.videoKind)
                s.videoOptions = [v]
                s.video = v
                s.videoWidth = v.resolution.width
                s.videoHeight = v.resolution.height
                s.audio = true
            }
            captureAngle = StoreDemo.review("-reviewAngle").flatMap(Double.init) ?? 90
            if let text = StoreDemo.review("-reviewFailure") { failure = text }
            if StoreDemo.review("-reviewCode") != nil { readCode = ReadCode(kind: .qr, text: "https://example.com/menu") }
        default:
            break
        }
        thumbnail = StoreDemo.image
        if s.dual {
            // 実機と同じように、同時撮影の前の状態から機種の値（ポートレートを使えるかなど）を引き継がせる
            var before = s
            before.dual = false
            replaceCam(before)
        }
        replaceCam(s)
    }
}
