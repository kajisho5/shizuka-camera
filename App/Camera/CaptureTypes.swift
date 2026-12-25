import AVFoundation

/// 撮影のモード
enum CaptureMode: String {
    case photo
    case video
    /// 書類（F7）。紙の四隅を検出し、補正して PDF にまとめる
    case document
}

/// 検出した紙の四隅。座標は縦持ちの画像に対する 0〜1 の割合で、原点は左下（Vision・Core Image と同じ）
struct DocQuad: Equatable, Sendable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    var corners: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    /// 前の検出からの四隅の動きの最大（割合）
    func distance(to other: DocQuad) -> Double {
        zip(corners, other.corners).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1
    }
}

/// 写真の解像度（F3）。背面カメラで、機種が対応するときだけ選べる。
enum PhotoResolution: Int, CaseIterable, Identifiable {
    case mp24 = 24
    case mp48 = 48

    var id: Int { rawValue }

    /// 寸法から出す画素数の呼び名（切り捨て）。8064×6048 は 48.8 百万画素だが「48MP」と呼ぶ（Apple の呼び方。四捨五入すると 49 になる）。
    /// 5712×4284（24.5）は 24、4032×3024（12.2）は 12
    static func nominalMegapixels(width: some BinaryInteger, height: some BinaryInteger) -> Int {
        Int((Double(width) * Double(height) / 1_000_000).rounded(.down))
    }

    /// 機種の実フォーマットから探す寸法（docs/03 §3）
    var dimensions: CMVideoDimensions {
        switch self {
        case .mp24: return CMVideoDimensions(width: 5712, height: 4284)
        case .mp48: return CMVideoDimensions(width: 8064, height: 6048)
        }
    }

    var label: String { "HEIF \(rawValue)MP" }
}

/// ビデオの解像度（F2）。全面 4:3（F36。オープンゲート）はプロだけで、センサーの 4:3 の全体を使うフォーマットで録る
enum VideoResolution: String, CaseIterable, Identifiable {
    case uhd = "4K"
    case hd = "1080p"
    case openGate = "オープンゲート"

    var id: String { rawValue }

    /// 寸法。全面 4:3 は機種のフォーマットで決まるので、ここは見積もりに使う目安（4032×3024）。実際の寸法は CameraState.videoWidth・videoHeight
    var width: Int32 {
        switch self {
        case .uhd: return 3840
        case .hd: return 1920
        case .openGate: return 4032
        }
    }
    var height: Int32 {
        switch self {
        case .uhd: return 2160
        case .hd: return 1080
        case .openGate: return 3024
        }
    }

    /// おまかせでも選べる解像度
    static let standard: [VideoResolution] = [.uhd, .hd]
}

/// ビデオの種類（F13）
enum VideoKind: String, CaseIterable, Identifiable {
    /// ふつうのビデオ
    case normal
    /// スローモーション（1080p・240fps）
    case slow
    /// 空間ビデオ（1080p・30fps。Apple Vision Pro などで立体で見られる）
    case spatial
    /// シネマティックビデオ（F19 の段階 4。背景をぼかして録る。30fps）
    case cinematic
    /// タイムラプス（F33）。決めた間隔で 1 コマずつ撮り、30fps のビデオにする（写真の出力は使わない）
    case timelapse

    var id: String { rawValue }

    var name: String {
        switch self {
        case .normal: return "ビデオ"
        case .slow: return "スロー"
        case .spatial: return "空間"
        case .cinematic: return "シネマティック"
        case .timelapse: return "タイムラプス"
        }
    }

    /// 記録形式のシートの「種類」に出す名前（B1）
    var kindName: String {
        switch self {
        case .normal: return "通常"
        case .slow: return "スロー"
        case .spatial: return "空間ビデオ"
        case .cinematic: return "シネマティック"
        case .timelapse: return "タイムラプス"
        }
    }
}

/// ビデオの記録形式：解像度・フレームレート・色（SDR／HDR／Log）・種類
struct VideoSpec: Hashable {
    var resolution: VideoResolution
    /// フレームレートの呼び名（23.98 は 24 と ntsc）
    var fps: Int
    var hdr: Bool
    /// ProRes・Apple Log で記録する（F13。4K30 まで）。hdr とは同時に使わない
    var log = false
    var kind: VideoKind = .normal
    /// 1000/1001 倍のフレームレート（23.98・29.97・59.94。F33。プロだけ）
    var ntsc = false

    /// 1 秒あたりのコマ数（23.98 なら 23.976…）
    var rate: Double { ntsc ? Double(fps) * 1000 / 1001 : Double(fps) }

