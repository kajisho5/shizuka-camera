import Foundation

// 設定の組み直し（docs/07 の B6・A18・A19。2026-12-14）
// 設定の画面・行・「いま出すか」を 1 か所に書く。画面の行も検索も、ここから作る（名前と出す条件が食い違わないように）。

/// 設定の中の画面
enum SettingsPage: String, CaseIterable {
    /// 設定の最初の画面
    case root
    case video, sound, display, controls, storage
    /// 構図の線と枠（S-12）と、その先の線の一覧・枠の一覧
    case guide, guideLines, guideFrames
    case lut, looks, about, notice

    var title: String {
        switch self {
        case .root: return "設定"
        case .video: return "ビデオ"
        case .sound: return "音"
        case .display: return "画面の表示"
        case .controls: return "ボタンと操作"
        case .storage: return "保存先"
        case .guide: return "グリッドと枠"
        case .guideLines: return "グリッドの種類"
        case .guideFrames: return "枠と SNS の目安"
        case .lut: return "LUT"
        case .looks: return "写りの一覧"
        case .about: return "このアプリについて"
        case .notice: return "使うときの注意"
        }
    }

    /// 検索の結果に出す場所（「画面の表示 › 構図の線と枠」）
    var path: String {
        switch self {
        case .root: return "設定の最初の画面"
        case .guide: return "\(SettingsPage.display.title) › \(title)"
        case .guideLines, .guideFrames: return "\(SettingsPage.display.title) › \(SettingsPage.guide.title) › \(title)"
        case .notice: return "\(SettingsPage.about.title) › \(title)"
        default: return title
        }
    }

    /// 検索で、画面そのものを探すときの言葉
    var keywords: [String] {
        switch self {
        case .video: return ["録画", "動画", "ムービー"]
        case .sound: return ["録音", "マイク", "オーディオ"]
        case .display: return ["表示", "プレビュー"]
        case .controls: return ["操作", "ボタン"]
        case .storage: return ["保存", "記録先", "場所"]
        case .guide: return ["グリッド", "構図の線", "ガイド"]
        case .guideLines: return ["構図の線", "グリッド"]
        case .guideFrames: return ["枠", "SNS", "セーフエリア"]
        case .lut: return ["ラット", "色", "読み込む"]
        case .looks: return Experimental.enabled ? ["写り", "フィルム", "年代", "レンズ"] : ["写り", "年代", "レンズ"]
        case .about: return ["バージョン", "サポート", "プライバシー"]
        case .notice: return ["注意"]
        case .root: return []
        }
    }
}

/// 設定の 1 行。名前（title）・検索の言葉（keywords）・置いてある画面（page）を持つ
enum SettingsRow: String, CaseIterable {
    // 最初の画面
    case proMode, photoResolution, mirrorFront, contentAware, distortion
    case haptic, dim, reset, proTest
    // ビデオ
    case lockWB, dropAction, lowLightNR, autoFrameRate, autoStill
    case fileNaming, proxy, timecode, slateInFile
    // 音
    case mic, micChannels, audioZoom, windNoise, mixAudio
    case audioFormat, audioChannels, audioRate, audioMeter, audioReference
    // 画面の表示
    case numbers, level, subjectBoxes, compositionCoach, smudge
    case peakingColor, zebraLevel, falseColorLegend
    // 構図の線と枠
    case guideShow, guideColor, guideOpacity
    // ボタンと操作
    case volumeUp, handTimer, lensAuto, controlAssignment, assign1, assign2, assign3
    // 保存先
    case location, album, videoDestination, externalStorage
    // このアプリについて
    case support, privacy, version

