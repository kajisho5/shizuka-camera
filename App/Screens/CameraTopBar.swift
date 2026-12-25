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
                // 狭い幅でも、入りきらないときは詰める（オンのボタンを外に出すと幅が増えるため。A11）。
                // 記録形式の文字を短くする → 使えないものしか入っていない「…」を外す → 縦横比のボタンを外す、の順
                ViewThatFits(in: .horizontal) {
                    topRow(compact: true, label: false, aspect: true)
                    topRow(compact: true, label: false, aspect: true, short: true)
                    topRow(compact: true, label: false, aspect: true, short: true, idleMenu: false)
                    topRow(compact: true, label: false, aspect: false, short: true)
                }
            } else {
                // 入りきらないときは、つぶれた部品を出さずに「無音」の文字を外す → ボタンをまとめる → 狭い画面と同じ順、で詰める
                // （縦横比は 1 回で変えられるようにいちばん最後まで残す。2026-12-19 利用者「画角が簡単に選べなくなってる」。
                //   ビルド 77 でフィルムを選ぶと縦横比のボタンが空のカプセルになったので、入らないときはつぶさずに外す）
                ViewThatFits(in: .horizontal) {
                    topRow(compact: false, label: true, aspect: true)
                    topRow(compact: false, label: false, aspect: true)
                    topRow(compact: true, label: false, aspect: true)
                    topRow(compact: true, label: false, aspect: true, short: true)
                    topRow(compact: true, label: false, aspect: true, short: true, idleMenu: false)
                    topRow(compact: true, label: false, aspect: false, short: true)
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

    /// short なら、記録形式の文字を短くする。idleMenu が false なら、いま使えないものしか入っていない「…」を出さない
    private func topRow(compact: Bool, label: Bool, aspect: Bool, short: Bool = false, idleMenu: Bool = true) -> some View {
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
                    formatChip(short: short)
                    if settings.mode == .photo && aspect { aspectChip }
                    if model.isTimelapse { TimelapseIntervalChip(settings: settings) }
                }
                // 録画中の時間は同じ行に並べる（重ねると「無音・マイクなし」と重なる。U2）
                if let start = model.recordStart {
                    Spacer(minLength: 4)
                    ElapsedTime(start: start, pausedAt: model.recordPausedAt)
                }
                Spacer(minLength: 4)
                topButtons(compact: compact, idleMenu: idleMenu)
            }
    }

    /// 縦横比のボタン（F14）。押すたびに 4:3 → 4:5 → 1:1 → 16:9。
    /// ProRAW・パノラマでは消さずに薄くして残し、押すと理由を出す（案2）
    private var aspectChip: some View {
        let why = model.aspectOffReason
        // RAW はいつも 4:3 で撮るので、選んである値ではなく 4:3 と出す
        let shown = why != nil && !model.panoramaOn ? AspectRatio.r4x3 : settings.aspect
        return Button {
            if let why { model.show(notice: why) } else { settings.aspect = settings.aspect.next }
        } label: {
            Text(shown.rawValue)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .camGlass(Capsule(), fallback: Theme.surf, interactive: true)
                .opacity(why == nil ? 1 : 0.45)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("縦横比")
        .accessibilityValue(why.map { "使用できません。" + $0 } ?? shown.spoken)
        .accessibilityAdjustableAction { dir in
            let all = AspectRatio.allCases
            guard why == nil, let i = all.firstIndex(of: settings.aspect) else { return }
            switch dir {
            case .increment: settings.aspect = all[(i + 1) % all.count]
            case .decrement: settings.aspect = all[(i + all.count - 1) % all.count]
            @unknown default: break
            }
        }
    }

    /// 記録形式のボタン（S-03 を開く）。録画中は出さない（変えられないため）
    private func formatChip(short: Bool) -> some View {
        let text = formatText(short: false)
        return Button {
            showFormat = true
        } label: {
            Text(short ? formatText(short: true) : text)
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
    /// 平成デジカメ風・ガラケー風の写真は保存の大きさ（「HEIF 3MP」「HEIF 0.3MP」。F20）。
    /// short は、上の行に入りきらないときの文字：いつも同じ「HEIF」と、ほかのボタンで分かること（同時・撮影方法・ビデオの種類）を省く
    private func formatText(short: Bool) -> String {
        // プロの画面には撮影方法のボタンが無いので、省かない
        let short = short && model.stylePicksOnScreen
        if !isVideo, let era = model.eraPhotoSize { return short ? era.label.replacingOccurrences(of: "HEIF ", with: "") : era.label }
        // フィルム（F70）：ProRAW で撮って現像し、HEIF で保存する
        if !isVideo, let film = model.filmPhotoLabel { return short ? "フィルム" : film }
        // 夜（重ね撮り。F41）・長時間露光（F43）：受け取るコマの大きさで保存する
        if !isVideo && model.framePhotoOn {
            let name = model.nightOn ? "ナイト" : model.framePhotoName ?? ""
            let w = model.cam.nightWidth, h = model.cam.nightHeight
            guard w > 0, h > 0 else { return name }
            let size = "\(PhotoResolution.nominalMegapixels(width: w, height: h))MP"
            return short ? size : "\(name) \(size)"
        }
        // Log を LUT の色で見るだけ（F28）のときは Log のまま録る
        let plain = short ? model.cam.shortFormatLabel : model.cam.formatLabel
        let label = isVideo && ((model.lutActive && !model.lutMonitorOnly) || model.lookActive) ? plain + " SDR" : plain
        // 外部ストレージに録るとき（F29）
        return isVideo && model.recordsExternal ? label + "・外部" : label
    }

    // タイマー・同時・ライトのうち、出すもの。機種に無いもの・そのモードで使わないもの（ビデオのタイマー）だけを出さず、
    // いまだけ使えないもの（前面カメラのライトなど）は消さずに薄くして、理由を出す（案2。2026-12-24）

    private var showsTimerButton: Bool { model.permission != .denied && !isDocument && !isVideo }

    private var showsDualButton: Bool { model.permission != .denied && model.showsDual && !model.cam.recording }

    /// 録画中は、使えるときだけ（録画を止めるまで変わらないので、薄いボタンを残さない）
    private var showsTorchButton: Bool {
        model.permission != .denied && model.showsTorch && (!model.cam.recording || model.cam.torchAvailable)
    }

    // いま効いているか（使えない撮り方で休んでいるあいだは、オンに見せない）
    private var timerOn: Bool { settings.timer > 0 && model.timerOffReason == nil }
    private var dualOn: Bool { (isVideo ? settings.dual : settings.dualPhoto) && model.dualOffReason == nil }

    private func topButtons(compact: Bool, idleMenu: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            if compact && [showsTimerButton, showsDualButton, showsTorchButton].filter({ $0 }).count >= 2 {
                // 狭い画面では、タイマー・同時・ライトを 1 つのメニューにまとめる（U1）。
                // オンのものだけは外に出して、どれがオンかを見えるようにする（タイマーは秒数つき。A11）
                let timerOut = showsTimerButton && timerOn
                let dualOut = showsDualButton && dualOn
                let torchOut = showsTorchButton && model.cam.torchOn
                if timerOut { timerOnButton }
                if dualOut {
                    roundButton(symbol: "pip", on: true, label: "同時", value: "オン") { model.toggleDual() }
                }
                if torchOut {
                    roundButton(symbol: "flashlight.on.fill", on: true, label: "ライト", value: "オン") { model.toggleTorch() }
                }
                // 外に出していないもの。全部を外に出したときは、メニューに残るものが無いので「…」を出さない
                let rest = [(showsTimerButton && !timerOut, model.timerOffReason), (showsDualButton && !dualOut, model.dualOffReason),
                            (showsTorchButton && !torchOut, model.torchOffReason)].filter { $0.0 }
                if idleMenu ? !rest.isEmpty : rest.contains(where: { $0.1 == nil }) {
                    quickMenu
                }
            } else {
                if showsTimerButton {
                    roundButton(symbol: "timer", on: timerOn, label: "タイマー", value: timerOn ? "\(settings.timer) 秒" : "オフ",
                                off: model.timerOffReason.map { "タイマーは、" + $0 }) {
                        settings.nextTimer()
                        timerChanged()
                    }
                }
                if showsDualButton {
                    // 前後同時撮影（F16）。オンのあいだ白地に黒
                    // 写真（F48）とビデオで別に覚える
                    roundButton(symbol: "pip", on: dualOn, label: "同時", value: dualOn ? "オン" : "オフ",
                                off: model.dualOffReason.map { "同時撮影は、" + $0 }) {
                        model.toggleDual()
                    }
                }
                if showsTorchButton {
                    roundButton(symbol: model.cam.torchOn ? "flashlight.on.fill" : "flashlight.off.fill", on: model.cam.torchOn,
                                label: "ライト", value: model.cam.torchOn ? "オン" : "オフ",
                                off: model.torchOffReason.map { "ライトは、" + $0 }) {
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

    /// タイマーを変えた知らせ。連写を選んでいても、タイマーを使うあいだは 1 枚ずつ撮る
    private func timerChanged() {
        guard settings.timer > 0 else { return model.show(notice: "タイマー オフ") }
        model.show(notice: "タイマー \(settings.timer) 秒" + (model.shootShown == .burst ? "・1 枚ずつ撮ります" : ""))
    }

    /// オンのタイマー（狭い画面で外に出す。A11）。丸の中に秒数を出す。押すと次の秒数へ（10 秒の次はオフ）
    private var timerOnButton: some View {
        Button {
            settings.nextTimer()
            timerChanged()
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

    /// メニューの中の、いま使えないもの：薄くして、名前の下に理由を出す（案2）
    private func offItem(_ name: String, why: String, symbol: String) -> some View {
        Button {} label: {
            Text(name)
            Text(why)
            Image(systemName: symbol)
        }
        .disabled(true)
    }

    /// タイマー・同時・ライトをまとめたメニュー（狭い画面だけ。U1）。オンのものは外にも出す（A11）ので、メニューは白くしない
    private var quickMenu: some View {
        var values: [String] = []
        if showsTimerButton { values.append("タイマー " + (model.timerOffReason ?? (timerOn ? "\(settings.timer) 秒" : "オフ"))) }
        if showsDualButton { values.append("同時 " + (model.dualOffReason ?? (dualOn ? "オン" : "オフ"))) }
        if showsTorchButton { values.append("ライト " + (model.torchOffReason ?? (model.cam.torchOn ? "オン" : "オフ"))) }
        return Menu {
            if showsTimerButton {
                if let why = model.timerOffReason {
                    offItem("タイマー", why: why, symbol: "timer")
                } else {
                    Picker(selection: Binding(get: { settings.timer }, set: { new in
                        settings.timer = new
                        timerChanged()
                    })) {
                        Text("オフ").tag(0)
                        Text("3 秒").tag(3)
                        Text("10 秒").tag(10)
                    } label: {
                        Label("タイマー", systemImage: "timer")
                    }
                    .pickerStyle(.menu)
                }
            }
            if showsDualButton {
                if let why = model.dualOffReason {
                    offItem("同時", why: why, symbol: "pip")
                } else {
                    Toggle(isOn: Binding(get: { dualOn }, set: { _ in model.toggleDual() })) {
                        Label("同時", systemImage: "pip")
                    }
                }
            }
            if showsTorchButton {
                if let why = model.torchOffReason {
                    offItem("ライト", why: why, symbol: "flashlight.off.fill")
                } else {
                    Toggle(isOn: Binding(get: { model.cam.torchOn }, set: { _ in model.toggleTorch() })) {
                        Label("ライト", systemImage: "flashlight.on.fill")
                    }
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
                // 押せないあいだ（コマを集めているとき）は、ほかのボタンと同じように薄くする
                .opacity(model.collecting ? 0.45 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityLabel("タイマー・同時・ライト")
        .accessibilityValue(values.joined(separator: "、"))
        .accessibilityShowsLargeContentViewer { Label("タイマー・同時・ライト", systemImage: "ellipsis") }
    }

    /// 丸いボタン。off は、いま使えない理由（薄くして残し、押すと理由を出す。案2）
    private func roundButton(symbol: String, on: Bool, label: String, value: String?, off: String? = nil,
                             action: @escaping () -> Void) -> some View {
        Button {
            if let off { model.show(notice: off) } else { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .rotatesWithDevice()
                .frame(width: 40, height: 40)
                .camGlass(Circle(), fill: on ? Theme.ink : nil, fallback: Theme.surf, interactive: true)
                .opacity(off == nil ? 1 : 0.45)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(off.map { "使用できません。" + $0 } ?? value ?? "")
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
