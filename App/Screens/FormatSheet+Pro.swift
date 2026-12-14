import SwiftUI

// プロの追加 F33（撮影の基本）・F36（全面 4:3）の記録形式（design-spec §10 の S-03-video-pro・S-03-timelapse）。
// 機種と記録形式が録れないものは出さない（F13）。部品は小さく分ける（型の確認が終わらなくなるのを避ける）
extension FormatSheet {
    // MARK: - プロのビデオ

    var proVideoForm: some View {
        Form {
            videoKindSection
            // 画の大きさ（解像度・フレームレート）
            ProSizeSection(sheet: self)
            // ファイル（形式・ProRes の種類・色）。選べないものは決まっている値を出す
            ProFileSection(sheet: self)
            // 音（マイク F17 と、音の形式・メーター F35）は 1 行にまとめる（B3）
            Section {
                NavigationLink {
                    AudioSettingsScreen(model: model, settings: settings)
                } label: {
                    LabeledContent("音", value: soundSummary)
                }
            } footer: {
                if model.micDenied {
                    Text("マイクの使用が許可されていないので、音なしで録ります。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            destinationSection
            proStorageSection
            // ビットレート・手ぶれ補正・フリッカー低減・デスクイーズは、1 行の奥にまとめる（B3）
            Section {
                NavigationLink {
                    ProMoreScreen(model: model, settings: settings)
                } label: {
                    LabeledContent("くわしく", value: moreSummary)
                }
            }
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

    /// 「音」の行の右に出す、いまの値
    private var soundSummary: String {
        if model.micDenied { return "マイクなし" }
        // 音の形式は、無音を確かめるまで Experimental.enabled のときだけ（A1）
        return Experimental.enabled
            ? "\(model.currentMic.name)・\(settings.audioFormat.name)"
            : model.currentMic.name
    }

    /// 「くわしく」の行の右に出す、ふだんと違う値（デスクイーズ・フリッカー低減）。無ければ中身の名前
    private var moreSummary: String {
        var on: [String] = []
        if settings.desqueeze > 0 { on.append("デスクイーズ \(Desqueeze.name(settings.desqueeze))") }
        if Experimental.enabled && settings.flicker != .off { on.append("フリッカー低減 \(settings.flicker.name)") }
        return on.isEmpty ? "手ぶれ補正・デスクイーズなど" : on.joined(separator: "・")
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
                Text("画の大きさ")
            }
            fixedFileSection(why: "タイムラプスは SDR の HEVC で、音は録りません。")
            TimelapseIntervalSection(settings: settings)
        }
    }
}

/// 画の大きさ：解像度（全面 4:3 を含む）とフレームレート（23.98・25・29.97・48・50・59.94・100 を含む。この解像度・色で録れるものだけ）
private struct ProSizeSection: View {
    let sheet: FormatSheet

    private struct Rate: Hashable {
        let fps: Int
        let ntsc: Bool
    }

    private var resolutions: [VideoResolution] {
        // オープンゲートは無音を確かめるまで Experimental.enabled のときだけ（A1）
        VideoResolution.allCases.filter { r in
            (Experimental.enabled || r != .openGate) && (!sheet.model.eraSmallActive || r == .hd)
                && sheet.cam.videoOptions.contains { $0.resolution == r }
        }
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

    private var note: String {
        var lines: [String] = []
        // 平成デジカメ風・ガラケー風（F20）は 1080p の 24／30fps で録る。おまかせのシートと同じく理由を出す（B11）
        if sheet.model.eraSmallActive, let name = sheet.model.lookSelection.body?.name {
            lines.append("\(name)のあいだは 1080p の 24・30fps だけで、見た目だけを当時の画質にします。ほかの写りにすると、選んでいた形式に戻ります。")
        }
        if sheet.current.resolution == .openGate {
            lines.append("オープンゲートは、センサーの全体を 4:3 で記録します。あとから縦にも横にも切り出せます。SDR だけです。")
        }
        if let w = sheet.writerRatesNote { lines.append(w) }
        lines.append("23.98・29.97・59.94 は、テレビ放送に合わせた値です。")
        return lines.joined(separator: "\n")
    }

    var body: some View {
        Section {
            sheet.captioned("解像度") {
                Picker("解像度", selection: Binding(get: { sheet.current.resolution }, set: { sheet.choose(resolution: $0) })) {
                    ForEach(resolutions) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            sheet.captioned("フレームレート") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(rates, id: \.self) { r in
                        RateChip(text: VideoSpec.rateText(fps: r.fps, ntsc: r.ntsc),
                                 selected: sheet.current.fps == r.fps && sheet.current.ntsc == r.ntsc) {
                            sheet.choose(fps: r.fps, ntsc: r.ntsc)
                        }
                    }
                }
            }
        } header: {
            Text("画の大きさ")
        } footer: {
            Text(note)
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

/// ファイル：形式（HEVC・H.264・ProRes）・ProRes の種類・色（SDR・HDR・Log）。録れるものだけ選べ、選べないものは決まっている値を出す（B3）
private struct ProFileSection: View {
    let sheet: FormatSheet

    private enum Tone: Hashable { case sdr, hdr, log }

    private var model: CameraModel { sheet.model }
    private var settings: AppSettings { sheet.settings }
    private var current: VideoSpec { sheet.current }
    private var codecs: [VideoCodecChoice] { model.cam.pro.codecs }
    private var kinds: [ProResKind] { model.cam.pro.proResKinds }
    private var usesProRes: Bool { !model.lutRecordsHEVC && (current.log || model.cam.pro.codec == .prores) }
    /// 形式を選べるか。形式の切り替えは、無音を確かめるまで Experimental.enabled のときだけ（A1）
    private var codecChoice: Bool { Experimental.enabled && !model.lutRecordsHEVC && !current.log && codecs.count > 1 }

    private var tones: [Tone] {
        let cur = current
        var list: [Tone] = [.sdr]
        // 写り・LUT を当てて録るあいだは SDR だけ（B12）
        let hdrOK = model.proCodec == .hevc && !sheet.sdrOnly
            && sheet.cam.videoOptions.contains { $0.resolution == cur.resolution && $0.hdr && !$0.log }
        if hdrOK { list.append(.hdr) }
        if sheet.cam.videoOptions.contains(where: { $0.resolution == cur.resolution && $0.log }) { list.append(.log) }
        return list
    }

    private var toneChoice: Bool { tones.count > 1 && !model.eraSmallActive }

    private var selection: Binding<Tone> {
        Binding(get: {
            current.log ? .log : (current.hdr ? .hdr : .sdr)
        }, set: { t in
            switch t {
            case .sdr: sheet.choose(hdr: false, log: false)
            case .hdr: sheet.choose(hdr: true, log: false)
            case .log: sheet.choose(log: true)
            }
        })
    }

    /// 選べないときに出す、いまの形式の名前
    private var codecName: String {
        if model.lutRecordsHEVC { return "HEVC" }
        if current.log { return "ProRes" }
        return (model.cam.pro.codec ?? settings.videoCodec).name
    }

    private var note: String {
        var lines: [String] = []
        if model.eraSmallActive, let name = model.lookSelection.body?.name {
            lines.append("\(name)のあいだは SDR の HEVC だけです。")
        } else if model.lutRecordsHEVC {
            // LUT を当てる録画は HEVC で書く。選んだ形式は覚えたまま、LUT をやめたら戻る（T3）
            lines.append("LUT のあいだは HEVC で録ります。")
        } else if current.log {
            lines.append("Log は ProRes で記録します（Apple Log）。色は編集アプリで仕上げる前提の淡い色になります。写りは使えません。LUT は表示だけに当てられます。")
        } else if codecChoice {
            lines.append("H.264 は古い機器でも再生しやすい形式です。ProRes は 4K 30・1080p 60 までで、ファイルがとても大きくなります。")
        }
        if usesProRes && kinds.count > 1 && Experimental.enabled {
            lines.append("ProRes は、422 HQ がいちばん高画質で、Proxy がいちばん小さくなります。")
        }
        if !current.log && !model.eraSmallActive {
            if sheet.sdrOnly {
                lines.append("写り・LUT を当てているあいだは SDR で録ります。")
            } else if toneChoice {
                lines.append("HDR は HEVC だけです（HLG）。")
            } else {
                lines.append("この解像度の色は SDR だけです。")
            }
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        Section {
            if codecChoice {
                sheet.captioned("形式") {
                    Picker("形式", selection: Binding(get: { model.cam.pro.codec ?? settings.videoCodec }, set: { settings.videoCodec = $0 })) {
                        ForEach(codecs) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            } else {
                LabeledContent("形式", value: codecName)
            }
            if usesProRes && kinds.count > 1 && Experimental.enabled {
                sheet.captioned("ProRes の種類") {
                    Picker("ProRes の種類", selection: Binding(get: { model.cam.pro.proResKind ?? settings.proResKind }, set: { settings.proResKind = $0 })) {
                        ForEach(kinds) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            if toneChoice {
                sheet.captioned("色") {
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
                }
            } else {
                LabeledContent("色", value: current.log ? "Log" : "SDR")
            }
        } header: {
            Text("ファイル")
        } footer: {
            Text(note)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// くわしく（S-03-more）：ビットレート・手ぶれ補正・フリッカー低減・デスクイーズ
private struct ProMoreScreen: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            // ビットレート・手ぶれ補正の強さ・フリッカー低減は、無音を確かめるまで Experimental.enabled のときだけ（A1）
            if Experimental.enabled {
                ProBitrateSection(model: model, settings: settings)
                ProStabilizationSection(model: model, settings: settings)
                ProFlickerSection(model: model, settings: settings)
            }
            DesqueezeSection(settings: settings)
        }
        .navigationTitle("くわしく")
        .navigationBarTitleDisplayMode(.inline)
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