    /// 行の名前。おまかせはやさしい言葉、プロはカメラ用語（docs/07 の用語の表）
    func title(pro: Bool) -> String {
        switch self {
        case .proMode: return "撮り方"
        case .photoResolution: return Experimental.naming("写真の解像度（おまかせ）", "写真の解像度")
        case .mirrorFront: return "前面カメラを左右反転"
        case .contentAware: return "顔のゆがみ補正"
        case .distortion: return "レンズのゆがみ補正"
        case .haptic: return "振動"
        case .dim: return "画面を一瞬暗くする"
        case .reset: return "設定をリセット"
        case .proTest: return "プロの試験（P1〜P5）"
        case .lockWB: return "録画中はホワイトバランスを固定"
        case .dropAction: return "コマ落ちしたとき"
        case .lowLightNR: return "暗い場所のノイズを減らす"
        case .autoFrameRate: return "フレームレートを自動調整"
        case .autoStill: return "録画中に写真を自動で撮る"
        case .fileNaming: return "ファイル名の付け方"
        case .proxy: return "プロキシを作る"
        case .timecode: return "タイムコード"
        case .slateInFile: return "スレートを記録に入れる"
        case .micChannels: return "内蔵マイクの録り方"
        case .audioZoom: return "音をズームに合わせる"
        case .windNoise: return "風切り音を低減"
        case .mic: return "マイク"
        case .mixAudio: return "音楽を止めずに録画"
        case .audioFormat: return "音の形式"
        case .audioChannels: return "チャンネル"
        case .audioRate: return "サンプルレート"
        case .audioMeter: return "メーター"
        case .audioReference: return "メーターの基準"
        case .numbers: return "ISO などの数値を表示"
        case .level: return "水準器"
        case .subjectBoxes: return "顔・体・犬猫の枠"
        case .compositionCoach: return "構図のアドバイス"
        case .smudge: return "レンズの汚れを知らせる"
        case .peakingColor: return "フォーカスピーキングの色"
        case .zebraLevel: return "ゼブラを出す明るさ"
        case .falseColorLegend: return "フォルスカラーの凡例"
        case .guideShow: return "グリッドを表示"
        case .guideColor: return "線の色"
        case .guideOpacity: return "線の濃さ"
        case .volumeUp: return "音量を上げるボタン"
        case .handTimer: return "手のひらでタイマー"
        case .lensAuto: return "レンズを自動で切り替える"
        case .controlAssignment: return "カメラコントロール"
        case .assign1: return "ファンクションボタン 1"
        case .assign2: return "ファンクションボタン 2"
        case .assign3: return "ファンクションボタン 3"
        case .location: return "撮影場所を記録"
        case .album: return "写真とビデオの保存先"
        case .videoDestination: return "ビデオの保存先"
        case .externalStorage: return "外部ストレージ"
        case .support: return "サポート・お問い合わせ"
        case .privacy: return "プライバシーポリシー"
        case .version: return "バージョン"
        }
    }

