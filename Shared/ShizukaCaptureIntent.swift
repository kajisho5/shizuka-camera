import AppIntents

/// ロック画面・コントロールセンター・カメラコントロールから、Sotto を開く（F10）。
/// Apple の決まりで、アプリ・コントロール（ウィジェットの拡張）・ロック中の拡張の 3 つすべてに入れる。
/// https://developer.apple.com/documentation/appintents/cameracaptureintent
struct ShizukaCaptureIntent: CameraCaptureIntent {
    typealias AppContext = CaptureContext

    static let title: LocalizedStringResource = "Sotto で撮る"
    static let description = IntentDescription("ロックを外さずに、音の出ないカメラを開きます。")

    @MainActor
    func perform() async throws -> some IntentResult {
        // 開く先はカメラ画面そのもの（起動したら最初にカメラ画面が出る）なので、ここでする事はない
        .result()
    }
}

/// アプリからロック中の拡張へ渡す設定（4KB まで。CameraCaptureIntent.appContext）。
/// ロック中の拡張はアプリの設定（UserDefaults）を読めないので、アプリが設定を変えるたびに書き直す。
struct CaptureContext: Codable, Sendable, Equatable {
    var mode: String
    var front: Bool
    var zoom: Double
    var timer: Int
    var grid: Bool
    var level: Bool
    var haptic: Bool
    var dim: Bool
    var photoResolution: Int
    var videoResolution: String
    var videoFps: Int
    var videoHDR: Bool
    /// SNS の目安（F18）。F32 からは guideFrame の写し（前のアプリの拡張でも読めるように残す）
    var safeZone: String
    var docAuto: Bool
    // 後から足した項目。前のアプリが渡した設定にも無いので省略できる形にする
    var aspect: String?
    var raw: Bool?
    var burst: Bool?
    /// 後から足した項目（F13・F17）
    var videoLog: Bool?
    var videoKind: String?
    var mic: String?
    /// 音楽を止めずに録画（F50）
    var mixAudio: Bool?
    /// 風の音を減らす（F52）
    var windNoise: Bool?
    /// LUT（F15）。ロック中は内蔵の LUT だけ読める（読み込んだ LUT はアプリの中にあるため）
    var lut: String?
    var lutStrength: Double?
    /// 前後同時撮影（F16）
    var dual: Bool?
    var dualCorner: String?
    /// 写り（F19）：選んでいる本体・レンズと、それぞれの強さ。内蔵の写りなので、ロック中の拡張でも当てられる
    var lookBody: String?
    var lookLens: String?
    var lookBodyStrength: Double?
    var lookLensStrength: Double?
    /// 日付の写し込み（F20）
    var eraDate: Bool?
    /// 構図の線と枠（F32）：線の種類（GuideLine）、枠の種類（GuideFrame。SNS の目安を含む）、三角とらせんの向き
    var guideLine: String?
    var guideFrame: String?
    var triangleTurn: Int?
    var spiralTurn: Int?
    /// 撮影の決まり（F37）：前のカメラを鏡のまま保存・レンズの歪み補正・録画を始めたら色を固定・コマが落ちたときの動き（DropAction）
    var mirrorFront: Bool?
    var distortionCorrection: Bool?
    var lockWBOnRecord: Bool?
    var dropAction: String?
    /// レンズの汚れを知らせる（F38）
    var smudgeNotice: Bool?
    /// 録画中に写真を自動で撮る間隔（F42。秒、0 はしない）
    var autoStill: Double?
    /// 構図の線の色・濃さ（%）・セーフエリアの大きさ（%）（F32）と、数値を表示（ロック画面でもアプリと同じに見せる）
    var guideColor: String?
    var guideOpacity: Int?
    var safeArea: Int?
    var numbers: Bool?
}