    /// 1 コマの長さ（23.98 は 1001/24000 秒）
    var frameDuration: CMTime {
        CMTime(value: ntsc ? 1001 : 1000, timescale: CMTimeScale(fps * 1000))
    }

    /// 画面に出すフレームレート（「23.98」「24」）
    var fpsText: String { Self.rateText(fps: fps, ntsc: ntsc) }

    static func rateText(fps: Int, ntsc: Bool) -> String {
        ntsc ? String(format: "%.2f", Double(fps) * 1000 / 1001) : "\(fps)"
    }

    /// 記録形式のボタンの文字（例「4K 60 HDR」「1080p 30」「4K 30 Log」「スロー 1080p 240」）。
    /// ふつうのビデオでなければ、頭に種類を出す（モードの列に種類が無いので、ここで見えるようにする。B1）
    var label: String { label(short: false) }

    /// short は、上の行に入りきらないときの文字。種類は倍率の左のボタンに出ているので省く
    func label(short: Bool) -> String {
        func named(_ kind: String, _ size: String) -> String { short ? size : "\(kind) \(size)" }
        switch kind {
        case .slow: return named("スロー", "\(resolution.rawValue) \(fps)")
        case .spatial: return named("空間", "\(resolution.rawValue) \(fps)")
        case .cinematic: return named("シネマ", "\(resolution.rawValue) \(fps)")
        case .timelapse: return named("タイムラプス", resolution.rawValue)
        case .normal: return "\(resolution.rawValue) \(fpsText)" + (log ? " Log" : hdr ? " HDR" : "")
        }
    }

    /// ふつうのビデオで選べるフレームレート（120fps は機種が対応するときだけ。F13 の 4K・120fps）
    static let frameRates = [24, 30, 60, 120]
    /// プロで選べるフレームレート（F33。機種が録れるものだけ出す）。(呼び名, 1000/1001 倍か)
    static let proFrameRates: [(fps: Int, ntsc: Bool)] = [
        (24, true), (24, false), (25, false), (30, true), (30, false), (48, false), (50, false), (60, true), (60, false), (100, false), (120, false),
    ]
    /// タイムラプスの記録のフレームレート
    static let timelapseFps = 30
    /// Log（ProRes）で選べるフレームレート（4K60 の ProRes は本体への記録で落ちた。Phase 0 の T7g1）
    static let logFrameRates = [24, 30]
    static let slow = VideoSpec(resolution: .hd, fps: 240, hdr: false, kind: .slow)
    static let spatial = VideoSpec(resolution: .hd, fps: 30, hdr: false, kind: .spatial)
    /// シネマティックビデオのフレームレート（Apple の説明：1080p・4K の 30fps）
    static let cinematicFps = 30
    static func cinematic(_ r: VideoResolution) -> VideoSpec {
        VideoSpec(resolution: r, fps: cinematicFps, hdr: false, kind: .cinematic)
    }
}

/// 録音に使うマイク（F17）。id は保存に使う文字
enum MicChoice: Hashable, Identifiable {
    /// 内蔵マイク（自動）
    case auto
    /// 内蔵マイクのうち、名前で選ぶもの（画面側・カメラ側など。AVAudioSession の dataSource）
    case builtIn(dataSourceID: Int, name: String)
    /// 外部マイク（USB-C・有線・Bluetooth）。uid はポートの識別子
    case port(uid: String, name: String)
    /// 音声なし
    case silent

    var id: String {
        switch self {
        case .auto: return "auto"
        case .builtIn(let d, _): return "builtin:\(d)"
        case .port(let uid, _): return "port:\(uid)"
        case .silent: return "none"
        }
    }

    var name: String {
        switch self {
        case .auto: return "内蔵マイク（自動）"
        case .builtIn(_, let n): return n
        case .port(_, let n): return n
        case .silent: return "音声なし"
        }
    }
}