    /// 検索で、名前のほかに当てる言葉（前の名前・別の言い方）
    var keywords: [String] {
        switch self {
        case .proMode: return ["おまかせ", "プロ", "Pro", "モード"]
        case .photoResolution: return ["12MP", "24MP", "48MP", "画素", "大きさ"]
        case .mirrorFront: return ["自撮り", "前のカメラを鏡のまま保存", "鏡", "ミラー", "前のカメラ", "インカメラ"]
        case .contentAware: return ["顔", "超広角"]
        case .distortion: return ["歪み", "ゆがみ"]
        case .haptic: return ["撮れたときの合図", "バイブ", "ハプティック"]
        case .dim: return ["撮れたときの合図", "明滅", "フラッシュ"]
        case .reset: return ["リセット", "初期化", "最初に戻す"]
        case .proTest: return ["確認用", "試験"]
        case .lockWB: return ["録画を始めたら色を固定", "ホワイトバランス", "WB", "色"]
        case .dropAction: return ["処理が追いつかないとき", "コマが落ちたとき", "コマ落ち", "ドロップ"]
        case .lowLightNR: return ["ノイズ", "暗い"]
        case .autoFrameRate: return ["fps", "フレームレート", "暗い"]
        case .autoStill: return ["自動", "静止画", "インターバル"]
        case .fileNaming: return ["ファイル名"]
        case .proxy: return ["プロキシ・メディア", "Proxy"]
        case .timecode: return ["TC", "通し"]
        case .slateInFile: return ["スレート", "シーン", "テイク"]
        case .micChannels: return ["モノラル", "ステレオ", "空間オーディオ"]
        case .audioZoom: return ["ズーム", "オーディオズーム"]
        case .windNoise: return ["風", "ウインド"]
        case .mic: return ["外付け", "ピンマイク", "AirPods", "USB"]
        case .mixAudio: return ["音楽", "BGM", "ミックス"]
        case .audioFormat: return ["形式", "AAC", "PCM", "リニア PCM"]
        case .audioChannels: return ["モノラル", "ステレオ"]
        case .audioRate: return ["kHz", "48", "44.1"]
        case .audioMeter: return ["VU", "PPM", "レベル"]
        case .audioReference: return ["dBFS", "基準"]
        case .numbers: return ["数値を表示", "数値", "ISO", "シャッター速度"]
        case .level: return ["水平", "傾き"]
        case .subjectBoxes: return ["顔と体の枠", "顔", "体", "犬", "猫", "被写体"]
        case .compositionCoach: return ["助言", "アドバイス"]
        case .smudge: return ["汚れ", "レンズ"]
        case .peakingColor: return ["ピーキング", "ピントの縁取り"]
        case .zebraLevel: return ["ゼブラ", "白とび", "縞"]
        case .falseColorLegend: return ["偽色", "フォルスカラー"]
        case .guideShow: return ["グリッド", "構図の線"]
        case .guideColor: return ["構図の線", "色"]
        case .guideOpacity: return ["構図の線", "濃さ", "不透明度"]
        case .volumeUp: return ["音量ボタン", "ボリューム"]
        case .handTimer: return ["手のひら", "ジェスチャー", "タイマー"]
        case .lensAuto: return ["レンズを自動で切り替えない", "マクロ", "レンズの切替"]
        case .controlAssignment: return ["割り当て", "Camera Control"]
        case .assign1, .assign2, .assign3: return ["割り当てるボタン", "ボタン", "近道", "Fn"]
        case .location: return ["位置情報", "GPS", "場所"]
        case .album: return ["写真アプリ", "アルバム"]
        case .videoDestination: return ["ファイルアプリ", "写真アプリ", "記録先"]
        case .externalStorage: return ["SSD", "USB", "ProRes", "記録先"]
        case .support: return ["問い合わせ", "ヘルプ"]
        case .privacy: return ["個人情報"]
        case .version: return ["ビルド"]
        }
    }

    /// その行を置いてある画面
    var page: SettingsPage {
        switch self {
        case .proMode, .photoResolution, .mirrorFront, .contentAware, .distortion, .haptic, .dim, .reset, .proTest:
            return .root
        case .lockWB, .dropAction, .lowLightNR, .autoFrameRate, .autoStill, .fileNaming, .proxy, .timecode, .slateInFile:
            return .video
        case .mic, .micChannels, .audioZoom, .windNoise, .mixAudio, .audioFormat, .audioChannels, .audioRate, .audioMeter, .audioReference:
            return .sound
        case .numbers, .level, .subjectBoxes, .compositionCoach, .smudge, .peakingColor, .zebraLevel, .falseColorLegend:
            return .display
        case .guideShow, .guideColor, .guideOpacity:
            return .guide
        case .volumeUp, .handTimer, .lensAuto, .controlAssignment, .assign1, .assign2, .assign3:
            return .controls
        case .location, .album, .videoDestination, .externalStorage:
            return .storage
        case .support, .privacy, .version:
            return .about
        }
    }
}

