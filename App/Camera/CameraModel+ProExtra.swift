import AVFoundation

// プロの追加（F33〜F36。docs/06 §3.5・design-spec §10）の、カメラ画面の状態と操作
extension CameraModel {
    // MARK: - F33 撮影の基本

    /// タイムラプスの間隔と長さをカメラに渡す（次に撮り始めるときに使う）
    func pushTimelapse() {
        engine.setTimelapse(interval: settings.timelapseInterval, length: settings.timelapseLength)
    }

    /// タイムラプスを撮っている
    var timelapseOn: Bool { settings.mode == .video && settings.videoKind == .timelapse && !host.locked }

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
        show(notice: on ? "撮る向きを固定しました" : "撮る向きの固定を外しました", seconds: 2)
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
            show(notice: "ピントの位置を読めませんでした", seconds: 2)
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
            return settings.timecodeRun + (recordStart.map { date.timeIntervalSince($0) } ?? 0)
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

    /// プロのふつうのビデオを録り終えたとき（F35）：プロキシを作り、ファイル名を付けて保存先に入れ、テイクを進める
    func finishProTake(_ url: URL, seconds: Double) async {
        let name = takeFileName(url)
        let slateName = "シーン \(settings.slate.scene)・テイク \(settings.slate.take)"
        if settings.timecode == .run { settings.timecodeRun += seconds }
        if settings.proxy {
            show(notice: "プロキシを作っています", seconds: 3)
            do {
                let p = try await ProxyMaker.make(from: url, name: name)
                show(notice: "プロキシをファイルアプリに保存しました（\(p.lastPathComponent)）", seconds: 4)
            } catch {
                // 本体のビデオは続けて保存する（プロキシだけ作れなかったことを伝える）
                recordingAlert = error.localizedDescription
            }
        }
        var assetID: String?
        var savedName = name
        do {
            switch settings.videoDestination {
            case .photos:
                assetID = try await library.saveVideo(url, location: shotLocation, filename: name)
            case .files:
                savedName = try VideoFiles.move(url, name: name).lastPathComponent
                show(notice: "ファイルアプリの「しずかカメラ」に保存しました（\(savedName)）", seconds: 5)
            }
        } catch {
            show(notice: error.localizedDescription)
            return
        }
        lastTake = TakeRecord(name: slateName, seconds: seconds, fileName: savedName, assetID: assetID)
        // 録り終えたらテイクを 1 つ進める（design-spec §10）
        settings.slate.take += 1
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
            show(notice: error.localizedDescription)
        }
    }
}
