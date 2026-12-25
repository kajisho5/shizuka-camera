import Foundation

/// 写真の撮影方法。倍率の左のボタン（ShootStyleButton）と、プロの記録形式のシートで選ぶ
enum ShootKind: String, Identifiable {
    case single, burst, night, longExposure, bestShot, allLenses, bracket, panorama

    var id: String { rawValue }

    var name: String {
        switch self {
        case .single: return "1 枚"
        case .burst: return "連写"
        case .night: return "ナイトモード"
        case .longExposure: return "長時間露光"
        case .bestShot: return "ベストショット"
        case .allLenses: return "全レンズ"
        case .bracket: return "AE ブラケット"
        case .panorama: return "パノラマ"
        }
    }

    /// ボタンに出す短い名前（倍率の左は幅が狭い）
    var short: String {
        switch self {
        case .night: return "ナイト"
        case .longExposure: return "長時間"
        case .bestShot: return "ベスト"
        case .bracket: return "AE"
        default: return name
        }
    }

    var symbol: String {
        switch self {
        case .single: return "square"
        case .burst: return "square.stack.3d.down.right"
        case .night: return "moon"
        case .longExposure: return "timelapse"
        case .bestShot: return "star"
        case .allLenses: return "camera.aperture"
        case .bracket: return "plusminus"
        case .panorama: return "pano"
        }
    }

    /// 一覧の名前の下に添える、使い方の 1 行（折り返さないように、全角 10 文字まで）
    var hint: String? {
        switch self {
        case .single: return nil
        case .burst: return "シャッターを長押し"
        case .night: return "暗所のノイズを減らす"
        case .longExposure: return "光や水の流れを写す"
        case .bestShot: return "ぶれの少ない 1 枚を選ぶ"
        case .allLenses: return "レンズごとに 1 枚ずつ"
        case .bracket: return "明るさを変えて 3 枚"
        case .panorama: return "右へゆっくり動かす"
        }
    }

    /// 横に持ったとき、短い名前をボタンの中で回せるか（全角 2 文字まで。長いものは、横では記号にする）
    var shortTurns: Bool { short.filter { !$0.isASCII }.count <= 2 }

    /// HEIF だけの撮り方（選ぶと ProRAW・Bayer RAW を外す）
    var heifOnly: Bool {
        switch self {
        case .night, .longExposure, .bestShot, .allLenses: return true
        default: return false
        }
    }
}

extension VideoKind {
    /// ボタンに出す短い名前（倍率の左は幅が狭い）
    var short: String {
        switch self {
        case .normal: return "通常"
        case .slow: return "スロー"
        case .spatial: return "空間"
        case .cinematic: return "シネマ"
        case .timelapse: return "ラプス"
        }
    }

    /// 横に持ったとき、短い名前をボタンの中で回せるか（ShootKind.shortTurns と同じ）
    var shortTurns: Bool { short.count <= 2 }

    var symbol: String {
        switch self {
        case .normal: return "video"
        case .slow: return "slowmo"
        case .spatial: return "cube"
        case .cinematic: return "person.crop.rectangle"
        case .timelapse: return "timelapse"
        }
    }

    /// 一覧の名前の下に添える 1 行（ShootKind.hint と同じ長さまで）
    var hint: String? {
        switch self {
        case .normal: return nil
        case .slow: return "1080p・240fps"
        case .spatial: return "横に持って録る"
        case .cinematic: return "背景をぼかす"
        case .timelapse: return "間隔をあけて録る"
        }
    }
}

// MARK: - 撮影方法を選ぶ

extension CameraModel {
    /// 撮影方法・ビデオの種類を、倍率の左のボタンで選ぶか（案1。2026-12-24）。
    /// プロではその場所に LUT のボタンがあるので、記録形式のシートで選ぶ
    var stylePicksOnScreen: Bool { !proActive && settings.mode != .document }

    /// いまの撮影方法
    var shootKind: ShootKind {
        if panoramaOn { return .panorama }
        if nightOn { return .night }
        if longExposureOn { return .longExposure }
        if bestShotOn { return .bestShot }
        if allLensesWanted { return .allLenses }
        if Experimental.enabled && !SilentFallback.framesOnly && proActive && settings.bracket { return .bracket }
        return settings.burst ? .burst : .single
    }

    /// 画面に出す撮影方法。選べないあいだは、選んであるものではなく、いま撮る 1 枚を出す
    var shootShown: ShootKind { shootFixed == nil ? shootKind : .single }

    /// 一覧に並べる撮影方法。機種やロック中の拡張で使えないものは出さない（F13）。いまのカメラで使えないだけのものは出す（shootOffReason）
    var shootKinds: [ShootKind] {
        var list: [ShootKind] = [.single, .burst]
        // 夜・長時間露光・ベストショット（プレビューのコマから作る）：カーネルを読めた機種で、ロック中の拡張以外
        // （拡張は使えるメモリが少ないので、読みに行かないように先に見る。Warmup と同じ）
        if !host.locked && NightKernels.shared != nil { list += [.night, .longExposure, .bestShot] }
        // 全レンズ（F55）：背面のまとめたカメラがあり、おまかせ（プロはレンズ 1 本で撮る）のとき
        if Experimental.enabled && cam.allLensesAvailable && !settings.front && !proActive && !host.locked { list.append(.allLenses) }
        // AE ブラケット（F27）：プロの写真で、この構成で 3 枚以上撮れるとき
        if Experimental.enabled && !SilentFallback.framesOnly && cam.pro.lens != nil
            && (cam.pro.bracketMax >= CaptureEngine.bracketStops.count || (settings.bracket && proActive)) { list.append(.bracket) }
        if !host.locked { list.append(.panorama) }
        return list
    }

