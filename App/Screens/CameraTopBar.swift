import SwiftUI

/// カメラ画面の上の行：無音の印・記録形式・縦横比・タイマー・同時・ライト・設定。
/// 画面の本体（CameraScreen）から分けて、ここで読む値が変わったときだけ作り直す
struct CameraTopBar: View {
    let model: CameraModel
    @Bindable var settings: AppSettings
    /// 狭い画面（compactWidth より狭い）では詰める
    let compact: Bool
    @Binding var showFormat: Bool
    @Binding var showSettings: Bool

    /// この幅より狭い画面（393pt・402pt など）では、上の行を詰める（U1）
    static let compactWidth: CGFloat = 420

    private var isVideo: Bool { model.isVideo }
    private var isDocument: Bool { model.isDocument }

    var body: some View {
        ZStack {
            if compact {
                // 狭い幅でも、入りきらないときは縦横比のボタンを先に外す（オンのボタンを外に出すと幅が増えるため。A11）
                ViewThatFits(in: .horizontal) {
                    topRow(compact: true, label: false, aspect: true)
                    topRow(compact: true, label: false, aspect: false)
                }
            } else {
                // 入りきらないときは、つぶれた部品を出さずに「無音」の文字 → ボタンをまとめる → 縦横比のボタン、の順に外す
                // （縦横比は 1 回で変えられるようにいちばん最後まで残す。2026-12-19 利用者「画角が簡単に選べなくなってる」。
                //   ビルド 77 でフィルムを選ぶと縦横比のボタンが空のカプセルになったので、入らないときはつぶさずに外す）
                ViewThatFits(in: .horizontal) {
                    topRow(compact: false, label: true, aspect: true)
                    topRow(compact: false, label: false, aspect: true)
                    topRow(compact: true, label: false, aspect: true)
                    topRow(compact: true, label: false, aspect: false)
                }
            }
            if isDocument && model.permission == .allowed {
                Picker("シャッター", selection: $settings.docAuto) {
                    Text("自動").tag(true)
                    Text("手動").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                .accessibilityHint("自動では、紙が止まったときに撮ります")
            }
        }
        .padding(.horizontal, 16)
        // 夜・パノラマなどでコマを集めているあいだは、撮り方が変わる操作を受けない（薄くして、押せないことを見せる）
        .disabled(model.collecting)
    }

    private func topRow(compact: Bool, label: Bool, aspect: Bool) -> some View {
            HStack(spacing: compact ? 8 : 12) {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.slash.fill")
                    // 狭い画面では記号だけ（読み上げは下のラベルのまま。U1）
                    if label { Text("無音").fixedSize() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("無音で撮影します")
                if isVideo && (model.micDenied || settings.mic == MicChoice.silent.id) && model.permission == .allowed {
                    HStack(spacing: 4) {
                        Image(systemName: "mic.slash.fill")
                        Text("マイクなし")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("マイクなし。音を入れずに録画します")
                }
                if !model.cam.recording && model.permission == .allowed && !model.cam.formatLabel.isEmpty && !isDocument {
                    formatChip
                    if model.showsAspect && aspect { aspectChip }
                    if model.isTimelapse { TimelapseIntervalChip(settings: settings) }
                }
                // 録画中の時間は同じ行に並べる（重ねると「無音・マイクなし」と重なる。U2）
                if let start = model.recordStart {
                    Spacer(minLength: 4)
                    ElapsedTime(start: start, pausedAt: model.recordPausedAt)
                }
                Spacer(minLength: 4)
                topButtons(compact: compact)
            }
    }

    /// 縦横比のボタン（F14）。押すたびに 4:3 → 4:5 → 1:1 → 16:9
    private var aspectChip: some View {
        Button {
            settings.aspect = settings.aspect.next
        } label: {
            Text(settings.aspect.rawValue)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .camGlass(Capsule(), fallback: Theme.surf, interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("縦横比")
        .accessibilityValue(settings.aspect == .r4x3 ? "標準、4:3" : settings.aspect.rawValue)
        .accessibilityAdjustableAction { dir in
            let all = AspectRatio.allCases
            guard let i = all.firstIndex(of: settings.aspect) else { return }
            switch dir {
            case .increment: settings.aspect = all[(i + 1) % all.count]
            case .decrement: settings.aspect = all[(i + all.count - 1) % all.count]
            @unknown default: break
            }
        }
    }

    /// 記録形式のボタン（S-03 を開く）。録画中は出さない（変えられないため）
    private var formatChip: some View {
        let text = formatText
        return Button {
            showFormat = true
        } label: {
            Text(text)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                // 切れずに読めるよう、文字の幅を保つ（U1）
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .camGlass(Capsule(), fallback: Theme.surf, interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel("記録形式")
        .accessibilityValue(text)
        .accessibilityShowsLargeContentViewer { Text(text) }
    }

    /// LUT・写りを当てているビデオは SDR で録るので「SDR」と出す（F15・F19）。
    /// 平成デジカメ風・ガラケー風の写真は保存の大きさ（「HEIF 3MP」「HEIF 0.3MP」。F20）
    private var formatText: String {
        if !isVideo, let era = model.eraPhotoSize { return era.label }
        // フィルム（F70）：ProRAW で撮って現像し、HEIF で保存する
        if !isVideo, let film = model.filmPhotoLabel { return film }
        // 夜（重ね撮り。F41）・長時間露光（F43）：受け取るコマの大きさで保存する
        if !isVideo && model.framePhotoOn {
            let name = model.nightOn ? "ナイト" : model.framePhotoName ?? ""
            let w = model.cam.nightWidth, h = model.cam.nightHeight
            guard w > 0, h > 0 else { return name }
            return "\(name) \(PhotoResolution.nominalMegapixels(width: Int32(w), height: Int32(h)))MP"
        }
        // Log を LUT の色で見るだけ（F28）のときは Log のまま録る
        let label = isVideo && ((model.lutActive && !model.lutMonitorOnly) || model.lookActive) ? model.cam.formatLabel + " SDR" : model.cam.formatLabel
        // 外部ストレージに録るとき（F29）
        return isVideo && model.recordsExternal ? label + "・外部" : label
    }

    /// タイマー・同時・ライトのうち、いま出すもの
    private var showsTimerButton: Bool { model.permission != .denied && !isDocument && !isVideo && !model.panoramaOn }

    private var showsDualButton: Bool { model.permission != .denied && !isDocument && model.dualAvailable && !model.cam.recording }

    private var showsTorchButton: Bool { model.permission != .denied && !isDocument && model.cam.torchAvailable }

    private func topButtons(compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            if compact && [showsTimerButton, showsDualButton, showsTorchButton].filter({ $0 }).count >= 2 {
                // 狭い画面では、タイマー・同時・ライトを 1 つのメニューにまとめる（U1）。
                // オンのものだけは外に出して、どれがオンかを見えるようにする（タイマーは秒数つき。A11）
                let dualOn = isVideo ? settings.dual : settings.dualPhoto
                let timerOut = showsTimerButton && settings.timer > 0
                let dualOut = showsDualButton && dualOn
                let torchOut = showsTorchButton && model.cam.torchOn
                if timerOut { timerOnButton }
                if dualOut {
                    roundButton(symbol: "pip", on: true, label: "同時", value: "オン") { model.toggleDual() }
                }
                if torchOut {
                    roundButton(symbol: "flashlight.on.fill", on: true, label: "ライト", value: "オン") { model.toggleTorch() }
                }
                // 全部を外に出したときは、メニューに残るものが無いので出さない
                if (showsTimerButton && !timerOut) || (showsDualButton && !dualOut) || (showsTorchButton && !torchOut) {
                    quickMenu
                }
            } else if model.permission != .denied && !isDocument {
                // パノラマ（F45）は押してから動かして撮るので、タイマーを使わない
                if !isVideo && !model.panoramaOn {
                    roundButton(symbol: "timer", on: settings.timer > 0,
                            label: "タイマー", value: settings.timer > 0 ? "\(settings.timer) 秒" : "オフ") {
                        settings.nextTimer()
                        model.show(notice: settings.timer > 0 ? "タイマー \(settings.timer) 秒" : "タイマー オフ")
                    }
                }
                if model.dualAvailable && !model.cam.recording {
                    // 前後同時撮影（F16）。オンのあいだ白地に黒
                    // 写真（F48）とビデオで別に覚える
                    let on = isVideo ? settings.dual : settings.dualPhoto
                    roundButton(symbol: "pip", on: on, label: "同時", value: on ? "オン" : "オフ") {
                        model.toggleDual()
                    }
                }
                if model.cam.torchAvailable {
                    roundButton(symbol: model.cam.torchOn ? "flashlight.on.fill" : "flashlight.off.fill", on: model.cam.torchOn,
                                label: "ライト", value: model.cam.torchOn ? "オン" : "オフ") {
                        model.toggleTorch()
                    }
                }
            }
            if !model.cam.recording {
                roundButton(symbol: "gearshape", on: false, label: "設定", value: nil) {
                    // ロック中はアプリの設定を変えられないので、ロックを外してアプリで開く（F10）
                    if model.host.locked { model.host.openApp?(.settings) } else { showSettings = true }
                }
                .accessibilityHint(model.host.locked ? "ロックを外して、アプリで設定を開きます" : "")
            }
        }
    }

    /// オンのタイマー（狭い画面で外に出す。A11）。丸の中に秒数を出す。押すと次の秒数へ（10 秒の次はオフ）
    private var timerOnButton: some View {
        Button {
            settings.nextTimer()
            model.show(notice: settings.timer > 0 ? "タイマー \(settings.timer) 秒" : "タイマー オフ")
        } label: {
            Text("\(settings.timer)")
                .font(.system(size: 16, weight: .bold).monospacedDigit())
                .foregroundStyle(Color.black)
                .rotatesWithDevice()
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.ink))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("タイマー")
        .accessibilityValue("\(settings.timer) 秒")
        .accessibilityShowsLargeContentViewer { Label("タイマー \(settings.timer) 秒", systemImage: "timer") }
    }

    /// タイマー・同時・ライトをまとめたメニュー（狭い画面だけ。U1）。オンのものは外にも出す（A11）ので、メニューは白くしない
    private var quickMenu: some View {
        let dualOn = isVideo ? settings.dual : settings.dualPhoto
        var values: [String] = []
        if showsTimerButton { values.append("タイマー " + (settings.timer > 0 ? "\(settings.timer) 秒" : "オフ")) }
        if showsDualButton { values.append("同時 " + (dualOn ? "オン" : "オフ")) }
        if showsTorchButton { values.append("ライト " + (model.cam.torchOn ? "オン" : "オフ")) }
        return Menu {
            if showsTimerButton {
                Picker(selection: Binding(get: { settings.timer }, set: { new in
                    settings.timer = new
                    model.show(notice: new > 0 ? "タイマー \(new) 秒" : "タイマー オフ")
                })) {
                    Text("オフ").tag(0)
                    Text("3 秒").tag(3)
                    Text("10 秒").tag(10)
                } label: {
                    Label("タイマー", systemImage: "timer")
                }
                .pickerStyle(.menu)
            }
            if showsDualButton {
                Toggle(isOn: Binding(get: { dualOn }, set: { _ in model.toggleDual() })) {
                    Label("同時", systemImage: "pip")
                }
            }
            if showsTorchButton {
                Toggle(isOn: Binding(get: { model.cam.torchOn }, set: { _ in model.toggleTorch() })) {
                    Label("ライト", systemImage: "flashlight.on.fill")
                }
            }
        } label: {
            // 見た目はメニューの外（下の background）で描く。ラベルに描くと、メニューを開いているあいだシステムがラベルを隠し、
            // 選んだとたんに上の行の並びが変わると隠れたまま戻らないことがある（2026-12-22 の利用者の画面で「…」が消えていた。推測）
            Color.clear
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.ink)
                .rotatesWithDevice()
                .frame(width: 40, height: 40)
                .camGlass(Circle(), fallback: Theme.surf)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityLabel("タイマー・同時・ライト")
        .accessibilityValue(values.joined(separator: "、"))
        .accessibilityShowsLargeContentViewer { Label("タイマー・同時・ライト", systemImage: "ellipsis") }
    }

    private func roundButton(symbol: String, on: Bool, label: String, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .rotatesWithDevice()
                .frame(width: 40, height: 40)
                .camGlass(Circle(), fill: on ? Theme.ink : nil, fallback: Theme.surf, interactive: true)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityShowsLargeContentViewer { Label(value.map { "\(label) \($0)" } ?? label, systemImage: symbol) }
    }
}

/// 録画中の経過時間（赤）。design-spec §2 の S-02（色だけでなく文字で伝える）
private struct ElapsedTime: View {
    let start: Date
    /// 一時停止した時刻（F58）。止めているあいだは数字を止め、赤の代わりに灰色の地にする
    var pausedAt: Date?

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { ctx in
            let t = max(0, Int((pausedAt ?? ctx.date).timeIntervalSince(start)))
            HStack(spacing: 6) {
                if pausedAt != nil {
                    Image(systemName: "pause.fill")
                        .font(.subheadline.weight(.bold))
                }
                Text(String(format: "%02d:%02d:%02d", t / 3600, t / 60 % 60, t % 60))
                    .font(.headline.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 22)
            .frame(minHeight: 34)
            .background(Capsule().fill(pausedAt == nil ? Theme.rec : Theme.surf))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pausedAt == nil ? "録画中" : "一時停止中")
            .accessibilityValue("\(t / 60) 分 \(t % 60) 秒")
        }
    }
}
