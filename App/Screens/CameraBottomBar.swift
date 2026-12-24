import SwiftUI

/// モードの列。撮っているあいだは、代わりに連写の枚数・重ね撮りの進み具合・パノラマの「やめる」を出す。
/// 枚数や進み具合は細かく変わるので、画面の本体（CameraScreen）から分けてある
struct CameraModeArea: View {
    let model: CameraModel
    let settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isVideo: Bool { model.isVideo }
    private var isDocument: Bool { model.isDocument }

    var body: some View {
        if let n = model.burstCount {
            Text("連写 \(n)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Theme.ink)
                .frame(minHeight: 44)
                .padding(.vertical, 8)
                .accessibilityLabel("連写中、\(n) 枚")
        } else if let p = model.nightProgress {
            nightRow(p)
                .padding(.vertical, 8)
        } else if model.panoramaActive {
            panoramaRow
                .padding(.vertical, 8)
        } else if !model.cam.recording {
            modeRow
                .padding(.vertical, 8)
        }
    }

    /// モードの列。機種が対応するモードだけを並べる（F13）。入りきらないとき（大きな画面の分割など）は左右にスクロールする（design-spec §3）
    private var modeRow: some View {
        ViewThatFits(in: .horizontal) {
            modeItems
            // 入りきらないときは、選んでいるモードを真ん中へ送り、両端を薄くして続きがあることを見せる（A12）
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    modeItems
                }
                .scrollBounceBehavior(.basedOnSize)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                             .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .onAppear { proxy.scrollTo(selectedModeTitle, anchor: .center) }
                .onChange(of: selectedModeTitle) { _, title in
                    if reduceMotion {
                        proxy.scrollTo(title, anchor: .center)
                    } else {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(title, anchor: .center) }
                    }
                }
            }
        }
    }

    /// いま選んでいるモードの名前（モードの列の id）
    private var selectedModeTitle: String {
        if isDocument { return "書類" }
        if model.portraitOn { return "ポートレート" }
        return isVideo ? "ビデオ" : "写真"
    }

    /// モードは 書類・写真・ビデオ・ポートレート の 4 つまで（B1）。パノラマは写真の記録形式の「枚数と重ね方」、
    /// スロー・タイムラプス・空間ビデオ・シネマティックはビデオの記録形式の「種類」で選ぶ（いまの種類は上の行の記録形式のボタンに出る）
    private var modeItems: some View {
        HStack(spacing: 8) {
            // 書類（PDF の共有）はロック中は使わない（F10）
            if !model.host.locked { modeLabel("書類", on: isDocument) { model.setMode(.document) } }
            modeLabel("写真", on: settings.mode == .photo && !model.portraitOn) { model.setPhoto() }
            // 種類（スローなど）は前に選んだまま（最後にシネマティックで終えた人は、ビデオの種類＝シネマティックで始まる）
            modeLabel("ビデオ", on: isVideo) { model.setVideo() }
            // ポートレート（F19）は奥行きを取れる機種だけ。ロック中の拡張では出さない
            if model.cam.portraitAvailable && !model.host.locked {
                modeLabel("ポートレート", on: model.portraitOn) { model.setPortrait(true) }
            }
        }
        .padding(.horizontal, 8)
        .camGlass(Capsule())
        .opacity(model.permission == .allowed ? 1 : 0.4)
        .disabled(model.permission != .allowed)
    }

    private func modeLabel(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(on ? .bold : .medium))
                    // 選んでいない名前もプレビューの上で読める濃さに（U3）
                    .foregroundStyle(on ? Theme.ink : Theme.ink.opacity(0.75))
                Circle().fill(on ? Theme.ink : Color.clear).frame(width: 4, height: 4)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint("モードを切り替えます")
        .accessibilityShowsLargeContentViewer { Text(title) }
    }

    /// 夜（重ね撮り。F41）・長時間露光（F43）でコマを集めているあいだ、モードの列の代わりに出す。シャッターをもう一度押してもやめられる。
    /// 時間で終わる撮り方は時間の進み、枚数で終わる夜は重ねた枚数を出す
    private func nightRow(_ p: CameraModel.StackProgress) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                if case .astro(let seconds) = p.plan, let span = p.span {
                    // 星空（F46）：三脚を検出して長く集めているあいだ、残りの秒数を出す
                    HStack(spacing: 8) {
                        Text("三脚を検出：\(Int(seconds)) 秒")
                        Text(timerInterval: span, countsDown: true)
                            .monospacedDigit()
                    }
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                } else {
                    Text("動かさないでください")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                }
                Group {
                    if let span = p.span {
                        ProgressView(timerInterval: span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    } else {
                        ProgressView(value: Double(p.done), total: Double(max(p.total, 1)))
                    }
                }
                .tint(Theme.ink)
                .frame(width: 160)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(p.plan.name)。動かさないでください")
            .accessibilityValue(p.span == nil ? "\(p.done) / \(p.total) 枚" : "\(p.done) 枚")
            Button("やめる") { model.cancelNight() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.plain)
        }
        .frame(minHeight: 44)
    }

    /// パノラマ（F45）を撮っているあいだ、モードの列の代わりに出す。シャッターで終えて保存、「やめる」で保存しない。
    /// 進み具合と注意は、プレビューの帯（PanoramaGuide）に出す
    private var panoramaRow: some View {
        HStack(spacing: 16) {
            Button("やめる") { model.cancelPanorama() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.plain)
        }
        .frame(minHeight: 44)
    }
}