    /// その撮影方法を、いま選べない理由。選べるときは nil
    func shootOffReason(_ kind: ShootKind) -> String? {
        // パノラマ（F45）は、動かす向きの決まりが後ろのカメラの向きで作ってある（C10）
        if kind == .panorama && settings.front { return "背面カメラで使えます" }
        return nil
    }

    /// 撮影方法を選べず 1 枚ずつ撮るとき、そうさせているものの名前。選べるときは nil
    var shootFixed: String? {
        if panoramaOn { return nil }
        if filmActive { return "フィルム" }
        if portraitOn { return "ポートレート" }
        if dualPhotoOn { return "同時撮影" }
        return nil
    }

    /// 撮影方法を替える。いっしょに使えないので外した形式があれば、その知らせを返す（黙って外さない。A4）
    func setShoot(_ kind: ShootKind) -> String? {
        // 前面カメラで休ませているパノラマは、同じ行を選び直したときも外す（背面に戻ってもパノラマにしない）
        guard settings.mode == .photo, kind != shootKind || (settings.panorama && !panoramaOn),
              shootFixed == nil, shootOffReason(kind) == nil,
              !cam.recording, !collecting, !bestShotBusy, burstCount == nil else { return nil }
        // 数えているタイマーは、前の撮影方法のためのもの
        cancelCountdown()
        // 前面カメラで休ませている ProRAW も外れるので、選んであるかで見る
        let raw = settings.raw ? "ProRAW" : bayerWanted ? "Bayer RAW" : nil
        settings.burst = kind == .burst
        settings.bracket = kind == .bracket
        settings.longExposure = kind == .longExposure
        settings.bestShot = kind == .bestShot
        settings.allLenses = kind == .allLenses
        settings.night = kind == .night
        if kind.heifOnly {
            settings.raw = false
            settings.proBayer = false
        }
        // パノラマ（B1）は、入るのも出るのも専用の道で
        if kind == .panorama { setPanorama() } else { clearPanorama() }
        guard kind.heifOnly, let raw else { return nil }
        return "\(kind.name)は HEIF だけなので、\(raw) を外しました"
    }

    /// ビデオの種類（通常・スロー・空間ビデオなど）のうち、この機種で使えるもの（F13）
    var videoKinds: [VideoKind] {
        var list: [VideoKind] = [.normal]
        if cam.slowAvailable { list.append(.slow) }
        // タイムラプスは確認用のビルドだけ
        if !host.locked && Experimental.enabled { list.append(.timelapse) }
        if cam.spatialAvailable { list.append(.spatial) }
        if cam.cinematicAvailable && !host.locked { list.append(.cinematic) }
        // 選んでいる種類は、いつでも出す（選択中が一覧に無い、という形にしない）
        if !list.contains(settings.videoKind) { list.append(settings.videoKind) }
        return list
    }

    /// ビデオの種類を選べず、通常で録るとき、そうさせているものの名前。選べるときは nil
    var videoKindFixed: String? { settings.mode == .video && settings.dual && dualAvailable ? "同時撮影" : nil }
}

// MARK: - いま使えないボタンの理由（案2。2026-12-24）

/// 使えないボタンは消さずに薄くして残し、理由を出す。機種が対応していないものだけを出さない（F13）
extension CameraModel {
    /// 「同時」を出すか。ロック中の拡張では出さない
    var showsDual: Bool { DualCamera.isSupported && !host.locked && settings.mode != .document }

    /// 「同時」をいま使えない理由。使えるときは nil
    var dualOffReason: String? {
        guard showsDual, !dualAvailable else { return nil }
        if settings.mode == .video { return "通常のビデオで使えます" }
        return portraitOn ? "ポートレートでは使えません" : "パノラマでは使えません"
    }

    /// 「ライト」を出すか
    var showsTorch: Bool { cam.torchSupported && settings.mode != .document }

    /// 「ライト」をいま使えない理由。使えるときは nil
    var torchOffReason: String? {
        if dualRunning { return "同時撮影では使えません" }
        guard !cam.torchAvailable else { return nil }
        // カメラが動き出すまでは、選んである側で決める（前面カメラで、薄い・濃いがちらつかないように）
        guard cam.running else { return settings.front ? "背面カメラで使えます" : nil }
        return cam.front ? "背面カメラで使えます" : "いまは使えません"
    }

    /// タイマーをいま使えない理由。使えるときは nil。パノラマ（F45）は押してから動かして撮るので、タイマーを使わない
    var timerOffReason: String? { panoramaOn ? "パノラマでは使えません" : nil }

    /// 縦横比（F14）をいま選べない理由。選べるとき・写真でないときは nil
    var aspectOffReason: String? {
        guard settings.mode == .photo, !showsAspect else { return nil }
        if panoramaOn { return "パノラマの幅は、動かした分で決まります" }
        return "\(rawOn ? "ProRAW" : "Bayer RAW") の縦横比は 4:3 だけです"
    }

    /// カメラの切り替えをいま使えない理由。使えるときは nil
    var flipOffReason: String? {
        if quadRunning { return "使うカメラは、左上の記録形式のボタンで選べます" }
        if settings.mode == .video, settings.videoKind == .slow || settings.videoKind == .spatial {
            return "\(settings.videoKind.kindName)は、背面カメラだけで録れます"
        }
        // ポートレート・シネマティックで、反対側のカメラが使えない（D3）
        guard !cam.flipAvailable else { return nil }
        let side = cam.front ? "前面" : "背面"
        return settings.mode == .video ? "この機種の\(VideoKind.cinematic.kindName)は、\(side)カメラだけで録れます"
                                       : "この機種のポートレートは、\(side)カメラだけで撮れます"
    }
}
