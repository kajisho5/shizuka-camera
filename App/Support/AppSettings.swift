import Foundation
import Observation

/// 保持する設定と前回の状態（docs/01 §7、F6）。UserDefaults に保存し、次回起動で戻す。
@Observable
final class AppSettings {
    private enum Key {
        static let onboarded = "settings.onboarded"
        static let grid = "settings.grid"
        static let level = "settings.level"
        static let haptic = "settings.haptic"
        static let dim = "settings.dim"
        static let timer = "camera.timer"
        static let torch = "camera.torch"
        static let front = "camera.front"
        static let zoom = "camera.zoom"
        static let mode = "camera.mode"
        static let photoResolution = "camera.photoResolution"
        static let videoResolution = "camera.videoResolution"
        static let videoFps = "camera.videoFps"
        static let videoHDR = "camera.videoHDR"
        /// いままでの「SNS の目安を表示」（F18）。F32 で枠（guideFrame）に引き継いだ。読むのは引き継ぎのときだけ
        static let safeZone = "settings.safeZone"
        static let guideLine = "settings.guideLine"
        static let guideFrame = "settings.guideFrame"
        static let triangleTurn = "settings.triangleTurn"
        static let spiralTurn = "settings.spiralTurn"
        static let docAuto = "camera.docAuto"
        static let aspect = "camera.aspect"
        static let raw = "camera.raw"
        static let burst = "camera.burst"
        static let night = "camera.night"
        static let videoLog = "camera.videoLog"
        static let videoKind = "camera.videoKind"
        static let mic = "camera.mic"
        static let mixAudio = "camera.mixAudio"
        static let windNoise = "camera.windNoise"
        static let lut = "camera.lut"
        static let lutStrengths = "camera.lutStrengths"
        static let dual = "camera.dual"
        static let dualCorner = "camera.dualCorner"
        static let dualPhoto = "camera.dualPhoto"
        static let dualQuad = "camera.dualQuad"
        static let dualLenses = "camera.dualLenses"
        static let lookBody = "camera.lookBody"
        static let lookLens = "camera.lookLens"
        static let lookStrengths = "camera.lookStrengths"
        static let lookSide = "camera.lookSide"
        static let eraDate = "camera.eraDate"
        static let portrait = "camera.portrait"
        static let portrait48 = "camera.portrait48"
        static let cinematic4K = "camera.cinematic4K"
        static let numbers = "settings.numbers"
        static let location = "settings.location"
        static let pro = "camera.pro"
        /// プロに入る前の構図の線と枠（おまかせの値）。プロを出るときに戻す
        static let autoGuide = "camera.pro.autoGuide"
        static let proLens = "camera.proLens"
        static let proPhoto48 = "camera.proPhoto48"
        static let peaking = "pro.peaking"
        static let zebra = "pro.zebra"
        /// ヒストグラムとウェーブフォーム（別々に切り替える）
        static let histogram = "pro.histogram"
        static let waveform = "pro.waveform"
        /// 以前の「明るさの分布」1 つと「ビデオの明るさの表示」の選択。読み替えてから消す（migrateMeters）
        static let legacyMeter = "pro.meter"
        static let legacyVideoMeter = "pro.videoMeter"
        static let peakingColor = "pro.peakingColor"
        static let zebraLevel = "pro.zebraLevel"
        static let lutLogMode = "pro.lutLogMode"
        static let proBayer = "pro.bayer"
        static let bracket = "pro.bracket"
        static let recordExternal = "pro.recordExternal"
        static let controlAssignment = "pro.controlAssignment"
        static let videoNTSC = "camera.videoNTSC"
        static let videoCodec = "pro.videoCodec"
        static let proResKind = "pro.proResKind"
        static let bitrate = "pro.bitrate"
        static let stabilization = "pro.stabilization"
        static let flicker = "pro.flicker"
        static let timelapseInterval = "camera.timelapseInterval"
        static let timelapseLength = "camera.timelapseLength"
        /// タイムラプスの解像度（ふつうのビデオの解像度とは別に覚える。T10）
        static let timelapseResolution = "camera.timelapseResolution"
        static let falseColor = "pro.falseColor"
        static let falseColorLegend = "pro.falseColorLegend"
        /// 以前の「ヒストグラムを RGB で出す」。いまは常に RGB と明るさ（LP と同じ）なので読まない
        static let legacyMeterRGB = "pro.meterRGB"
        static let guideColor = "settings.guideColor"
        static let guideOpacity = "settings.guideOpacity"
        static let safeArea = "settings.safeArea"
        static let rackPositions = "pro.rackPositions"
        static let rackDuration = "pro.rackDuration"
        static let audioFormat = "pro.audioFormat"
        static let audioChannels = "pro.audioChannels"
        static let audioRate = "pro.audioRate"
        static let audioMeter = "pro.audioMeter"
        static let audioReference = "pro.audioReference"
        static let timecode = "pro.timecode"
        static let timecodeRun = "pro.timecodeRun"
        static let fileNaming = "pro.fileNaming"
        static let videoDestination = "pro.videoDestination"
        static let proxy = "pro.proxy"
        static let slateInFile = "pro.slateInFile"
        static let slate = "pro.slate"
        static let desqueeze = "pro.desqueeze"
        static let assignButtons = "pro.assignButtons"
        static let presets = "pro.presets"
        static let presetSelected = "pro.presetSelected"
        static let lockWBOnRecord = "settings.lockWBOnRecord"
        static let autoStill = "settings.autoStill"
        static let dropAction = "settings.dropAction"
        static let mirrorFront = "settings.mirrorFront"
        static let distortionCorrection = "settings.distortionCorrection"
        static let smudgeNotice = "settings.smudgeNotice"
        static let proTracking = "pro.tracking"
        static let longExposure = "camera.longExposure"
        static let longExposureSeconds = "camera.longExposureSeconds"
        static let bestShot = "camera.bestShot"
        static let panorama = "camera.panorama"
        static let compositionCoach = "settings.compositionCoach"
        static let allLenses = "camera.allLenses"
        static let contentAwareDistortion = "settings.contentAwareDistortion"
        static let lowLightVideoNR = "settings.lowLightVideoNR"
        static let autoVideoFrameRate = "settings.autoVideoFrameRate"
        static let cinematicRefocus = "camera.cinematicRefocus"
        static let micChannels = "settings.micChannels"
        static let audioZoom = "settings.audioZoom"
        static let subjectBoxes = "settings.subjectBoxes"
        static let lensSwitchOnlyOnZoom = "settings.lensSwitchOnlyOnZoom"
        static let handTimer = "settings.handTimer"
        static let volumeUp = "settings.volumeUp"

        /// 「設定を最初に戻す」でも消さない値（利用者が作ったもの・続きの番号・初回案内を見たこと）
        static let kept: Set<String> = [onboarded, presets, presetSelected, slate, timecodeRun]
        /// AppSettings が UserDefaults に書くすべての値（autoGuide・safeZone も含む）
        static let all: [String] = [
            onboarded, grid, level, haptic, dim, timer, torch, front, zoom, mode, photoResolution,
            videoResolution, videoFps, videoHDR, safeZone, guideLine, guideFrame, triangleTurn, spiralTurn,
            docAuto, aspect, raw, burst, night, videoLog, videoKind, mic, mixAudio, windNoise, lut, lutStrengths, dual, dualCorner, dualPhoto, dualQuad, dualLenses,
            lookBody, lookLens, lookStrengths, lookSide, eraDate, portrait, portrait48, cinematic4K,
            numbers, location, pro, autoGuide, proLens, proPhoto48, peaking, zebra, histogram, waveform,
            legacyMeter, legacyVideoMeter, peakingColor, zebraLevel, lutLogMode, proBayer, bracket, recordExternal,
            controlAssignment, videoNTSC, videoCodec, proResKind, bitrate, stabilization, flicker,
            timelapseInterval, timelapseLength, timelapseResolution, falseColor, falseColorLegend, legacyMeterRGB, guideColor,
            guideOpacity, safeArea, rackPositions, rackDuration, audioFormat, audioChannels, audioRate,
            audioMeter, audioReference, timecode, timecodeRun, fileNaming, videoDestination, proxy,
            slateInFile, slate, desqueeze, assignButtons, presets, presetSelected,
            lockWBOnRecord, autoStill, dropAction, mirrorFront, distortionCorrection, smudgeNotice, proTracking,
            longExposure, longExposureSeconds, bestShot, panorama, compositionCoach, allLenses,
            contentAwareDistortion,
            lowLightVideoNR,
            autoVideoFrameRate,
            cinematicRefocus,
            micChannels,
            audioZoom,
            subjectBoxes,
            lensSwitchOnlyOnZoom,
            handTimer,
            volumeUp,
        ]
    }

