import AVFoundation
import CoreLocation

// プロの追加（F33〜F36。docs/06 §3.5・design-spec §10）の、カメラ画面の状態と操作
extension CameraModel {
    // MARK: - F33 撮影の基本

    /// タイムラプスの間隔と長さをカメラに渡す（次に撮り始めるときに使う）
    func pushTimelapse() {
        engine.setTimelapse(interval: settings.timelapseInterval, length: settings.timelapseLength)
    }

    /// タイムラプスを撮っている
    var timelapseOn: Bool { Experimental.enabled && settings.mode == .video && settings.videoKind == .timelapse && !host.locked }

    /// タイムラプスのできあがりの長さ（秒）
    var timelapseVideoSeconds: Double { Double(timelapseFrames) / Double(VideoSpec.timelapseFps) }

    /// 撮る長さを決めているとき、終わるまでの残り（秒）
    var timelapseRemaining: Double? {
        guard settings.timelapseLength > 0, let start = recordStart else { return nil }
        return max(0, settings.timelapseLength - Date().timeIntervalSince(start))
    }

    /// 撮る向きを固定する・外す（F33。プロのあいだ）
    func setOrientationLock(_ on: Bool) {
        guard proActive else { return }
        engine.setOrientationLock(on)
        show(notice: on ? "向きを固定しました" : "向きの固定を外しました", seconds: 2)
    }

    /// 録画中に画面を暗くする（F33）
    func dimScreen() {
        guard cam.recording else { return }
        screenDimmed = true
    }

    // MARK: - F34 確認の道具

    /// ピント送り（F34）：覚えた位置へ、決めた時間で移す
    func rackFocus(slot: Int) {
        guard slot < settings.rackPositions.count, let p = settings.rackPositions[slot] else { return }
        engine.rackFocus(to: p, duration: settings.rackDuration)
    }

    /// ピント送りの位置に、今のピントを覚える
    func storeRack(slot: Int) {
        guard slot < settings.rackPositions.count else { return }
        guard let p = cam.pro.manual.lensPosition ?? exposure?.lensPosition else {
            show(notice: "フォーカスの位置を読めませんでした", seconds: 2)
            return
        }
        settings.rackPositions[slot] = p
        show(notice: "位置 \(slot + 1) に \(String(format: "%.2f", p)) を覚えました", seconds: 2)
    }

    // MARK: - F35 音と記録の情報

    /// タイムコードのコマの数え方（23.98 は 24、29.97 は 30 で数える）
    var timecodeFps: Int { cam.video?.fps ?? 30 }

    /// いまのタイムコード（秒）。通しは録り終えた長さに、録っているあいだの長さを足す
    func currentTimecodeSeconds(at date: Date) -> Double {
        switch settings.timecode {
        case .timeOfDay:
            return TimecodeMode.secondsOfDay(date)
        case .run:
            // 一時停止のあいだ（F58）は進めない
            return settings.timecodeRun + (recordStart.map { (recordPausedAt ?? date).timeIntervalSince($0) } ?? 0)
        }
    }

    /// ファイルに入れる情報（F35）：始まりのタイムコードと、設定がオンならスレート
    func recordMetadata() -> [AVMetadataItem] {
        let tc = TimecodeMode.text(seconds: currentTimecodeSeconds(at: Date()), fps: timecodeFps)
        var lines = ["TC \(tc)（\(settings.timecode.name)）"]
        var items: [AVMetadataItem] = []
        if settings.slateInFile {
            lines.insert(settings.slate.summary, at: 0)
            let title = AVMutableMetadataItem()
            title.identifier = .quickTimeMetadataTitle
            title.value = settings.slate.fileStem as NSString
            items.append(title)
        }
        let desc = AVMutableMetadataItem()
        desc.identifier = .quickTimeMetadataDescription
        desc.value = lines.joined(separator: "\n") as NSString
        items.append(desc)
        return items
    }

    /// このテイクのファイル名（拡張子つき）
    private func takeFileName(_ url: URL) -> String {
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
        switch settings.fileNaming {
        case .slate:
            return settings.slate.fileStem + "." + ext
        case .date:
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd_HHmmss"
            return f.string(from: Date()) + "." + ext
        }
    }

    /// プロのふつうのビデオを録り終えたとき（F35）：プロキシを作り、ファイル名を付けて保存先に入れ、テイクを進める。
    /// reason は録画を止めた理由（保存できなかったときの知らせの前に添える）。
    /// 保存できたかと、保存できたときの知らせに添える文（プロキシを作れなかった、など）を返す
    func finishProTake(_ url: URL, seconds: Double, reason: String?, location place: CLLocation?) async -> (saved: Bool, notes: [String]) {
        var notes: [String] = []
        let name = takeFileName(url)
        let slateName = "シーン \(settings.slate.scene)・テイク \(settings.slate.take)"
        if settings.timecode == .run { settings.timecodeRun += seconds }
        if settings.proxy {
            show(notice: "プロキシを作っています", seconds: 3)
            do {
                let p = try await ProxyMaker.make(from: url, name: name)
                show(notice: "プロキシをファイルアプリに保存しました（\(p.lastPathComponent)）", seconds: 4)
            } catch {
                // 本体のビデオは続けて保存する（プロキシだけ作れなかったことを、保存できたあとの知らせに添える。理由は記録に残した）
                notes.append("プロキシは作れませんでした。")
            }
        }
        var assetID: String?
        var savedName = name
        do {
            switch settings.videoDestination {
            case .photos:
                assetID = try await library.saveVideo(url, location: place, filename: name)
            case .files:
                savedName = try VideoFiles.move(url, name: name).lastPathComponent
                show(notice: "ファイルアプリの「Sotto」に保存しました（\(savedName)）", seconds: 5)
            }
        } catch {
            // 何をすればよいかを添える（D8）
            if settings.videoDestination == .photos {
                saveFailed(error, reason: reason)
            } else {
                // VideoFiles の文は「空き容量を確かめてください」まで書いてある
                let text = (error as? VideoFiles.FileError)?.errorDescription ?? "ファイルアプリにビデオを保存できませんでした。空き容量を確かめてください。"
                show(failure: [reason, text].compactMap { $0 }.joined())
            }
            return (false, notes)
        }
        lastTake = TakeRecord(name: slateName, seconds: seconds, fileName: savedName, assetID: assetID)
        // 録り終えたらテイクを 1 つ進める（design-spec §10）
        settings.slate.take += 1
        return (true, notes)
    }