/// カメラ画面のいちばん下の行：撮った写真・シャッター・カメラの切り替え。
/// 撮るたびに変わる値（仕上げ中の枚数・サムネイル・写真の出力の準備）をここで読む
struct CameraBottomRow: View {
    let model: CameraModel
    let settings: AppSettings
    @Binding var showViewer: Bool
    @Binding var showDocs: Bool

    private var isVideo: Bool { model.isVideo }
    private var isDocument: Bool { model.isDocument }

    var body: some View {
        HStack {
            if model.cam.recording && (model.isTimelapse || model.cam.cinematicRefocus || !model.stillWhileRecordingAvailable) {
                // タイムラプスでは録画中の静止画を出さない（design-spec §10）。あとからピント直しのシネマティック（F61）も撮れない
                // 無音の備え（F69）で、コマから静止画を作れない録画（スロー・空間ビデオ）も出さない
                Color.clear.frame(width: 48, height: 48)
            } else if model.cam.recording {
                // 録画中の静止画（白い輪）。design-spec §2 の S-02
                StillButton(enabled: model.inFlight < CameraModel.maxInFlight) {
                    model.stillDuringRecording()
                }
            } else if isDocument && !model.doc.pages.isEmpty {
                PageStackButton(image: model.doc.pages.last?.image, count: model.doc.pages.count,
                                busy: model.doc.processing > 0) {
                    showDocs = true
                }
            } else {
                ThumbnailButton(image: model.thumbnail, busy: model.inFlight > 0, developing: model.developing > 0) {
                    showViewer = true
                }
                // コマを集めているあいだに開くと、カメラが止まって途中で終わる
                .disabled(model.collecting)
            }
            Spacer()
            if isDocument {
                ShutterButton(enabled: model.shutterEnabled, counting: false, auto: settings.docAuto,
                              touched: { model.shutterTouched() }) {
                    model.shutterPressed()
                }
            } else if isVideo {
                RecordButton(recording: model.cam.recording, enabled: model.recordEnabled || model.cam.recording) {
                    model.recordPressed()
                }
                .overlay(alignment: .trailing) {
                    // 一時停止（F58）：止められる録画のときだけ、録画のボタンの右に出す（録画のボタンは真ん中のまま）
                    if model.cam.recording && model.cam.recordPausable {
                        PauseButton(paused: model.cam.recordingPaused) { model.toggleRecordPause() }
                            .offset(x: 48 + 10)
                    }
                }
            } else {
                ShutterButton(enabled: model.shutterEnabled || model.burstCount != nil, counting: model.countdown != nil,
                              burst: settings.burst && settings.timer == 0 && !model.portraitOn && !model.framePhotoOn,
                              burstBegin: { model.burstBegin() }, burstEnd: { model.burstEnd() },
                              touched: { model.shutterTouched() }) {
                    model.shutterPressed()
                }
            }
            Spacer()
            if isDocument {
                if model.doc.pages.isEmpty {
                    Color.clear.frame(width: 48, height: 48)
                } else {
                    Button("完了") { showDocs = true }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.ink))
                        .buttonStyle(.plain)
                        .accessibilityHint("撮ったページを確かめて PDF にします")
                }
            } else if model.quadRunning {
                // カメラごとの同時撮影（F68）は入れ替えるものが無いので、場所だけ空けておく
                Color.clear.frame(width: 48, height: 48)
            } else if model.dualRunning {
                // 同時撮影のあいだは「前後の入れ替え」（録画中もできる。F16）
                Button {
                    model.swapDual()
                } label: {
                    Image(systemName: "rectangle.2.swap")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .rotatesWithDevice()
                        .frame(width: 48, height: 48)
                        .camGlass(Circle(), fallback: Theme.surf, interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("前後を入れ替え")
                .accessibilityValue(model.dualSwapped ? "大きい画面は前面カメラ" : "大きい画面は背面カメラ")
                .accessibilityShowsLargeContentViewer { Label("前後を入れ替え", systemImage: "rectangle.2.swap") }
            } else if model.cam.recording {
                // 録画中は「画面を暗くする」（F33。カメラ切替の場所）。プロのときだけ出す：
                // 音を鳴らさないカメラで画面まで暗くできると、録画していることが周りに分かりにくくなる（審査の決まり 2.5.14）
                if model.proActive {
                    DimButton { model.dimScreen() }
                } else {
                    Color.clear.frame(width: 48, height: 48)
                }
            } else if isVideo && (settings.videoKind == .slow || settings.videoKind == .spatial) {
                // スロー・空間ビデオは背面だけ（F13）
                Color.clear.frame(width: 48, height: 48)
            } else if model.permission == .allowed && model.cam.running && model.cam.flipAvailable {
                // ポートレート・シネマティックで反対側のカメラが使えないときは出さない（D3）
                Button {
                    model.switchCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .rotatesWithDevice()
                        .frame(width: 48, height: 48)
                        .camGlass(Circle(), fallback: Theme.surf, interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(model.collecting)
                .accessibilityLabel("カメラを切り替え")
                .accessibilityValue(model.cam.front ? "前面カメラ" : "背面カメラ")
                .accessibilityShowsLargeContentViewer { Label("カメラを切り替え", systemImage: "arrow.triangle.2.circlepath.camera") }
            } else {
                Color.clear.frame(width: 48, height: 48)
            }
        }
    }
}

// MARK: - 部品

/// 書類の撮ったページの束（最後のページの縮小画像＋枚数）
private struct PageStackButton: View {
    let image: UIImage?
    let count: Int
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.surf).frame(width: 40, height: 48).offset(x: -4, y: 4)
                    RoundedRectangle(cornerRadius: 4).fill(Theme.surf).frame(width: 40, height: 48)
                        .overlay {
                            if let image {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 40, height: 48).clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.ink.opacity(0.85), lineWidth: 1))
                    if busy { ProgressView().tint(Theme.ink) }
                }
                .frame(width: 48, height: 56)
                Text("\(count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.black)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Circle().fill(Theme.ink))
                    .offset(x: 8, y: -8)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("撮ったページ")
        .accessibilityValue("\(count) ページ")
    }
}