/// カメラに頼む構成。画面の設定から作り、CaptureEngine がこれに合わせてセッションを組む。
struct CaptureConfig: Equatable {
    var mode: CaptureMode
    var front: Bool
    var photoResolution: PhotoResolution
    var video: VideoSpec
    /// Apple ProRAW（DNG）で撮る（F13）。機種が対応しないときは HEIF のまま
    var raw = false
    /// 録音しない（F17 の「音声なし」）
    var noAudio = false
    /// マイクを選んだので、音声の設定をアプリが受け持つ（F17）
    var manualAudio = false
    /// 録画中もほかのアプリの音を止めない（F50）
    var mixAudio = false
    /// 風の音を減らす（F52）。内蔵マイクで録るときだけ true にする
    var windNoise = false
    /// LUT を当てる（F15）。中身と強さは CaptureEngine.setLUT で渡す（強さを変えても組み直さない）
    var lut = false
    /// ポートレート（F19）。奥行きを一緒に取れるカメラ（背面は 2 つのカメラ、前面は TrueDepth）で撮る
    var portrait = false
    /// 写り（F19）を当てる。中身と強さは CaptureEngine.setLook で渡す（強さを変えても組み直さない）
    var look = false
    /// ポートレートのプレビューに背景のボケを出したい（F19。レンズを選んでいる）。粗い奥行きの出力をつなぐ
    var previewDepth = false
    /// ポートレートを 48MP で撮りたい（F19）。奥行きつきで 48MP を撮れるフォーマットがあるときだけ効く
    var portrait48 = false
    /// 写真を機種の標準の大きさ（12MP）で撮る（ロック中の拡張で写り・LUT・縦横比の切り抜きをするとき。加工に使うメモリを抑える）
    var standardPhoto = false
    /// プロ（F21）：背面はレンズ 1 本ずつのカメラで撮る（手動の操作のため。docs/06 §4.1）。写真・ビデオ・スローだけ
    var pro = false
    /// プロのあいだ使うレンズ。機種に無ければ広角
    var proLens: CameraLens = .wide
    /// プロの写真を、レンズが対応すれば 48MP で撮る（対応しなければ機種の標準の大きさ）
    var pro48 = true
    /// 確認の表示（F25）のどれかを出す（プレビュー用のコマを受け取る出力をつなぐ）
    var assist = false
    /// Log で録りながら、プレビューだけ LUT の色で見る（F28。記録は MovieFileOutput で Log のまま）
    var lutMonitor = false
    /// RAW（合成なし。F26）：Bayer の RAW を DNG で撮る。機種の標準の大きさ
    var bayer = false
    /// カメラコントロールに割り当てる値（F30。プロのあいだだけ）
    var control: ControlAssignment = .bias
    // F33（プロのビデオ。おまかせでは使わない）
    /// 形式（HEVC・H.264・ProRes）。Log はいつも ProRes
    var codec: VideoCodecChoice = .hevc
    /// ProRes の種類
    var proRes: ProResKind = .hq
    /// HEVC・H.264 のビットレート。nil はカメラの標準
    var bitrate: BitrateLevel?
    /// 手ぶれ補正の強さ。nil はいままでどおり（ふつうのビデオは auto、空間ビデオは cinematicExtendedEnhanced）
    var stabilization: StabilizationChoice?
    /// ちらつき防止（シャッター速度を自動にしているあいだ、明滅の周期の倍数に合わせる）
    var flicker: FlickerChoice = .off
    /// 音の記録の設定（F35。プロのふつうのビデオで MovieFileOutput に渡す）。nil はカメラの標準
    var audio: AudioRecordSettings?
    /// 前のカメラの写真とビデオを鏡のまま（プレビューと同じ左右で）保存する（F37）
    var mirrorFront = true
    /// レンズの歪み補正（F37。対応するカメラだけで効く）
    var distortionCorrection = true
    /// レンズの汚れを検出して知らせる（F38。対応するフォーマットだけで効く）
    var smudgeDetection = true
    /// 被写体の追従（F40。プロの写真とビデオ。対応するフォーマットだけで効く）
    var tracking = false
    /// 夜（重ね撮り。F41）：写真で、プレビューと同じ流れのコマを受け取る出力をつなぐ
    var night = false
    /// 長時間露光（F43）：夜と同じ出力と重ねる仕組みで、コマを全部平均する
    var longExposure = false
    /// ベストショット（F44）：写真で、コマを受け取り続ける出力をつなぐ（押した前後のコマから選ぶ）
    var bestShot = false
    /// パノラマ（F45）：写真で、撮っているあいだコマを受け取る出力をつなぐ
    var panorama = false
    /// 構図のアドバイス（F47）：写真で、画面の大きさのコマを受け取る出力をつなぐ
    var coach = false
    /// 後ろのレンズ全部で同時（F55）：写真で、まとめたカメラのレンズごとの写真を出す（機種の標準の大きさ）
    var allLenses = false
    /// 連写を速く（F57）：連写を選んでいる写真で、写真の出力の responsive capture と fast capture prioritization を使う
    var fastBurst = false
    /// 超広角の顔のゆがみ補正（F57。content-aware distortion correction。対応するカメラだけで効く）
    var contentAwareDistortion = true
    /// 暗い所のビデオのノイズを減らす（F59。MovieFileOutput の録画の接続で、対応するときだけ効く）
    var lowLightNR = true
    /// 暗い所でフレームレートを自動で下げる（F59。おまかせのふつうのビデオの 30・60fps で、対応する形式だけ）
    var autoFrameRate = false
    /// シネマティックをあとからピント直しできる形で録る（F61。MovieFileOutput で録り、ピントの情報をファイルに入れる）
    var cinematicRefocus = false
    /// 内蔵マイクの録り方（F62。MovieFileOutput で録るおまかせのふつうのビデオだけ。ほかはモノラル）
    var micChannels: MicChannelMode = .mono
    /// 音をズームに合わせる（F62。ステレオ・空間オーディオのとき、対応する機種だけ）
    var audioZoom = true
    /// 顔・体・犬猫の枠（F63）：写真（ポートレート以外）・ふつうのビデオ・シネマティックで、見つけた物に枠を出す
    var subjectBoxes = false
    /// レンズを自動で切り替えない（F64）：まとめたカメラで、倍率を変えたときだけレンズを替える（暗さ・近さでは替えない）
    var lensSwitchOnlyOnZoom = false
    /// 手の形でタイマー（F65）：写真で、手を探すための小さいコマの出力をつなぐ
    var handSignal = false
}