    /// 直前のテイクを「良いテイク」にする・外す（写真アプリのお気に入りの印）
    func setGoodTake(_ on: Bool) async {
        guard var take = lastTake else { return }
        guard let id = take.assetID else {
            show(notice: "写真アプリに入れたビデオだけに印を付けられます", seconds: 3)
            return
        }
        do {
            try await library.setFavorite(id, on)
            take.good = on
            lastTake = take
        } catch {
            // 知らせの文は PhotoLibrary.SaveError が持つ（何をすればよいかも含む）
            show(failure: error.localizedDescription)
        }
    }

    // MARK: - F36 特殊なもの

    /// 割り当てたボタンの状態（オンか）
    func assignOn(_ a: AssignAction) -> Bool {
        switch a {
        case .none: return false
        case .falseColor: return settings.falseColor
        case .zebra: return settings.zebra
        case .peaking: return settings.peaking
        case .meter: return settings.histogram
        case .waveform: return settings.waveform
        case .orientationLock: return cam.pro.orientationLocked
        case .grid: return settings.grid
        }
    }

    /// 割り当てたボタンを押したとき
    func runAssign(_ a: AssignAction) {
        switch a {
        case .none: return
        case .falseColor: settings.falseColor.toggle()
        case .zebra: settings.zebra.toggle()
        case .peaking: settings.peaking.toggle()
        case .meter: settings.histogram.toggle()
        case .waveform: settings.waveform.toggle()
        case .orientationLock:
            setOrientationLock(!cam.pro.orientationLocked)
            return
        case .grid:
            settings.grid.toggle()
            return
        }
        // 確認の表示を変えたときは、解析の出力のつなぎ方を合わせる
        assistChanged()
    }

    /// いまの設定をプリセットにする
    func makePreset(name: String) -> ProPreset {
        let v = settings.video
        let m = cam.pro.manual
        return ProPreset(name: name, resolution: v.resolution.rawValue, fps: v.fps, ntsc: v.ntsc, hdr: v.hdr, log: v.log,
                         codec: settings.videoCodec.rawValue, proRes: settings.proResKind.rawValue,
                         bitrate: settings.bitrate.rawValue, stabilization: settings.stabilization.rawValue,
                         flicker: settings.flicker.rawValue, audioFormat: settings.audioFormat.rawValue,
                         audioChannels: settings.audioChannels.rawValue, audioRate: settings.audioRate,
                         desqueeze: settings.desqueeze, duration: m.duration, iso: m.iso, kelvin: m.kelvin, tint: m.tint,
                         aperture: m.aperture)
    }

    /// プリセットを当てる。記録形式と音を変え、手動の値も戻す（プリセットから選んだときだけ）
    func applyPreset(_ p: ProPreset) {
        guard !cam.recording else { return }
        if let r = VideoResolution(rawValue: p.resolution) {
            var v = VideoSpec(resolution: r, fps: p.fps, hdr: p.hdr, log: p.log)
            v.ntsc = p.ntsc
            settings.video = v
        }
        if let c = VideoCodecChoice(rawValue: p.codec) { settings.videoCodec = c }
        if let k = ProResKind(rawValue: p.proRes) { settings.proResKind = k }
        if let b = BitrateLevel(rawValue: p.bitrate) { settings.bitrate = b }
        if let s = StabilizationChoice(rawValue: p.stabilization) { settings.stabilization = s }
        if let f = FlickerChoice(rawValue: p.flicker) { settings.flicker = f }
        if let a = AudioFormatChoice(rawValue: p.audioFormat) { settings.audioFormat = a }
        if let ch = AudioChannelsChoice(rawValue: p.audioChannels) { settings.audioChannels = ch }
        if AudioRecordSettings.sampleRates.contains(p.audioRate) { settings.audioRate = p.audioRate }
        if Desqueeze.factors.contains(p.desqueeze) { settings.desqueeze = p.desqueeze }
        settings.presetSelected = p.id
        // 絞りは無音を確かめるまで Experimental.enabled のときだけ（T2。画面にも出さない）
        let duration = p.duration, iso = p.iso, kelvin = p.kelvin, tint = p.tint, aperture = Experimental.enabled ? p.aperture : nil
        // 範囲の外の値は、カメラの側で範囲に収めるか自動に戻して知らせる
        engine.setManual { m in
            m.duration = duration
            m.iso = iso
            m.kelvin = kelvin
            m.tint = kelvin == nil ? 0 : tint
            m.aperture = aperture
        }
        show(notice: "プリセット「\(p.name)」にしました", seconds: 2)
    }
}