/// 録画の一時停止・再開のボタン（F58）。録画のボタンの右に出す
private struct PauseButton: View {
    let paused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: paused ? "record.circle" : "pause.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(paused ? Theme.rec : Theme.ink)
                .rotatesWithDevice()
                .frame(width: 48, height: 48)
                .camGlass(Circle(), fallback: Theme.surf, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paused ? "録画を再開" : "録画を一時停止")
        .accessibilityShowsLargeContentViewer { Label(paused ? "録画を再開" : "録画を一時停止", systemImage: paused ? "record.circle" : "pause.fill") }
    }
}

/// 録画（赤い円）／停止（赤い四角）
private struct RecordButton: View {
    let recording: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(Theme.ink, lineWidth: 4).frame(width: 78, height: 78)
                if recording {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.rec).frame(width: 30, height: 30)
                } else {
                    Circle().fill(Theme.rec).frame(width: 64, height: 64)
                }
            }
            .opacity(enabled ? 1 : 0.4)
            .frame(width: 84, height: 84)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(recording ? "録画を止める" : "録画を始める")
        .accessibilityShowsLargeContentViewer {
            Label(recording ? "録画を止める" : "録画を始める", systemImage: recording ? "stop.fill" : "record.circle")
        }
    }
}

/// 録画中の静止画のボタン
private struct StillButton: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle().strokeBorder(Theme.ink, lineWidth: 2.5)
                .frame(width: 40, height: 40)
                .frame(width: 48, height: 48)
                .camGlass(Circle(), fallback: Theme.surf, interactive: true)
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("写真を撮る")
        .accessibilityShowsLargeContentViewer { Label("写真を撮る", systemImage: "circle") }
    }
}

private struct ThumbnailButton: View {
    let image: UIImage?
    let busy: Bool
    /// フィルム（F70）を現像している（「現像中」を添える）
    var developing = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.surf)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink.opacity(0.85), lineWidth: 1.5))
            .overlay {
                if busy {
                    VStack(spacing: 1) {
                        ProgressView().tint(Theme.ink)
                        if developing {
                            Text("現像中")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .frame(width: 48, height: 48)
                    .background(Color.black.opacity(0.45).clipShape(RoundedRectangle(cornerRadius: 10)))
                }
            }
            // 正方形なので、回しても枠は変わらない
            .rotatesWithDevice()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("撮った写真とビデオ")
        .accessibilityValue(developing ? "現像中" : busy ? "仕上げ中" : (image == nil ? "まだありません" : ""))
        .accessibilityHint("撮った写真とビデオを見ます")
    }
}