/// 音量を上げるボタンの役（F65）。もう一方（音量を下げる・アクションボタン・カメラコントロール）はシャッターのまま
enum VolumeUpAction: String, CaseIterable, Identifiable, Sendable {
    /// シャッター（今までどおり）
    case shutter
    /// 写真とビデオを切り替える
    case toggleMode
    /// 前と後ろのカメラを切り替える
    case switchCamera

    var id: String { rawValue }

    var name: String {
        switch self {
        case .shutter: return "シャッター"
        case .toggleMode: return "写真とビデオを切り替え"
        case .switchCamera: return "前面・背面を切り替え"
        }
    }
}

/// 顔・体・犬猫の枠をいつ出すか（F63）
enum SubjectBoxesMode: String, CaseIterable, Identifiable, Sendable {
    case off
    /// プロのときだけ（既定）
    case pro
    case always

    var id: String { rawValue }

    /// 設定で選べるもの。プロを出さないあいだは「プロのときだけ」を並べない（選んでも何も起きないため。覚えている値が .pro なら「出さない」として見せる）
    static var offered: [SubjectBoxesMode] { Experimental.proOffered ? allCases : [.off, .always] }

    var name: String {
        switch self {
        case .off: return "出さない"
        case .pro: return "プロのときだけ"
        case .always: return "いつも"
        }
    }
}

/// 見つけた顔・体・犬猫（F63）
struct DetectedSubject: Sendable, Equatable {
    enum Kind: Sendable { case face, body, cat, dog }
    let kind: Kind
    /// メタデータの出力の座標（0〜1）
    let bounds: CGRect
    /// 見つけた物の番号（iOS 26。シネマティックでピントを合わせるのに使う。無ければ −1）
    let objectID: Int

    /// 枠を出す種類（AVCaptureMetadataOutput の種類。このカメラで出せるものだけを使う）
    /// https://developer.apple.com/documentation/avfoundation/avmetadataobject/objecttype
    static let objectTypes: [AVMetadataObject.ObjectType] = [.face, .humanFullBody, .humanBody, .catBody, .dogBody]

    init?(_ o: AVMetadataObject) {
        switch o.type {
        case .face: kind = .face
        case .humanFullBody, .humanBody: kind = .body
        case .catBody: kind = .cat
        case .dogBody: kind = .dog
        default: return nil
        }
        bounds = o.bounds
        objectID = o.objectID
    }
}

/// 内蔵マイクの録り方（F62）。AVCaptureDeviceInput.multichannelAudioMode（iOS 18）
/// https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/multichannelaudiomode
enum MicChannelMode: String, CaseIterable, Identifiable, Sendable {
    /// 1 チャンネル（カメラの既定）
    case mono
    case stereo
    /// 空間オーディオ（First Order Ambisonics。QuickTime のファイルには、再生の互換のためのステレオのトラックも一緒に入る。Apple の説明）
    case spatial

    var id: String { rawValue }

    var name: String {
        switch self {
        case .mono: return "モノラル"
        case .stereo: return "ステレオ"
        case .spatial: return "空間オーディオ"
        }
    }

    var mode: AVCaptureMultichannelAudioMode {
        switch self {
        case .mono: return .none
        case .stereo: return .stereo
        case .spatial: return .firstOrderAmbisonics
        }
    }
}

