import SwiftUI

// プロの追加 F33（撮影の基本）・F36（全面 4:3）の記録形式（design-spec §10 の S-03-video-pro・S-03-timelapse）。
// 機種と記録形式が録れないものは出さない（F13）。部品は小さく分ける（型の確認が終わらなくなるのを避ける）
extension FormatSheet {
    // MARK: - プロのビデオ

    var proVideoForm: some View {
        Form {
            videoKindSection
            // 平成デジカメ風・ガラケー風（F20）は 1080p の 24／30fps・SDR で録る。おまかせのシートと同じく理由を出す（B11）
            if model.eraSmallActive, let name = model.lookSelection.body?.name {
                Section {
                    EmptyView()
                } footer: {
                    Text("\(name)のあいだは 1080p・SDR の HEVC で記録し、見た目だけを当時の画質にします。24・30fps だけです。ほかの写りにすると、選んでいた形式に戻ります。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            ProResolutionSection(sheet: self)
            ProFrameRateSection(sheet: self)
            // 形式・ビットレート・手ぶれ補正の強さ・フリッカー低減・音の形式は、無音を確かめるまで Experimental.enabled のときだけ（A1）
            if Experimental.enabled {
                ProCodecSection(model: model, settings: settings, current: current)
            }
            if !model.eraSmallActive {
                ProColorSection(sheet: self)
            }
            DesqueezeSection(settings: settings)
            if Experimental.enabled {
                ProBitrateSection(model: model, settings: settings)
                ProStabilizationSection(model: model, settings: settings)
                ProFlickerSection(model: model, settings: settings)
            }
            micSection
            if Experimental.enabled {
                // 音（F35。S-03-audio）
                Section {
                    NavigationLink {
                        AudioSettingsScreen(model: model, settings: settings)
                    } label: {
                        LabeledContent("音", value: "\(settings.audioFormat.name)・\(AudioRecordSettings.rateText(settings.audioRate))")
                    }
                }
            }
            destinationSection
            proStorageSection
        }
        .toolbar {
            // プリセット（F36。S-03-preset）
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink("プリセット") {
                    PresetListScreen(model: model, settings: settings)
                }
            }
        }
    }

    // MARK: - タイムラプス

    var timelapseForm: some View {
        Form {
            videoKindSection
            Section {
                // タイムラプスの解像度は、ふつうのビデオとは別に覚える（T10）
                ForEach(cam.videoOptions, id: \.self) { s in
                    row(title: s.resolution.rawValue,
                        detail: "\(s.resolution.width) × \(s.resolution.height)・\(VideoSpec.timelapseFps)fps で書き出し",
                        selected: current.resolution == s.resolution) {
                        settings.timelapseResolution = s.resolution
                    }
                }
            } header: {
                Text("解像度")
            }
            TimelapseIntervalSection(settings: settings)
        }
    }
}

/// 解像度（全面 4:3 を含む）
private struct ProResolutionSection: View {
    let sheet: FormatSheet

    private var resolutions: [VideoResolution] {
        // オープンゲートは無音を確かめるまで Experimental.enabled のときだけ（A1）
        VideoResolution.allCases.filter { r in
            (Experimental.enabled || r != .openGate) && (!sheet.model.eraSmallActive || r == .hd)
                && sheet.cam.videoOptions.contains { $0.resolution == r }
        }
    }

    var body: some View {
        Section {
            Picker("解像度", selection: Binding(get: { sheet.current.resolution }, set: { sheet.choose(resolution: $0) })) {
                ForEach(resolutions) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            Text("解像度")
        } footer: {
            if sheet.current.resolution == .openGate {
                Text("オープンゲートは、センサーの全体を 4:3 で記録します。あとから縦にも横にも切り出せます。SDR だけです。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// フレームレート（23.98・25・29.97・48・50・59.94・100 を含む。この解像度・色で録れるものだけ）
private struct ProFrameRateSection: View {
    let sheet: FormatSheet

    private struct Rate: Hashable {
        let fps: Int
        let ntsc: Bool
    }

    private var rates: [Rate] {
        let cur = sheet.current
        return VideoSpec.proFrameRates.map { Rate(fps: $0.fps, ntsc: $0.ntsc) }.filter { r in
            sheet.cam.videoOptions.contains { $0.resolution == cur.resolution && $0.log == cur.log && $0.fps == r.fps && $0.ntsc == r.ntsc }
                && (!sheet.model.eraSmallActive || r.fps == 24 || r.fps == 30)
                // LUT・写りを当てて録るあいだは、録れる値だけ（T4）
                && (!sheet.sdrOnly || CameraModel.writerFrameRates.contains(r.fps))
        }
    }

    var body: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(rates, id: \.self) { r in
                    RateChip(text: VideoSpec.rateText(fps: r.fps, ntsc: r.ntsc),
                             selected: sheet.current.fps == r.fps && sheet.current.ntsc == r.ntsc) {
                        sheet.choose(fps: r.fps, ntsc: r.ntsc)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("フレームレート")
        } footer: {
            Text((sheet.writerRatesNote.map { $0 + "\n" } ?? "") + "23.98・29.97・59.94 は、テレビ放送に合わせた値です。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// フレームレートの 1 つ（押すと選ぶ）
private struct RateChip: View {
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.callout.monospacedDigit().weight(selected ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(text) fps")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 色（SDR・HDR・Log）。録れるものだけ
private struct ProColorSection: View {
    let sheet: FormatSheet

    private enum Tone: Hashable { case sdr, hdr, log }

    private var tones: [Tone] {
        let cur = sheet.current
        var list: [Tone] = [.sdr]
        // 写り・LUT を当てて録るあいだは SDR だけ（B12）
        let hdrOK = sheet.model.proCodec == .hevc && !sheet.sdrOnly
            && sheet.cam.videoOptions.contains { $0.resolution == cur.resolution && $0.hdr && !$0.log }
        if hdrOK { list.append(.hdr) }
        if sheet.cam.videoOptions.contains(where: { $0.resolution == cur.resolution && $0.log }) { list.append(.log) }
        return list
    }

    private var selection: Binding<Tone> {
        Binding(get: {
            sheet.current.log ? .log : (sheet.current.hdr ? .hdr : .sdr)
        }, set: { t in
            switch t {
            case .sdr: sheet.choose(hdr: false, log: false)
            case .hdr:
                sheet.choose(hdr: true, log: false)
            case .log:
                sheet.choose(log: true)
            }
        })
    }

    var body: some View {
        if tones.count > 1 {
            Section {
                Picker("色", selection: selection) {
                    ForEach(tones, id: \.self) { t in
                        switch t {
                        case .sdr: Text("SDR").tag(t)
                        case .hdr: Text("HDR").tag(t)
                        case .log: Text("Log").tag(t)
                        }
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("色")
            } footer: {
                Text(sheet.current.log
                     ? "Log は ProRes で記録します（Apple Log）。色は編集アプリで仕上げる前提の淡い色になります。写りは使えません。LUT は表示だけに当てられます。"
                     : sheet.sdrOnly ? "写り・LUT を当てているあいだは SDR で録ります。" : "HDR は HEVC だけです（HLG）。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// 形式（HEVC・H.264・ProRes）と ProRes の種類
private struct ProCodecSection: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    let current: VideoSpec

    private var codecs: [VideoCodecChoice] { model.cam.pro.codecs }
    private var kinds: [ProResKind] { model.cam.pro.proResKinds }
    private var usesProRes: Bool { !model.lutRecordsHEVC && (current.log || model.cam.pro.codec == .prores) }

    var body: some View {
        if model.lutRecordsHEVC {
            // LUT を当てる録画は HEVC で書く。選んだ形式は覚えたまま、LUT をやめたら戻る（T3）
            Section {
                LabeledContent("形式", value: "HEVC")
            } header: {
                Text("形式")
            } footer: {
                Text("LUT のあいだは HEVC で録ります")
                    .foregroundStyle(Theme.secondaryText)
            }
        } else if !current.log && codecs.count > 1 {
            Section {
                Picker("形式", selection: Binding(get: { model.cam.pro.codec ?? settings.videoCodec }, set: { settings.videoCodec = $0 })) {
                    ForEach(codecs) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("形式")
            } footer: {
                Text("H.264 は古い機器でも再生しやすい形式です。ProRes は 4K 30・1080p 60 までで、ファイルがとても大きくなります。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        if usesProRes && kinds.count > 1 {
            Section {
                Picker("ProRes の種類", selection: Binding(get: { model.cam.pro.proResKind ?? settings.proResKind }, set: { settings.proResKind = $0 })) {
                    ForEach(kinds) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("ProRes の種類")
            } footer: {
                Text("422 HQ がいちばん高画質で、Proxy がいちばん小さくなります。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// ビットレート（HEVC・H.264 で、記録の設定が受け付けるときだけ）
private struct ProBitrateSection: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings

    var body: some View {
        if model.cam.pro.bitrateSettable {
            Section {
                Picker("ビットレート", selection: Binding(get: { model.cam.pro.bitrate ?? settings.bitrate }, set: { settings.bitrate = $0 })) {
                    ForEach(BitrateLevel.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("ビットレート")
            } footer: {
                if let text = model.remainingText {
                    Text("高いほど細部がきれいに残り、ファイルが大きくなります。\(text)。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }
}

/// 手ぶれ補正の強さ（このフォーマットで使えるものだけ）
private struct ProStabilizationSection: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings

    var body: some View {
        let list = model.cam.pro.stabilizations
        if list.count > 1 {
            Section {
                Picker("手ぶれ補正", selection: Binding(get: { model.cam.pro.stabilization ?? settings.stabilization }, set: { settings.stabilization = $0 })) {
                    ForEach(list) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("手ぶれ補正")
            } footer: {
                Text("強くするほど画が少し狭くなり、プレビューが遅れて見えます。三脚に載せるときはオフにします。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// ちらつき防止（電源の周波数に合わせてシャッター速度を決める）
private struct ProFlickerSection: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings

    private var note: String {
        if settings.flicker == .off {
            return "蛍光灯や LED の明かりで画面がちらつくときに使います。東日本は 50Hz、西日本は 60Hz です。"
        }
        if let d = model.cam.pro.flickerDuration {
            return "シャッター速度を 1/\(Int((1 / d).rounded())) 秒にしています。明るさは ISO で合わせます。シャッター速度を手で決めているあいだは使いません。"
        }
        return "シャッター速度を手で決めているあいだは使いません。"
    }

    var body: some View {
        Section {
            Picker("フリッカー低減", selection: $settings.flicker) {
                ForEach(FlickerChoice.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            Text("フリッカー低減")
        } footer: {
            Text(note)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// タイムラプスの間隔と長さ
private struct TimelapseIntervalSection: View {
    @Bindable var settings: AppSettings

    private var note: String {
        let fps = Double(VideoSpec.timelapseFps)
        if settings.timelapseLength > 0 {
            let frames = (settings.timelapseLength / settings.timelapseInterval).rounded(.down)
            return "\(Timelapse.lengthText(settings.timelapseLength))撮ると、約 \(Timelapse.clock(frames / fps)) のビデオになります。音は録りません。"
        }
        let perMinute = 60 / settings.timelapseInterval / fps
        return "1 分撮ると、約 \(String(format: "%.1f", perMinute)) 秒のビデオになります。音は録りません。"
    }

    var body: some View {
        Section {
            Picker("間隔", selection: $settings.timelapseInterval) {
                ForEach(Timelapse.intervals, id: \.self) { Text(Timelapse.intervalText($0)).tag($0) }
            }
            Picker("長さ", selection: $settings.timelapseLength) {
                ForEach(Timelapse.lengths, id: \.self) { Text(Timelapse.lengthText($0)).tag($0) }
            }
        } header: {
            Text("1 コマを撮る間隔")
        } footer: {
            Text(note)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// レンズの伸ばし（F36。アナモルフィック）。プレビューだけを伸ばす
private struct DesqueezeSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Picker("デスクイーズ", selection: $settings.desqueeze) {
                ForEach(Desqueeze.factors, id: \.self) { Text(Desqueeze.name($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            Text("デスクイーズ")
        } footer: {
            Text("横に縮めて写すレンズ（アナモルフィック）を付けたとき、プレビューだけを横に伸ばして見せます。記録は伸ばしません（編集アプリで伸ばします）。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}