/// 押しているかどうかで絵を変えるシャッター
private struct ShutterPress<Face: View>: ButtonStyle {
    let touched: () -> Void
    @ViewBuilder let face: (Bool) -> Face

    func makeBody(configuration: Configuration) -> some View {
        face(configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in
                if down { touched() }
            }
    }
}

private struct ShutterButton: View {
    let enabled: Bool
    let counting: Bool
    /// 書類の自動撮影のあいだ、外側に点線の輪を出す（S-04）
    var auto = false
    /// 押し続けると連写する（F13）。押してすぐ離せば 1 枚
    var burst = false
    var burstBegin: () -> Void = {}
    var burstEnd: () -> Void = {}
    /// 指が触れたとき
    var touched: () -> Void = {}
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressTask: Task<Void, Never>?
    @State private var bursting = false
    @State private var pressed = false
    /// 指が触れているか。コントロールセンターや着信などで操作が取り消されると onEnded が呼ばれないので、
    /// これが戻ったことで連写を止める（止めないと、指を離しても撮り続ける）
    @GestureState private var touching = false
    /// この時間より長く押したら連写を始める（秒）
    private static let holdDelay = 0.35

    private func endWithoutShot() {
        pressTask?.cancel()
        pressTask = nil
        if bursting {
            bursting = false
            burstEnd()
        }
        pressed = false
    }

    /// down：押しているあいだ、内側の円を縮める（design-spec の部品の表）
    private func face(down: Bool) -> some View {
        ZStack {
            Circle().strokeBorder(Theme.ink, lineWidth: 4).frame(width: 78, height: 78)
            Circle().fill(Theme.ink).frame(width: 64, height: 64)
                .scaleEffect(bursting || down ? 56.0 / 64 : 1)
                // 縮むのは指に遅れないように速く、戻るのはゆっくり
                .animation(reduceMotion ? nil : .easeOut(duration: down ? 0.06 : 0.2), value: down)
            if auto {
                Circle().strokeBorder(Theme.ink, style: StrokeStyle(lineWidth: 2, dash: [4, 4])).frame(width: 92, height: 92)
            }
            if counting {
                RoundedRectangle(cornerRadius: 4).fill(Color.black).frame(width: 22, height: 22)
            }
        }
        .opacity(enabled || counting ? 1 : 0.4)
        .frame(width: 84, height: 84)
        .contentShape(Circle())
    }

    var body: some View {
        if burst {
            // 連写：押した瞬間ではなく、離したとき（短く押した）か、押し続けたときに撮る
            face(down: pressed)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($touching) { _, state, _ in state = true }
                        .onChanged { _ in
                            guard !pressed, enabled else { return }
                            pressed = true
                            touched()
                            pressTask = Task { @MainActor in
                                try? await Task.sleep(for: .seconds(Self.holdDelay))
                                guard !Task.isCancelled, pressed else { return }
                                bursting = true
                                burstBegin()
                            }
                        }
                        .onEnded { _ in
                            pressTask?.cancel()
                            pressTask = nil
                            if bursting {
                                bursting = false
                                burstEnd()
                            } else if pressed {
                                action()
                            }
                            pressed = false
                        }
                )
                .onChange(of: touching) { _, now in
                    guard !now else { return }
                    // ふつうに離したときは onEnded で片付く。onEnded より先にここが呼ばれることもあるので、
                    // 次の回まで待ってから、まだ片付いていない（＝取り消された）ときだけ止める（1 枚撮りはしない）
                    Task { @MainActor in
                        guard pressed || bursting else { return }
                        endWithoutShot()
                    }
                }
                .onDisappear { endWithoutShot() }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("シャッター")
                .accessibilityHint("押し続けると連写します")
                .accessibilityAction { action() }
                .accessibilityAction(named: "1.5 秒連写") {
                    burstBegin()
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.5))
                        burstEnd()
                    }
                }
        } else {
            Button(action: action) { EmptyView() }
                .buttonStyle(ShutterPress(touched: touched) { face(down: $0) })
                .disabled(!enabled && !counting)
                .accessibilityLabel(counting ? "タイマーを止める" : "シャッター")
                .accessibilityHint(auto ? "自動でも撮りますが、押してもすぐに撮れます" : "")
                // 連写の形（長押しで連写）には付けない（長押しが大きな内容の表示とぶつかるため）
                .accessibilityShowsLargeContentViewer { Label(counting ? "タイマーを止める" : "シャッター", systemImage: "circle.inset.filled") }
        }
    }
}