    private let defaults: UserDefaults

    // 倍率・強さのスライダーは動かすたびに変わるので、UserDefaults にはまとめて書く（変わったときだけ・止めて 0.4 秒後。C7）
    @ObservationIgnored private var pendingWrites: [String: Any] = [:]
    @ObservationIgnored private var writeGeneration = 0

    private func deferWrite(_ value: Any, forKey key: String) {
        pendingWrites[key] = value
        writeGeneration &+= 1
        let g = writeGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.writeGeneration == g else { return }
            self.flushWrites()
        }
    }

    /// まだ書いていない値を書く（アプリが裏へ回るときにも呼ぶ）
    func flushWrites() {
        for (key, value) in pendingWrites { defaults.set(value, forKey: key) }
        pendingWrites = [:]
    }

    /// 初回案内（S-08）を見て「続ける」を押したか
    var onboarded: Bool { didSet { defaults.set(onboarded, forKey: Key.onboarded) } }
    /// 構図の線を表示する（F32 の「線を表示」。いままでの「グリッド」と同じ値）。既定はオン
    var grid: Bool { didSet { defaults.set(grid, forKey: Key.grid) } }
    /// 構図の線の種類（F32）。既定は三分割
    var guideLine: GuideLine { didSet { defaults.set(guideLine.rawValue, forKey: Key.guideLine) } }
    /// 枠（F32。SNS の目安を含む）。既定は「なし」
    var guideFrame: GuideFrame { didSet { defaults.set(guideFrame.rawValue, forKey: Key.guideFrame) } }
    /// 三角（0〜1）・らせん（0〜3）の向き。線ごとに覚える
    var triangleTurn: Int { didSet { defaults.set(triangleTurn, forKey: Key.triangleTurn) } }
    var spiralTurn: Int { didSet { defaults.set(spiralTurn, forKey: Key.spiralTurn) } }
    var level: Bool { didSet { defaults.set(level, forKey: Key.level) } }
    /// 数値の帯（ISO・シャッター・ホワイト・露出補正、残り・水平）を出す。既定はオフ（DESIGN.md の案 B）
    var numbers: Bool { didSet { defaults.set(numbers, forKey: Key.numbers) } }
    /// 撮影場所を記録する。既定はオフ（design-spec の S-07。許可はオンにしたときに求める）
    var location: Bool { didSet { defaults.set(location, forKey: Key.location) } }
    /// 撮れたときの合図：振動
    var haptic: Bool { didSet { defaults.set(haptic, forKey: Key.haptic) } }
    /// 撮れたときの合図：画面を一瞬暗くする
    var dim: Bool { didSet { defaults.set(dim, forKey: Key.dim) } }
    /// セルフタイマーの秒数（0＝オフ、3、10）
    var timer: Int { didSet { defaults.set(timer, forKey: Key.timer) } }
    var torch: Bool { didSet { defaults.set(torch, forKey: Key.torch) } }
    var front: Bool { didSet { defaults.set(front, forKey: Key.front) } }
    /// 画面に出す倍率（0.5、1、2 など）
    var zoom: Double { didSet { if zoom != oldValue { deferWrite(zoom, forKey: Key.zoom) } } }
    /// 前回のモード（写真／ビデオ）
    var mode: CaptureMode { didSet { defaults.set(mode.rawValue, forKey: Key.mode) } }
    /// 写真の解像度（F3）。既定は 48MP（design-spec の S-07。Phase 0 で無音を確かめた寸法）
    var photoResolution: PhotoResolution { didSet { defaults.set(photoResolution.rawValue, forKey: Key.photoResolution) } }
    /// SNS の隠れやすい場所の目安をビデオのプレビューに重ねる（F18）。F32 から枠の並びの中で選ぶ
    var safeZone: SafeZone { guideFrame.safeZone }

    /// いまの線の向き（三角・らせん以外は 0）
    var guideTurn: Int {
        get {
            switch guideLine {
            case .triangle: return triangleTurn
            case .spiral: return spiralTurn
            default: return 0
            }
        }
        set {
            switch guideLine {
            case .triangle: triangleTurn = newValue & 1
            case .spiral: spiralTurn = newValue & 3
            default: break
            }
        }
    }
    /// 書類を自動で撮るか（F7）。既定はオン
    var docAuto: Bool { didSet { defaults.set(docAuto, forKey: Key.docAuto) } }
    /// 写真の縦横比（F14）。既定は 4:3
    var aspect: AspectRatio { didSet { defaults.set(aspect.rawValue, forKey: Key.aspect) } }
    /// Apple ProRAW で撮る（F13）。既定はオフ
    var raw: Bool { didSet { defaults.set(raw, forKey: Key.raw) } }
    /// シャッターを押し続けると連写する（F13）。既定はオフ（押し続けても 1 枚）
    var burst: Bool { didSet { defaults.set(burst, forKey: Key.burst) } }
    /// 夜（重ね撮り。F41）：シャッターで、コマを何枚か重ねて 1 枚にする。既定はオフ
    var night: Bool { didSet { defaults.set(night, forKey: Key.night) } }
    /// 長時間露光（F43）：シャッターで、決めた秒数のコマを平均して 1 枚にする。写真の撮り方の 1 つ。既定はオフ
    var longExposure: Bool { didSet { defaults.set(longExposure, forKey: Key.longExposure) } }
    /// 長時間露光の秒数。既定は 2 秒
    var longExposureSeconds: Int { didSet { defaults.set(longExposureSeconds, forKey: Key.longExposureSeconds) } }
    static let longExposureChoices = [1, 2, 4]
    /// ベストショット（F44）：押した前後のコマから、ぶれと顔の写りでいちばん良い 1 枚を選ぶ。写真の撮り方の 1 つ。既定はオフ
    var bestShot: Bool { didSet { defaults.set(bestShot, forKey: Key.bestShot) } }
    /// パノラマ（F45）：写真のモードの中の種類（モードの列の「パノラマ」。ポートレートと同じ扱い）。既定はオフ
    var panorama: Bool { didSet { defaults.set(panorama, forKey: Key.panorama) } }
    /// 構図のアドバイス（F47。構図の線と枠の画面で切り替える）：写真のプレビューに短い助言を 1 つ出す。既定はオフ
    var compositionCoach: Bool { didSet { defaults.set(compositionCoach, forKey: Key.compositionCoach) } }
    /// 後ろのレンズ全部で同時（F55）：写真の撮り方の 1 つ。1 回押すと、まとめたカメラのレンズごとに 1 枚ずつ保存する。既定はオフ。
    /// ロック中の拡張には渡さない（1 回に何枚も仕上げるので、拡張のメモリでは重い。夜と同じ判断）
    var allLenses: Bool { didSet { defaults.set(allLenses, forKey: Key.allLenses) } }
    /// ビデオの記録形式（F2）。既定は 4K・60fps・HDR（モックの S-02。機種が録れなければ近いもの）
    var video: VideoSpec {
        didSet {
            defaults.set(video.resolution.rawValue, forKey: Key.videoResolution)
            defaults.set(video.fps, forKey: Key.videoFps)
            defaults.set(video.hdr, forKey: Key.videoHDR)
            defaults.set(video.log, forKey: Key.videoLog)
            defaults.set(video.ntsc, forKey: Key.videoNTSC)
        }
    }
    // F33（プロのビデオ）
    /// 形式（HEVC・H.264・ProRes）。既定は HEVC
    var videoCodec: VideoCodecChoice { didSet { defaults.set(videoCodec.rawValue, forKey: Key.videoCodec) } }
    /// ProRes の種類。既定は 422 HQ
    var proResKind: ProResKind { didSet { defaults.set(proResKind.rawValue, forKey: Key.proResKind) } }
    /// HEVC・H.264 のビットレート。既定は高
    var bitrate: BitrateLevel { didSet { defaults.set(bitrate.rawValue, forKey: Key.bitrate) } }
    /// 手ぶれ補正の強さ。既定は標準
    var stabilization: StabilizationChoice { didSet { defaults.set(stabilization.rawValue, forKey: Key.stabilization) } }
    /// ちらつき防止。既定はオフ
    var flicker: FlickerChoice { didSet { defaults.set(flicker.rawValue, forKey: Key.flicker) } }
    /// タイムラプスの間隔（秒）と長さ（秒。0 は止めるまで）。既定は 2 秒ごと・止めるまで
    var timelapseInterval: Double { didSet { defaults.set(timelapseInterval, forKey: Key.timelapseInterval) } }
    var timelapseLength: Double { didSet { defaults.set(timelapseLength, forKey: Key.timelapseLength) } }
    /// タイムラプスの解像度（4K か 1080p。T10）
    var timelapseResolution: VideoResolution { didSet { defaults.set(timelapseResolution.rawValue, forKey: Key.timelapseResolution) } }
    // F34（確認の道具）
    /// 偽色（確認の表示の 1 つ）と、その凡例を出すか（既定は出す）
    var falseColor: Bool { didSet { defaults.set(falseColor, forKey: Key.falseColor) } }
    var falseColorLegend: Bool { didSet { defaults.set(falseColorLegend, forKey: Key.falseColorLegend) } }
    /// 構図の線の色と濃さ（%）
    var guideColor: GuideColor { didSet { defaults.set(guideColor.rawValue, forKey: Key.guideColor) } }
    var guideOpacity: Int { didSet { defaults.set(guideOpacity, forKey: Key.guideOpacity) } }
    /// セーフエリアの大きさ（%。5〜100、5 ずつ）
    var safeArea: Int { didSet { defaults.set(safeArea, forKey: Key.safeArea) } }
    /// ピント送りの位置 1〜3（0〜1。nil はまだ覚えていない）と、移す時間（秒）
    var rackPositions: [Float?] { didSet { defaults.set(rackPositions.map { Double($0 ?? -1) }, forKey: Key.rackPositions) } }
    var rackDuration: Double { didSet { defaults.set(rackDuration, forKey: Key.rackDuration) } }
    // F35（音と記録の情報）
    /// 音の形式・チャンネル・サンプルレート
    var audioFormat: AudioFormatChoice { didSet { defaults.set(audioFormat.rawValue, forKey: Key.audioFormat) } }
    var audioChannels: AudioChannelsChoice { didSet { defaults.set(audioChannels.rawValue, forKey: Key.audioChannels) } }
    var audioRate: Double { didSet { defaults.set(audioRate, forKey: Key.audioRate) } }
    /// 音のメーター（VU・PPM）と基準（dBFS。−18 か −20）
    var audioMeter: AudioMeterKind { didSet { defaults.set(audioMeter.rawValue, forKey: Key.audioMeter) } }
    var audioReference: Int { didSet { defaults.set(audioReference, forKey: Key.audioReference) } }
    /// タイムコード（通し・時刻）と、通しで録り終えた長さ（秒）
    var timecode: TimecodeMode { didSet { defaults.set(timecode.rawValue, forKey: Key.timecode) } }
    var timecodeRun: Double { didSet { defaults.set(timecodeRun, forKey: Key.timecodeRun) } }
    /// ファイル名の付け方・保存先・プロキシを作る・スレートを記録に入れる
    var fileNaming: FileNaming { didSet { defaults.set(fileNaming.rawValue, forKey: Key.fileNaming) } }
    var videoDestination: VideoDestination { didSet { defaults.set(videoDestination.rawValue, forKey: Key.videoDestination) } }
    var proxy: Bool { didSet { defaults.set(proxy, forKey: Key.proxy) } }
    var slateInFile: Bool { didSet { defaults.set(slateInFile, forKey: Key.slateInFile) } }
    /// 次に録るテイクのスレート
    var slate: Slate { didSet { defaults.set(try? JSONEncoder().encode(slate), forKey: Key.slate) } }
    // F36（特殊なもの）
    /// レンズの伸ばし（0 はなし）
    var desqueeze: Double { didSet { defaults.set(desqueeze, forKey: Key.desqueeze) } }
    /// 割り当てるボタン 1〜3
    var assignButtons: [AssignAction] { didSet { defaults.set(assignButtons.map(\.rawValue), forKey: Key.assignButtons) } }
    /// プリセットの一覧と、最後に選んだもの
    var presets: [ProPreset] { didSet { savePresets() } }
    var presetSelected: UUID? { didSet { defaults.set(presetSelected?.uuidString, forKey: Key.presetSelected) } }

    /// プリセットを書けなかった（プリセットの画面が知らせて false に戻す）
    var presetSaveFailed = false

    private func savePresets() {
        do {
            defaults.set(try JSONEncoder().encode(presets), forKey: Key.presets)
        } catch {
            // 書けなかったときは前の一覧が残る（ここで落とさない）。理由は記録に残し、画面で知らせる
            AppLog.error("プリセットを保存する", error)
            presetSaveFailed = true
        }
    }

    /// 音の記録の設定（CaptureConfig に渡す）
    var audioRecord: AudioRecordSettings {
        AudioRecordSettings(format: audioFormat, channels: audioChannels.rawValue, sampleRate: audioRate)
    }
    /// ビデオの種類（ふつう・スロー・空間ビデオ。F13）。モードの列で選ぶ
    var videoKind: VideoKind { didSet { defaults.set(videoKind.rawValue, forKey: Key.videoKind) } }
    /// 録音に使うマイク（F17）。MicChoice.id。既定は内蔵（自動）
    var mic: String { didSet { defaults.set(mic, forKey: Key.mic) } }
    /// 音楽を止めずに録画（F50）。オンのとき、録画中もほかのアプリの音（音楽など）を止めない。既定はオフ（いままでどおり止める）
    var mixAudio: Bool { didSet { defaults.set(mixAudio, forKey: Key.mixAudio) } }
    /// 風の音を減らす（F52）。内蔵マイクで、対応する機種だけ効く。既定はオン（風の音はほとんどの場面で要らないため。音だけに効き、オフにもできる）
    var windNoise: Bool { didSet { defaults.set(windNoise, forKey: Key.windNoise) } }
    /// 当てている LUT（F15。LUTInfo.id）。nil は「なし」
    var lut: String? { didSet { defaults.set(lut, forKey: Key.lut) } }
    /// LUT ごとの強さ（0〜1）。初めて選んだ LUT は 1（2026-12-10 決定）
    var lutStrengths: [String: Double] { didSet { if lutStrengths != oldValue { deferWrite(lutStrengths, forKey: Key.lutStrengths) } } }

    func lutStrength(_ id: String) -> Double { lutStrengths[id] ?? 1 }
    /// 写り（F19）：選んでいる本体とレンズ。nil は「なし」。ロック中の拡張にも渡す（ポートレートとシネマティックは渡さない）
    var lookBody: BodyLook? { didSet { defaults.set(lookBody?.rawValue, forKey: Key.lookBody) } }
    var lookLens: LensLook? { didSet { defaults.set(lookLens?.rawValue, forKey: Key.lookLens) } }
    /// 本体・レンズの 1 つずつに覚える強さ（0〜1。LookSelection.key）。初めて選んだものは 1
    var lookStrengths: [String: Double] { didSet { if lookStrengths != oldValue { deferWrite(lookStrengths, forKey: Key.lookStrengths) } } }
    /// 写りの帯で最後に見ていた側（true＝レンズ）
    var lookLensSide: Bool { didSet { defaults.set(lookLensSide, forKey: Key.lookSide) } }
    /// 日付を写し込む（F20）。80年代風・90年代風・平成デジカメ風で 1 つのスイッチ。既定はオフ。
    /// ほかの本体のあいだは写し込まないが、オンのまま覚えておく
    var eraDate: Bool { didSet { defaults.set(eraDate, forKey: Key.eraDate) } }
    /// 写真のモードの中のポートレート（F19。奥行きを取って背景のボケを計算する）。モードの列で選ぶ
    var portrait: Bool { didSet { defaults.set(portrait, forKey: Key.portrait) } }
    /// ポートレートを 48MP で撮る（F19）。奥行きつきで 48MP を撮れる機種・カメラでだけ効く。既定はオフ（機種の標準の大きさ）
    var portrait48: Bool { didSet { defaults.set(portrait48, forKey: Key.portrait48) } }
    /// シネマティックビデオ（F19 の段階 4）を 4K で録る。既定はオフ（1080p）
    var cinematic4K: Bool { didSet { defaults.set(cinematic4K, forKey: Key.cinematic4K) } }
    /// 撮り方（F21）：プロ。既定はおまかせ（false）。覚える（docs/06 §8.1）。ロック中の拡張には渡さない（いつもおまかせで始める）
    var pro: Bool {
        didSet {
            defaults.set(pro, forKey: Key.pro)
            guard pro != oldValue else { return }
            // 構図の線と枠：プロの「表示」の帯で替えた分は、プロのあいだだけ（手動の値と同じく持ち越さない）。
            // 入るときにおまかせの値を覚え、出るときに戻す（ビルド 44 の実機：戻してもプロで選んだ線が残った）
            if pro {
                saveAutoGuide()
            } else if let saved = defaults.stringArray(forKey: Key.autoGuide), saved.count >= 3 {
                grid = saved[0] == "1"
                guideLine = GuideLine(rawValue: saved[1]) ?? guideLine
                guideFrame = GuideFrame(rawValue: saved[2]) ?? guideFrame
                // 三角形・らせんの向きも戻す（前のビルドの控えは 3 つだけ。T5）
                if saved.count >= 5 {
                    triangleTurn = Int(saved[3]) ?? triangleTurn
                    spiralTurn = Int(saved[4]) ?? spiralTurn
                }
                defaults.removeObject(forKey: Key.autoGuide)
            }
        }
    }

    /// おまかせの構図の線と枠の控え（線を出すか・線・枠・三角形とらせんの向き）を書く（プロのあいだだけある。T5）
    private func saveAutoGuide() {
        defaults.set([grid ? "1" : "0", guideLine.rawValue, guideFrame.rawValue, "\(triangleTurn)", "\(spiralTurn)"], forKey: Key.autoGuide)
    }

    /// 設定の「構図の線と枠」（S-12）で変えたとき：プロのあいだなら控えも同じにする。
    /// 設定で選んだものはおまかせにも残す（プロを出たときに前の値へ戻さない。T5）
    func guideSettingsChanged() {
        if pro { saveAutoGuide() }
    }
    /// プロのあいだ使うレンズ（F21）。覚える
    var proLens: CameraLens { didSet { defaults.set(proLens.rawValue, forKey: Key.proLens) } }
    /// プロの写真を、レンズが対応すれば 48MP で撮る（オフは機種の標準の大きさ）。既定はオン
    var proPhoto48: Bool { didSet { defaults.set(proPhoto48, forKey: Key.proPhoto48) } }
    /// 確認の表示（F25）のオン・オフ。覚える（docs/06 §8.1）。既定は全部オフ
    var peaking: Bool { didSet { defaults.set(peaking, forKey: Key.peaking) } }
    /// 被写体の追従（F40。プロ）。オンのあいだ、プレビューをタップした所の物をピントで追う。既定はオフ
    var proTracking: Bool { didSet { defaults.set(proTracking, forKey: Key.proTracking) } }
    var zebra: Bool { didSet { defaults.set(zebra, forKey: Key.zebra) } }
    /// ヒストグラム（RGB と明るさ。プレビューの左下）とウェーブフォーム（右下）。写真・ビデオとも、両方出せる
    var histogram: Bool { didSet { defaults.set(histogram, forKey: Key.histogram) } }
    var waveform: Bool { didSet { defaults.set(waveform, forKey: Key.waveform) } }
    /// プロの表示（S-07）：ピントの縁取りの色・白とびの縞を出す明るさ（%）
    var peakingColor: PeakingColor { didSet { defaults.set(peakingColor.rawValue, forKey: Key.peakingColor) } }
    var zebraLevel: Int { didSet { defaults.set(zebraLevel, forKey: Key.zebraLevel) } }
    /// Log で録るときの LUT の当て方（F28）
    var lutLogMode: LUTLogMode { didSet { defaults.set(lutLogMode.rawValue, forKey: Key.lutLogMode) } }
    /// RAW（合成なし。F26）を選んでいる（プロの写真だけで効く）
    var proBayer: Bool { didSet { defaults.set(proBayer, forKey: Key.proBayer) } }
    /// 撮り方のブラケット（F27。プロの写真だけで効く）
    var bracket: Bool { didSet { defaults.set(bracket, forKey: Key.bracket) } }
    /// ビデオの記録先を外部ストレージにする（F29。つないでいるときだけ効く）
    var recordExternal: Bool { didSet { defaults.set(recordExternal, forKey: Key.recordExternal) } }
    /// カメラコントロールをなぞって変える値（F30。プロのあいだ、対応機種だけ）。既定は明るさの補正
    var controlAssignment: ControlAssignment { didSet { defaults.set(controlAssignment.rawValue, forKey: Key.controlAssignment) } }

    func lookStrength(_ b: BodyLook) -> Double { lookStrengths[LookSelection.key(b)] ?? 1 }
    func lookStrength(_ l: LensLook) -> Double { lookStrengths[LookSelection.key(l)] ?? 1 }
    // 撮影の決まり（F37）
    /// 録画を始めたら色（ホワイトバランス）を固定する。自動のときだけ効く。既定はオフ
    var lockWBOnRecord: Bool { didSet { defaults.set(lockWBOnRecord, forKey: Key.lockWBOnRecord) } }
    /// 録画中に写真を自動で撮る間隔（秒）。0 はオフ（F42）
    var autoStill: Double { didSet { defaults.set(autoStill, forKey: Key.autoStill) } }
    static let autoStillChoices: [Double] = [0, 5, 10, 30, 60]
    /// LUT・写り・前後同時の録画でコマが落ちたときの動き。既定は知らせて続ける（いままでと同じ。止めずに、録り終えたら落ちた数を知らせる）
    var dropAction: DropAction { didSet { defaults.set(dropAction.rawValue, forKey: Key.dropAction) } }
    /// 前のカメラの写真とビデオを、プレビューと同じ鏡のまま保存する。既定はオン（前後同時撮影がいままで鏡のまま記録していたのと同じ）
    var mirrorFront: Bool { didSet { defaults.set(mirrorFront, forKey: Key.mirrorFront) } }
    /// レンズの歪み補正（対応するカメラだけ）。既定はオン（カメラの既定と同じ）
    var distortionCorrection: Bool { didSet { defaults.set(distortionCorrection, forKey: Key.distortionCorrection) } }
    /// レンズの汚れを知らせる（F38。対応するカメラだけ）。既定はオン
    var smudgeNotice: Bool { didSet { defaults.set(smudgeNotice, forKey: Key.smudgeNotice) } }
    /// 手の形でタイマー（F65。写真で、開いた手のひらを 0.5 秒見せるとタイマーを始める）。既定はオフ
    var handTimer: Bool { didSet { defaults.set(handTimer, forKey: Key.handTimer) } }
    /// レンズを自動で切り替えない（F64。まとめたカメラで、倍率を変えたときだけレンズを替える）。既定はオフ（カメラの既定の自動）
    var lensSwitchOnlyOnZoom: Bool { didSet { defaults.set(lensSwitchOnlyOnZoom, forKey: Key.lensSwitchOnlyOnZoom) } }
    /// 内蔵マイクの録り方（F62。モノラル・ステレオ・空間オーディオ）。既定はモノラル（カメラの既定と同じ）
    var micChannels: MicChannelMode { didSet { defaults.set(micChannels.rawValue, forKey: Key.micChannels) } }
    /// 音をズームに合わせる（F62。ステレオ・空間オーディオで、対応する機種だけ）。既定はオン（カメラの既定と同じ）
    var audioZoom: Bool { didSet { defaults.set(audioZoom, forKey: Key.audioZoom) } }
    /// 顔・体・犬猫の枠（F63）をいつ出すか。既定はプロのときだけ（おまかせの画面は簡素なまま、プロではピント合わせの手がかりに）
    /// 音量を上げるボタンの役（F65）。既定はシャッター（今までどおり）
    var volumeUp: VolumeUpAction { didSet { defaults.set(volumeUp.rawValue, forKey: Key.volumeUp) } }
    var subjectBoxes: SubjectBoxesMode { didSet { defaults.set(subjectBoxes.rawValue, forKey: Key.subjectBoxes) } }
    /// シネマティックをあとからピント直しできる形で録る（F61。MovieFileOutput にピントの情報を入れる。写り・LUT は当てない）。既定はオフ
    var cinematicRefocus: Bool { didSet { defaults.set(cinematicRefocus, forKey: Key.cinematicRefocus) } }
    /// 暗い所でフレームレートを自動で下げる（F59。おまかせのふつうのビデオの 30・60fps だけ）。既定はオフ
    var autoVideoFrameRate: Bool { didSet { defaults.set(autoVideoFrameRate, forKey: Key.autoVideoFrameRate) } }
    /// 暗い所のビデオのノイズを減らす（F59。対応する形式だけ。iOS 27）。既定はオン（カメラの既定と同じ自動）
    var lowLightVideoNR: Bool { didSet { defaults.set(lowLightVideoNR, forKey: Key.lowLightVideoNR) } }
    /// 超広角の顔のゆがみ補正（F57。対応するカメラだけ）。既定はオン。ロック中の拡張へは渡さない（拡張では既定のオン）
    var contentAwareDistortion: Bool { didSet { defaults.set(contentAwareDistortion, forKey: Key.contentAwareDistortion) } }

    /// 前後同時撮影（F16）のオン／オフ。ビデオのモードだけで効く
    var dual: Bool { didSet { defaults.set(dual, forKey: Key.dual) } }
    /// 写真の前後同時撮影（F48）のオン／オフ。写真のモードだけで効く（ビデオの同時とは別に覚える）。既定はオフ
    var dualPhoto: Bool { didSet { defaults.set(dualPhoto, forKey: Key.dualPhoto) } }
    /// 写真の同時を「カメラごと」（F68。選んだカメラで 1 枚ずつ）にするか。既定はオフ（小窓の 1 枚）。
    /// 機種が対応して Experimental.enabled のときだけ効く。ロック中の拡張へは渡さない（写真の同時を拡張で出さないため）
    var dualQuad: Bool { didSet { defaults.set(dualQuad, forKey: Key.dualQuad) } }
    /// 「カメラごと」で使うカメラ（QuadCamera.Lens の rawValue。小さい順）。まだ選んでいなければ nil で、
    /// そのときは機種で使える既定の組（4 つが使えれば 4 つ。前の「4 枚」はこれで 4 つともオンになる）を使う
    var dualLenses: [Int]? { didSet { if let dualLenses { defaults.set(dualLenses, forKey: Key.dualLenses) } else { defaults.removeObject(forKey: Key.dualLenses) } } }
    /// 小窓の置き場所。既定は左上（design-spec §2）
    var dualCorner: PiPCorner { didSet { defaults.set(dualCorner.rawValue, forKey: Key.dualCorner) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 割り当てるボタンの初めの値を「なし」に変えた（B4）。前から使っている人（初回の案内を終えていて、並びを保存していない人）は、
        // いままでの並びを保存して変えない
        if defaults.bool(forKey: Key.onboarded), defaults.object(forKey: Key.assignButtons) == nil {
            defaults.set([AssignAction.falseColor.rawValue, AssignAction.zebra.rawValue, AssignAction.orientationLock.rawValue], forKey: Key.assignButtons)
        }
        defaults.register(defaults: [
            Key.onboarded: false, Key.grid: true, Key.level: true, Key.haptic: true, Key.dim: true,
            Key.timer: 0, Key.torch: false, Key.front: false, Key.zoom: 1.0,
            Key.mode: CaptureMode.photo.rawValue, Key.photoResolution: PhotoResolution.mp48.rawValue,
            Key.videoResolution: VideoResolution.uhd.rawValue, Key.videoFps: 60, Key.videoHDR: true,
            Key.guideLine: GuideLine.thirds.rawValue, Key.triangleTurn: 0, Key.spiralTurn: 0, Key.docAuto: true, Key.numbers: false, Key.location: false,
            Key.aspect: AspectRatio.r4x3.rawValue, Key.raw: false, Key.burst: false, Key.night: false,
            Key.videoLog: false, Key.videoKind: VideoKind.normal.rawValue, Key.mic: MicChoice.auto.id, Key.mixAudio: false, Key.windNoise: true,
            Key.pro: false, Key.proLens: CameraLens.wide.rawValue, Key.proPhoto48: true,
            Key.peaking: false, Key.proTracking: false, Key.zebra: false, Key.histogram: false, Key.waveform: false,
            // 既定は赤（LP と同じ）。選び直していない人（値を書いていない人）は、登録した既定が変わるのでそのまま赤になる
            Key.peakingColor: PeakingColor.red.rawValue,
            Key.zebraLevel: 95, Key.lutLogMode: LUTLogMode.monitor.rawValue,
            Key.proBayer: false, Key.bracket: false, Key.recordExternal: false,
            Key.controlAssignment: ControlAssignment.bias.rawValue,
            Key.videoNTSC: false, Key.videoCodec: VideoCodecChoice.hevc.rawValue, Key.proResKind: ProResKind.hq.rawValue,
            Key.bitrate: BitrateLevel.high.rawValue, Key.stabilization: StabilizationChoice.standard.rawValue,
            Key.flicker: FlickerChoice.off.rawValue, Key.timelapseInterval: 2.0, Key.timelapseLength: 0.0,
            Key.timelapseResolution: VideoResolution.uhd.rawValue,
            Key.falseColor: false, Key.falseColorLegend: true,
            Key.guideColor: GuideColor.white.rawValue, Key.guideOpacity: 40, Key.safeArea: 90, Key.rackDuration: 1.0,
            Key.audioFormat: AudioFormatChoice.aac.rawValue, Key.audioChannels: AudioChannelsChoice.stereo.rawValue,
            Key.audioRate: 48000.0, Key.audioMeter: AudioMeterKind.vu.rawValue, Key.audioReference: -18,
            Key.timecode: TimecodeMode.run.rawValue, Key.timecodeRun: 0.0, Key.fileNaming: FileNaming.date.rawValue,
            Key.videoDestination: VideoDestination.photos.rawValue, Key.proxy: false, Key.slateInFile: true,
            Key.desqueeze: 0.0,
            Key.lockWBOnRecord: false, Key.autoStill: 0.0, Key.dropAction: DropAction.notify.rawValue, Key.mirrorFront: true,
            Key.distortionCorrection: true, Key.smudgeNotice: true, Key.handTimer: false, Key.lensSwitchOnlyOnZoom: false, Key.micChannels: MicChannelMode.mono.rawValue, Key.audioZoom: true, Key.subjectBoxes: SubjectBoxesMode.pro.rawValue, Key.volumeUp: VolumeUpAction.shutter.rawValue, Key.cinematicRefocus: false, Key.autoVideoFrameRate: false, Key.lowLightVideoNR: true, Key.contentAwareDistortion: true,
            Key.longExposure: false, Key.longExposureSeconds: 2, Key.bestShot: false, Key.panorama: false, Key.compositionCoach: false, Key.allLenses: false,
            Key.assignButtons: [AssignAction.none.rawValue, AssignAction.none.rawValue, AssignAction.none.rawValue],
        ])
        onboarded = defaults.bool(forKey: Key.onboarded)
        grid = defaults.bool(forKey: Key.grid)
        level = defaults.bool(forKey: Key.level)
        haptic = defaults.bool(forKey: Key.haptic)
        numbers = defaults.bool(forKey: Key.numbers)
        location = defaults.bool(forKey: Key.location)
        dim = defaults.bool(forKey: Key.dim)
        let t = defaults.integer(forKey: Key.timer)
        timer = [0, 3, 10].contains(t) ? t : 0
        torch = defaults.bool(forKey: Key.torch)
        front = defaults.bool(forKey: Key.front)
        zoom = defaults.double(forKey: Key.zoom)
        mode = CaptureMode(rawValue: defaults.string(forKey: Key.mode) ?? "") ?? .photo
        photoResolution = PhotoResolution(rawValue: defaults.integer(forKey: Key.photoResolution)) ?? .mp48
        docAuto = defaults.bool(forKey: Key.docAuto)
        aspect = AspectRatio(rawValue: defaults.string(forKey: Key.aspect) ?? "") ?? .r4x3
        raw = defaults.bool(forKey: Key.raw)
        burst = defaults.bool(forKey: Key.burst)
        night = defaults.bool(forKey: Key.night)
        longExposure = defaults.bool(forKey: Key.longExposure)
        let les = defaults.integer(forKey: Key.longExposureSeconds)
        longExposureSeconds = Self.longExposureChoices.contains(les) ? les : 2
        bestShot = defaults.bool(forKey: Key.bestShot)
        panorama = defaults.bool(forKey: Key.panorama)
        compositionCoach = defaults.bool(forKey: Key.compositionCoach)
        allLenses = defaults.bool(forKey: Key.allLenses)
        guideLine = GuideLine(rawValue: defaults.string(forKey: Key.guideLine) ?? "") ?? .thirds
        triangleTurn = defaults.integer(forKey: Key.triangleTurn) & 1
        spiralTurn = defaults.integer(forKey: Key.spiralTurn) & 3
        guideFrame = Self.loadGuideFrame(defaults)
        video = Self.videoSpec(resolution: defaults.string(forKey: Key.videoResolution), fps: defaults.integer(forKey: Key.videoFps),
                               hdr: defaults.bool(forKey: Key.videoHDR), log: defaults.bool(forKey: Key.videoLog),
                               ntsc: defaults.bool(forKey: Key.videoNTSC))
        videoCodec = VideoCodecChoice(rawValue: defaults.string(forKey: Key.videoCodec) ?? "") ?? .hevc
        proResKind = ProResKind(rawValue: defaults.string(forKey: Key.proResKind) ?? "") ?? .hq
        bitrate = BitrateLevel(rawValue: defaults.string(forKey: Key.bitrate) ?? "") ?? .high
        stabilization = StabilizationChoice(rawValue: defaults.string(forKey: Key.stabilization) ?? "") ?? .standard
        flicker = FlickerChoice(rawValue: defaults.string(forKey: Key.flicker) ?? "") ?? .off
        let ti = defaults.double(forKey: Key.timelapseInterval)
        timelapseInterval = Timelapse.intervals.contains(ti) ? ti : 2
        let tl = defaults.double(forKey: Key.timelapseLength)
        timelapseLength = Timelapse.lengths.contains(tl) ? tl : 0
        // 4K と 1080p だけ（全面 4:3 では録らない）
        timelapseResolution = VideoResolution(rawValue: defaults.string(forKey: Key.timelapseResolution) ?? "") == .hd ? .hd : .uhd
        falseColor = defaults.bool(forKey: Key.falseColor)
        falseColorLegend = defaults.bool(forKey: Key.falseColorLegend)
        guideColor = GuideColor(rawValue: defaults.string(forKey: Key.guideColor) ?? "") ?? .white
        let go = defaults.integer(forKey: Key.guideOpacity)
        guideOpacity = GuideColor.opacities.contains(go) ? go : 40
        let sa = defaults.integer(forKey: Key.safeArea)
        safeArea = (5...100).contains(sa) && sa % 5 == 0 ? sa : 90
        let rp = (defaults.array(forKey: Key.rackPositions) as? [Double]) ?? []
        rackPositions = (0..<3).map { i in i < rp.count && (0...1).contains(rp[i]) ? Float(rp[i]) : nil }
        let rd = defaults.double(forKey: Key.rackDuration)
        rackDuration = RackFocus.durations.contains(rd) ? rd : 1
        audioFormat = AudioFormatChoice(rawValue: defaults.string(forKey: Key.audioFormat) ?? "") ?? .aac
        audioChannels = AudioChannelsChoice(rawValue: defaults.integer(forKey: Key.audioChannels)) ?? .stereo
        let ar = defaults.double(forKey: Key.audioRate)
        audioRate = AudioRecordSettings.sampleRates.contains(ar) ? ar : 48000
        audioMeter = AudioMeterKind(rawValue: defaults.string(forKey: Key.audioMeter) ?? "") ?? .vu
        let ref = defaults.integer(forKey: Key.audioReference)
        audioReference = ref == -20 ? -20 : -18
        timecode = TimecodeMode(rawValue: defaults.string(forKey: Key.timecode) ?? "") ?? .run
        timecodeRun = max(0, defaults.double(forKey: Key.timecodeRun))
        fileNaming = FileNaming(rawValue: defaults.string(forKey: Key.fileNaming) ?? "") ?? .date
        videoDestination = VideoDestination(rawValue: defaults.string(forKey: Key.videoDestination) ?? "") ?? .photos
        proxy = defaults.bool(forKey: Key.proxy)
        slateInFile = defaults.bool(forKey: Key.slateInFile)
        slate = defaults.data(forKey: Key.slate).flatMap { try? JSONDecoder().decode(Slate.self, from: $0) } ?? Slate()
        let dq = defaults.double(forKey: Key.desqueeze)
        desqueeze = Desqueeze.factors.contains(dq) ? dq : 0
        let ab = (defaults.stringArray(forKey: Key.assignButtons) ?? []).compactMap(AssignAction.init(rawValue:))
        assignButtons = ab.count == 3 ? ab : [.none, .none, .none]
        presets = defaults.data(forKey: Key.presets).flatMap { try? JSONDecoder().decode([ProPreset].self, from: $0) } ?? []
        presetSelected = defaults.string(forKey: Key.presetSelected).flatMap(UUID.init(uuidString:))
        let kind = VideoKind(rawValue: defaults.string(forKey: Key.videoKind) ?? "") ?? .normal
        // タイムラプスは無音を確かめるまで Experimental.enabled のときだけ。提出用のビルドでは、覚えていてもふつうのビデオにする（T1）
        videoKind = kind == .timelapse && !Experimental.enabled ? .normal : kind
        mic = defaults.string(forKey: Key.mic) ?? MicChoice.auto.id
        mixAudio = defaults.bool(forKey: Key.mixAudio)
        windNoise = defaults.bool(forKey: Key.windNoise)
        lut = defaults.string(forKey: Key.lut)
        lutStrengths = (defaults.dictionary(forKey: Key.lutStrengths) as? [String: Double]) ?? [:]
        dual = defaults.bool(forKey: Key.dual)
        dualPhoto = defaults.bool(forKey: Key.dualPhoto)
        dualQuad = defaults.bool(forKey: Key.dualQuad)
        dualLenses = defaults.array(forKey: Key.dualLenses) as? [Int]
        dualCorner = PiPCorner(rawValue: defaults.string(forKey: Key.dualCorner) ?? "") ?? .topLeft
        // フィルム（F70）とレンズ（計算）（F71）は Experimental.enabled のときだけ。提出用のビルドでは、覚えていても外す
        // （一覧に出ないのに「選んだままですが、いまは休みです」と出るのを防ぐ。タイムラプスと同じ扱い）
        let body = defaults.string(forKey: Key.lookBody).flatMap(BodyLook.init(rawValue:))
        lookBody = body?.film != nil && !Experimental.enabled ? nil : body
        let lens = defaults.string(forKey: Key.lookLens).flatMap(LensLook.init(rawValue:))
        lookLens = lens?.computed != nil && !Experimental.enabled ? nil : lens
        lookStrengths = (defaults.dictionary(forKey: Key.lookStrengths) as? [String: Double]) ?? [:]
        lookLensSide = defaults.bool(forKey: Key.lookSide)
        eraDate = defaults.bool(forKey: Key.eraDate)
        portrait = defaults.bool(forKey: Key.portrait)
        portrait48 = defaults.bool(forKey: Key.portrait48)
        cinematic4K = defaults.bool(forKey: Key.cinematic4K)
        // 提出用のビルドはおまかせだけ（覚えていた値は消さない。プロを出すビルドに戻れば、また使う）
        pro = Experimental.proOffered && defaults.bool(forKey: Key.pro)
        proLens = CameraLens(rawValue: defaults.string(forKey: Key.proLens) ?? "") ?? .wide
        proPhoto48 = defaults.bool(forKey: Key.proPhoto48)
        peaking = defaults.bool(forKey: Key.peaking)
        proTracking = defaults.bool(forKey: Key.proTracking)
        zebra = defaults.bool(forKey: Key.zebra)
        Self.migrateMeters(defaults)
        histogram = defaults.bool(forKey: Key.histogram)
        waveform = defaults.bool(forKey: Key.waveform)
        peakingColor = PeakingColor(rawValue: defaults.string(forKey: Key.peakingColor) ?? "") ?? .red
        let z = defaults.integer(forKey: Key.zebraLevel)
        zebraLevel = ProStops.zebraLevels.contains(z) ? z : 95
        lutLogMode = LUTLogMode(rawValue: defaults.string(forKey: Key.lutLogMode) ?? "") ?? .monitor
        proBayer = defaults.bool(forKey: Key.proBayer)
        bracket = defaults.bool(forKey: Key.bracket)
        recordExternal = defaults.bool(forKey: Key.recordExternal)
        controlAssignment = ControlAssignment(rawValue: defaults.string(forKey: Key.controlAssignment) ?? "") ?? .bias
        lockWBOnRecord = defaults.bool(forKey: Key.lockWBOnRecord)
        let auto = defaults.double(forKey: Key.autoStill)
        autoStill = Self.autoStillChoices.contains(auto) ? auto : 0
        dropAction = DropAction(rawValue: defaults.string(forKey: Key.dropAction) ?? "") ?? .notify
        mirrorFront = defaults.bool(forKey: Key.mirrorFront)
        distortionCorrection = defaults.bool(forKey: Key.distortionCorrection)
        smudgeNotice = defaults.bool(forKey: Key.smudgeNotice)
        contentAwareDistortion = defaults.bool(forKey: Key.contentAwareDistortion)
        lowLightVideoNR = defaults.bool(forKey: Key.lowLightVideoNR)
        autoVideoFrameRate = defaults.bool(forKey: Key.autoVideoFrameRate)
        cinematicRefocus = defaults.bool(forKey: Key.cinematicRefocus)
        micChannels = MicChannelMode(rawValue: defaults.string(forKey: Key.micChannels) ?? "") ?? .mono
        audioZoom = defaults.bool(forKey: Key.audioZoom)
        subjectBoxes = SubjectBoxesMode(rawValue: defaults.string(forKey: Key.subjectBoxes) ?? "") ?? .pro
        lensSwitchOnlyOnZoom = defaults.bool(forKey: Key.lensSwitchOnlyOnZoom)
        handTimer = defaults.bool(forKey: Key.handTimer)
        volumeUp = VolumeUpAction(rawValue: defaults.string(forKey: Key.volumeUp) ?? "") ?? .shutter
    }

    /// 設定を最初に戻す（S-07 の「設定を最初に戻す」）。Key.kept の値（プリセット・スレート・通しのタイムコード・初回案内）は残す。
    /// LUT のファイルとロック中に撮った分は UserDefaults の外（ファイルと PhotoLibrary の控え）なので触らない。
    /// カメラに当て直すのは呼ぶ側（CameraModel.resetSettings）
    /// 以前の「明るさの分布」（1 つのスイッチ。写真はヒストグラム、ビデオは選んだ方）を、2 つのスイッチに読み替える。
    /// オンにしていた人は、写真で見ていたヒストグラムをオン、ビデオでウェーブフォームを選んでいたらウェーブフォームもオン。1 回だけ
    static func migrateMeters(_ defaults: UserDefaults) {
        guard defaults.object(forKey: Key.legacyMeter) != nil || defaults.object(forKey: Key.legacyVideoMeter) != nil else { return }
        if defaults.object(forKey: Key.histogram) == nil && defaults.object(forKey: Key.waveform) == nil
            && defaults.bool(forKey: Key.legacyMeter) {
            defaults.set(true, forKey: Key.histogram)
            defaults.set((defaults.string(forKey: Key.legacyVideoMeter) ?? "waveform") == "waveform", forKey: Key.waveform)
        }
        defaults.removeObject(forKey: Key.legacyMeter)
        defaults.removeObject(forKey: Key.legacyVideoMeter)
        defaults.removeObject(forKey: Key.legacyMeterRGB)
    }

    func resetToDefaults() {
        // まだ書いていない倍率・強さは捨てる（消したあとに古い値を書き戻さない）
        pendingWrites = [:]
        for key in Key.all where !Key.kept.contains(key) {
            defaults.removeObject(forKey: key)
        }
        // 消したあとの値（登録した既定）を読み直して、1 つずつ当てる（画面が変わりを受け取れるように）
        let d = AppSettings(defaults: defaults)
        // 先にプロを戻す（プロを出るときに構図の線を戻す仕組みの控えは消してあるので、線と枠は下で既定にする）
        pro = d.pro
        grid = d.grid; guideLine = d.guideLine; guideFrame = d.guideFrame
        triangleTurn = d.triangleTurn; spiralTurn = d.spiralTurn
        level = d.level; numbers = d.numbers; location = d.location; haptic = d.haptic; dim = d.dim
        timer = d.timer; torch = d.torch; front = d.front; zoom = d.zoom; mode = d.mode
        photoResolution = d.photoResolution; docAuto = d.docAuto; aspect = d.aspect; raw = d.raw; burst = d.burst; night = d.night
        longExposure = d.longExposure; longExposureSeconds = d.longExposureSeconds; bestShot = d.bestShot; panorama = d.panorama
        compositionCoach = d.compositionCoach; allLenses = d.allLenses
        video = d.video; videoCodec = d.videoCodec; proResKind = d.proResKind; bitrate = d.bitrate
        stabilization = d.stabilization; flicker = d.flicker
        timelapseInterval = d.timelapseInterval; timelapseLength = d.timelapseLength; timelapseResolution = d.timelapseResolution
        falseColor = d.falseColor; falseColorLegend = d.falseColorLegend
        guideColor = d.guideColor; guideOpacity = d.guideOpacity; safeArea = d.safeArea
        rackPositions = d.rackPositions; rackDuration = d.rackDuration
        audioFormat = d.audioFormat; audioChannels = d.audioChannels; audioRate = d.audioRate
        audioMeter = d.audioMeter; audioReference = d.audioReference; timecode = d.timecode
        fileNaming = d.fileNaming; videoDestination = d.videoDestination; proxy = d.proxy; slateInFile = d.slateInFile
        desqueeze = d.desqueeze; assignButtons = d.assignButtons
        videoKind = d.videoKind; mic = d.mic; mixAudio = d.mixAudio; windNoise = d.windNoise; lut = d.lut; lutStrengths = d.lutStrengths
        lookBody = d.lookBody; lookLens = d.lookLens; lookStrengths = d.lookStrengths; lookLensSide = d.lookLensSide
        eraDate = d.eraDate; portrait = d.portrait; portrait48 = d.portrait48; cinematic4K = d.cinematic4K
        proLens = d.proLens; proPhoto48 = d.proPhoto48; peaking = d.peaking; zebra = d.zebra; proTracking = d.proTracking
        histogram = d.histogram; waveform = d.waveform; peakingColor = d.peakingColor; zebraLevel = d.zebraLevel
        lutLogMode = d.lutLogMode; proBayer = d.proBayer; bracket = d.bracket
        recordExternal = d.recordExternal; controlAssignment = d.controlAssignment
        dual = d.dual; dualCorner = d.dualCorner; dualPhoto = d.dualPhoto; dualQuad = d.dualQuad; dualLenses = d.dualLenses
        lockWBOnRecord = d.lockWBOnRecord; autoStill = d.autoStill; dropAction = d.dropAction; mirrorFront = d.mirrorFront
        distortionCorrection = d.distortionCorrection; smudgeNotice = d.smudgeNotice
        contentAwareDistortion = d.contentAwareDistortion
        lowLightVideoNR = d.lowLightVideoNR
        autoVideoFrameRate = d.autoVideoFrameRate
        cinematicRefocus = d.cinematicRefocus
        micChannels = d.micChannels
        audioZoom = d.audioZoom
        subjectBoxes = d.subjectBoxes
        lensSwitchOnlyOnZoom = d.lensSwitchOnlyOnZoom
        handTimer = d.handTimer
        volumeUp = d.volumeUp
    }

    /// 枠を読む。まだ枠を保存していない（F32 より前のアプリから上げた）ときは、
    /// いままでの「SNS の目安を表示」の値を引き継いで枠として保存し、古い値を消す
    private static func loadGuideFrame(_ defaults: UserDefaults) -> GuideFrame {
        if let saved = defaults.string(forKey: Key.guideFrame) {
            return GuideFrame(rawValue: saved) ?? .off
        }
        let old = SafeZone(rawValue: defaults.string(forKey: Key.safeZone) ?? "") ?? .off
        let frame = GuideFrame(safeZone: old)
        defaults.set(frame.rawValue, forKey: Key.guideFrame)
        defaults.removeObject(forKey: Key.safeZone)
        return frame
    }

    /// 保存した値からふつうのビデオの記録形式を作る。Log は HDR と同時に使わず、24／30fps（23.98・29.97 を含む）だけ。
    /// 細かいフレームレート（F33）と全面 4:3（F36）はプロの値として覚える（おまかせでは CameraModel が近い値にする）
    private static func videoSpec(resolution: String?, fps: Int, hdr: Bool, log: Bool, ntsc: Bool = false) -> VideoSpec {
        let res = VideoResolution(rawValue: resolution ?? "") ?? .uhd
        let known = VideoSpec.proFrameRates.contains { $0.fps == fps && $0.ntsc == ntsc }
        if log {
            var s = VideoSpec(resolution: res == .openGate ? .uhd : res, fps: VideoSpec.logFrameRates.contains(fps) ? fps : 30, hdr: false, log: true)
            s.ntsc = known && ntsc
            return s
        }
        var s = VideoSpec(resolution: res, fps: known ? fps : 60, hdr: hdr && res != .openGate)
        s.ntsc = known && ntsc
        return s
    }

    /// ロック中の拡張へ渡す設定（F10）
    var context: CaptureContext {
        // 拡張はいつもおまかせで始めるので、構図の線と枠はプロに入る前に覚えたおまかせの値を渡す（プロの「表示」で替えた分は渡さない。B14）
        let auto = pro ? defaults.stringArray(forKey: Key.autoGuide).flatMap { $0.count >= 3 ? $0 : nil } : nil
        let grid = auto.map { $0[0] == "1" } ?? self.grid
        let guideLine = auto.flatMap { GuideLine(rawValue: $0[1]) } ?? self.guideLine
        let guideFrame = auto.flatMap { GuideFrame(rawValue: $0[2]) } ?? self.guideFrame
        return CaptureContext(mode: mode.rawValue, front: front, zoom: zoom, timer: timer, grid: grid, level: level,
                       haptic: haptic, dim: dim, photoResolution: photoResolution.rawValue,
                       videoResolution: video.resolution.rawValue, videoFps: video.fps, videoHDR: video.hdr,
                       safeZone: safeZone.rawValue, docAuto: docAuto,
                       aspect: aspect.rawValue, raw: raw, burst: burst,
                       videoLog: video.log, videoKind: videoKind.rawValue, mic: mic, mixAudio: mixAudio, windNoise: windNoise,
                       lut: lut, lutStrength: lut.map(lutStrength), dual: dual, dualCorner: dualCorner.rawValue,
                       lookBody: lookBody?.rawValue, lookLens: lookLens?.rawValue,
                       lookBodyStrength: lookBody.map(lookStrength), lookLensStrength: lookLens.map(lookStrength),
                       eraDate: eraDate,
                       guideLine: guideLine.rawValue, guideFrame: guideFrame.rawValue,
                       triangleTurn: auto.flatMap { $0.count >= 5 ? Int($0[3]) : nil } ?? triangleTurn,
                       spiralTurn: auto.flatMap { $0.count >= 5 ? Int($0[4]) : nil } ?? spiralTurn,
                       mirrorFront: mirrorFront, distortionCorrection: distortionCorrection,
                       lockWBOnRecord: lockWBOnRecord, dropAction: dropAction.rawValue, smudgeNotice: smudgeNotice,
                       autoStill: autoStill,
                       guideColor: guideColor.rawValue, guideOpacity: guideOpacity, safeArea: safeArea, numbers: numbers)
    }

    /// アプリがまだ一度も設定を渡していないとき（入れてすぐロック画面から開いたなど）の設定。アプリの既定と同じ
    static var lockedDefault: CaptureContext {
        AppSettings(defaults: UserDefaults(suiteName: "locked-default") ?? .standard).context
    }

    /// ロック中の拡張で、アプリから渡された設定を当てる。書類モードはロック中に使わないので写真にする
    func apply(_ c: CaptureContext) {
        let m = CaptureMode(rawValue: c.mode) ?? .photo
        mode = m == .document ? .photo : m
        front = c.front
        zoom = c.zoom
        timer = [0, 3, 10].contains(c.timer) ? c.timer : 0
        grid = c.grid
        level = c.level
        haptic = c.haptic
        dim = c.dim
        photoResolution = PhotoResolution(rawValue: c.photoResolution) ?? .mp48
        video = Self.videoSpec(resolution: c.videoResolution, fps: c.videoFps, hdr: c.videoHDR, log: c.videoLog ?? false)
        // シネマティックビデオはロック中の拡張では出さない（F19）。ふつうのビデオにする
        let kind = c.videoKind.flatMap(VideoKind.init(rawValue:)) ?? .normal
        // タイムラプス（F33）も拡張では出さない（長く撮るものなので、アプリで撮る）
        videoKind = kind == .cinematic || kind == .timelapse ? .normal : kind
        mic = c.mic ?? MicChoice.auto.id
        // 音楽を止めずに録画（F50）。F50 より前のアプリが渡した設定には無いので、そのときは既定（止める）
        mixAudio = c.mixAudio ?? false
        // 風の音を減らす（F52）。F52 より前のアプリが渡した設定には無いので、そのときは既定（オン）
        windNoise = c.windNoise ?? true
        lut = c.lut
        if let id = c.lut, let st = c.lutStrength { lutStrengths[id] = st }
        lookBody = c.lookBody.flatMap(BodyLook.init(rawValue:))
        lookLens = c.lookLens.flatMap(LensLook.init(rawValue:))
        if let b = lookBody, let st = c.lookBodyStrength { lookStrengths[LookSelection.key(b)] = st }
        if let l = lookLens, let st = c.lookLensStrength { lookStrengths[LookSelection.key(l)] = st }
        eraDate = c.eraDate ?? false
        dual = c.dual ?? false
        dualCorner = c.dualCorner.flatMap(PiPCorner.init(rawValue:)) ?? .topLeft
        // 枠（F32）。F32 より前のアプリが渡した設定には無いので、そのときは SNS の目安の値から
        guideFrame = c.guideFrame.flatMap(GuideFrame.init(rawValue:)) ?? GuideFrame(safeZone: SafeZone(rawValue: c.safeZone) ?? .off)
        guideLine = c.guideLine.flatMap(GuideLine.init(rawValue:)) ?? .thirds
        triangleTurn = (c.triangleTurn ?? 0) & 1
        spiralTurn = (c.spiralTurn ?? 0) & 3
        docAuto = c.docAuto
        aspect = c.aspect.flatMap(AspectRatio.init(rawValue:)) ?? .r4x3
        raw = c.raw ?? false
        burst = c.burst ?? false
        // 撮影の決まり（F37）。F37 より前のアプリが渡した設定には無いので、そのときは既定
        mirrorFront = c.mirrorFront ?? true
        distortionCorrection = c.distortionCorrection ?? true
        lockWBOnRecord = c.lockWBOnRecord ?? false
        dropAction = c.dropAction.flatMap(DropAction.init(rawValue:)) ?? .notify
        smudgeNotice = c.smudgeNotice ?? true
        // 録画中に写真を自動で撮る（F42）。F42 より前のアプリが渡した設定には無いので、そのときは既定（しない）
        autoStill = c.autoStill.flatMap { Self.autoStillChoices.contains($0) ? $0 : nil } ?? 0
        // 構図の線の色・濃さ・セーフエリアと数値を表示（ブラッシュアップ 2026-12-12）。前のアプリが渡した設定に無いときは既定
        guideColor = c.guideColor.flatMap(GuideColor.init(rawValue:)) ?? .white
        guideOpacity = c.guideOpacity.flatMap { GuideColor.opacities.contains($0) ? $0 : nil } ?? 40
        safeArea = c.safeArea.flatMap { (5...100).contains($0) && $0 % 5 == 0 ? $0 : nil } ?? 90
        numbers = c.numbers ?? false
        torch = false
        onboarded = true
    }

    /// タイマーを オフ → 3 秒 → 10 秒 → オフ の順に進める
    func nextTimer() {
        switch timer {
        case 0: timer = 3
        case 3: timer = 10
        default: timer = 0
        }
    }
}