/// いまの撮り方・機種・状態。行を出すかどうかは、画面も検索もここで決める（A19：効かない行は出さない）
struct SettingsContext {
    /// 撮り方がプロ
    var pro = false
    /// 写真の解像度を選べる（機種が 2 つ以上に対応）
    var photoChoices = false
    var controlsSupported = false
    var distortionSupported = false
    var contentAwareSupported = false
    var lowLightNRSupported = false
    /// 内蔵マイクの録り方を選べる（モノラルだけではない）
    var micChoices = false
    /// 内蔵マイクの録り方がモノラル以外
    var micWide = false
    var audioZoomSupported = false
    var autoFrameRateSupported = false
    var lensSwitchSupported = false
    var smudgeSupported = false
    var recording = false
    /// 撮り方を変えられる（ロック中の拡張では変えられない）
    var canSetPro = false
    /// 設定を最初に戻せる（ロック中の拡張では戻せない）
    var canReset = false
    /// プロの試験（確認用のビルドだけ）
    var hasProTest = false
    /// カメラにつながっている（マイクと外部ストレージの行を出せる）
    var hasCamera = false

    func shows(_ row: SettingsRow) -> Bool {
        switch row {
        case .proMode: return canSetPro
        // おまかせだけで効く行（プロでは記録形式のボタンで選ぶ・いつも出る・使わない）
        case .photoResolution: return !pro && photoChoices
        case .numbers: return !pro
        case .autoFrameRate: return !pro && autoFrameRateSupported
        case .micChannels: return !pro && micChoices
        case .audioZoom: return !pro && micChoices && audioZoomSupported && micWide
        // プロだけの行
        case .fileNaming, .proxy, .timecode, .slateInFile, .videoDestination,
             .peakingColor, .zebraLevel, .falseColorLegend, .assign1, .assign2, .assign3:
            return pro
        case .controlAssignment: return pro && controlsSupported
        // 音の形式などは、無音を確かめるまで確認用のビルドだけ（記録形式のシートの「音」と同じ）
        case .audioFormat, .audioChannels, .audioRate, .audioMeter, .audioReference:
            return pro && Experimental.enabled
        // 機種による行
        case .contentAware: return contentAwareSupported
        case .distortion: return distortionSupported
        case .lowLightNR: return lowLightNRSupported
        case .lensAuto: return lensSwitchSupported
        case .smudge: return smudgeSupported
        case .reset: return canReset
        case .proTest: return hasProTest
        case .mic: return hasCamera
        case .externalStorage: return pro && hasCamera
        default: return true
        }
    }

    func shows(_ page: SettingsPage) -> Bool {
        switch page {
        case .root: return false
        case .lut: return pro
        default: return true
        }
    }
}

/// 検索に出す 1 件
struct SettingsEntry: Identifiable {
    let id: String
    let title: String
    let keywords: [String]
    let page: SettingsPage

    func matches(_ query: String) -> Bool {
        title.localizedStandardContains(query) || keywords.contains { $0.localizedStandardContains(query) }
    }
}

extension SettingsContext {
    /// いま出している行と画面の一覧（検索のもと）。構図の線と枠は、1 つずつの名前でも探せる
    var entries: [SettingsEntry] {
        var list = SettingsRow.allCases.filter { shows($0) }.map {
            SettingsEntry(id: $0.rawValue, title: $0.title(pro: pro), keywords: $0.keywords, page: $0.page)
        }
        list += SettingsPage.allCases.filter { shows($0) }.map {
            SettingsEntry(id: "page.\($0.rawValue)", title: $0.title, keywords: $0.keywords, page: $0)
        }
        list += GuideLine.allCases.map {
            SettingsEntry(id: "line.\($0.rawValue)", title: $0.name, keywords: ["構図の線", $0.detail], page: .guideLines)
        }
        list += (GuideFrame.shapes + GuideFrame.social).filter { $0 != .off }.map {
            SettingsEntry(id: "frame.\($0.rawValue)", title: $0.name, keywords: [$0.isSocial ? "SNS の目安" : "枠", $0.detail], page: .guideFrames)
        }
        return list
    }

    func search(_ query: String) -> [SettingsEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return entries.filter { $0.matches(q) }
    }
}