/// LUT・写り・前後同時の録画（1 コマずつ加工して書く録画）で、コマが落ちたときの動き（F37）
enum DropAction: String, CaseIterable, Identifiable, Sendable {
    /// 録画を止めて、そこまでを保存する
    case stop
    /// 録画中に 1 回だけ知らせて続ける。録り終えたら落ちた数も知らせる（いままでと同じ知らせ方に、録画中の 1 回を足したもの）
    case notify
    /// 知らせずに続ける
    case ignore

    var id: String { rawValue }

    var name: String {
        switch self {
        case .stop: return "録画を止める"
        case .notify: return "知らせて続ける"
        case .ignore: return "知らせずに続ける"
        }
    }
}

/// ポートレートのプレビューに、背景のボケ（粗い奥行きで計算した軽い近似）を出しているか（F19）
enum BokehPreview: Equatable, Sendable {
    /// 出していない（ポートレートでない・レンズを選んでいない・奥行きの出力をつなげない機種）
    case none
    /// 出している
    case on
    /// 奥行きが届いていないので出せない
    case noDepth
    /// 端末が熱いので止めている
    case hot
    /// 処理が重い（コマが画面に出るまでの時間が上限を超えた）のでやめた
    case slow
    /// 計算に続けて失敗したのでやめた
    case failed
}

/// 写真の縦横比（F14）。名前は「長い辺:短い辺」ではなく一般の呼び方。縦持ちでは縦長、横持ちでは横長になる。
/// センサーは 4:3 なので、4:3 以外は撮ったあとで中央を切り抜いて保存する（切り抜いた画素だけを残す。利用者の決定）
enum AspectRatio: String, CaseIterable, Identifiable {
    case r4x3 = "4:3"
    case r4x5 = "4:5"
    case r1x1 = "1:1"
    case r16x9 = "16:9"

    var id: String { rawValue }

    /// 画面に出す名前
    var label: String { rawValue }

    /// VoiceOver で読む名前（「4:3」のままだと「4 時 3 分」と読まれることがある）
    var spoken: String { rawValue.replacingOccurrences(of: ":", with: "対") }

    /// 短い辺 ÷ 長い辺
    var shortOverLong: Double {
        switch self {
        case .r4x3: return 3.0 / 4.0
        case .r4x5: return 4.0 / 5.0
        case .r1x1: return 1
        case .r16x9: return 9.0 / 16.0
        }
    }

    /// 次の比（ボタンを押すたびに 4:3 → 4:5 → 1:1 → 16:9 → 4:3）
    var next: AspectRatio {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// 縦の動画を SNS に載せたとき、アプリの文字やボタンに隠れやすい場所の目安（F18）。
/// プレビューにだけ薄く重ね、録画には入れない。値は縦 9:16 の画面に対する割合。
enum SafeZone: String, CaseIterable, Identifiable {
    case off
    case tiktok
    case shorts
    case reels

    var id: String { rawValue }

    var name: String {
        switch self {
        case .off: return "オフ"
        case .tiktok: return "TikTok"
        case .shorts: return "YouTube ショート"
        case .reels: return "Instagram リール"
        }
    }

    /// 隠れやすい帯（上・下・左・右）と、右下の縦の列（ボタンが並ぶ所）
    struct Insets {
        var top: Double
        var bottom: Double
        var left: Double
        var right: Double
        /// 右の列の幅（右の帯の内側にさらに足す）と、その列が始まる高さ（上からの割合）
        var columnWidth: Double = 0
        var columnTop: Double = 1
    }

    var insets: Insets? {
        switch self {
        case .off:
            return nil
        case .tiktok:
            // TikTok 広告ヘルプの In-Feed の型紙（720×1280）：上 160、下 440、左右 80、右の列 幅 120・下から 720
            // https://ads.tiktok.com/help/article/tiktok-auction-in-feed-ads
            return Insets(top: 160 / 1280, bottom: 440 / 1280, left: 80 / 720, right: 80 / 720,
                          columnWidth: 120 / 720, columnTop: (1280 - 720) / 1280)
        case .shorts:
            // YouTube「Universal Video Ad Safe Zones」の縦（1080×1920）：上 288、下 672、左 48、右 192
            // https://services.google.com/fh/files/misc/universalsafezones-youtube.pdf
            return Insets(top: 288 / 1920, bottom: 672 / 1920, left: 48 / 1080, right: 192 / 1080)
        case .reels:
            // 上 14%、下 35%、左右 6%。広く使われている目安で、Meta の公式ページの本文では未確認
            return Insets(top: 0.14, bottom: 0.35, left: 0.06, right: 0.06)
        }
    }
}
