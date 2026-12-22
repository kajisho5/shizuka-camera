import AVKit
import SwiftUI
import UniformTypeIdentifiers

/// S-01 カメラ（写真）と S-02 カメラ（ビデオ）。DESIGN.md の案 A「ファインダー」。
/// Phase 2 は写真とビデオ。書類・縦横比・LUT などは後のフェーズで足す（動かないボタンは出さない）。
struct CameraScreen: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    /// 水準器（止まっているかの判定もいっしょ。モデルが持つ）
    private var level: LevelMonitor { model.level }
    @State private var showSettings = false
    @State private var showViewer = false
    @State private var showFormat = false
    @State private var showDocs = false
    /// スレート（F35。S-03-slate）
    @State private var showSlate = false
    @State private var dimOpacity: Double = 0
    @State private var frameFlash = false
    /// LUT を選ぶ帯を開いているか（F15）
    @State private var lutOpen = false
    /// プロの操作の帯・表示の帯（F22〜F25。LUT・写りの帯と同時に 1 つ）
    @State private var proPanel: ProPanel?
    /// ピントの目盛りに触れているあいだ、プレビューを 3 倍に拡大する（F23）
    @State private var magnify = false
    /// 「写り」を選ぶ帯を開いているか（F19）。LUT の帯とは同時に開かない
    @State private var lookOpen = StoreDemo.scene == 3
    /// ヒストグラムとウェーブフォームを両方オンにしているとき、ウェーブフォームの側を出しているか（押すと入れ替える。B4）
    @State private var scopeSwap = false
    /// プレビューの下の固まり（操作の帯・倍率・LUT・写りの行）の高さ。横に持ったプロの表示（proHUD）を、これに重ならない長さにする（B5）
    @State private var clusterHeight: CGFloat = 0
    @State private var importingLUT = false
    @State private var lutError: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // 写真は 4:3、ビデオは 16:9（design-spec §2 の S-01・S-02）
            // 全面 4:3（F36）のビデオは写真と同じ 4:3
            let previewHeight = min(width * (isVideo && !openGate ? 16 / 9 : 4 / 3), geo.size.height - Self.topBarHeight)
            // ビデオのプレビューは下の操作の後ろまで伸びるので、倍率などをその上に出す
            let controlsTop = geo.size.height - Self.controlsHeight
            // 写真（4:3）ではプレビューと下の操作のあいだに黒い帯が空く。倍率・LUT・写りの行と帯はそこへ下ろして、
            // プレビューを覆う分を減らす（負の値＝空いている高さ。利用者の指摘 2026-12-14）
            let covered = Self.topBarHeight + previewHeight - controlsTop
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: Self.topBarHeight)
                    ZStack {
                      // 切り取るのはプレビューと確認の表示だけ（下へはみ出す操作の行は切り取らない）
                      ZStack {
                        preview
                            .scaleEffect(x: desqueezeScale.width, y: desqueezeScale.height)
                            .scaleEffect(magnify ? 3 : 1)
                        if model.proActive, let img = model.assistFrame?.falseColor {
                            // 偽色（F34）。プレビューを覆う（記録には写らない）
                            AssistOverlay(image: img)
                                .frame(width: width, height: previewHeight)
                                .clipped()
                                .scaleEffect(x: desqueezeScale.width, y: desqueezeScale.height)
                                .scaleEffect(magnify ? 3 : 1)
                        }
                        if model.proActive, let mask = model.assistFrame?.zebraMask {
                            // 白とびの縞（F25）。斜めの縞がゆっくり流れる（LP と同じ）。記録には写らない
                            ZebraLayer(mask: mask)
                                .frame(width: width, height: previewHeight)
                                .clipped()
                                .scaleEffect(x: desqueezeScale.width, y: desqueezeScale.height)
                                .scaleEffect(magnify ? 3 : 1)
                        }
                        if model.proActive, let img = model.assistFrame?.overlay {
                            // ピントの縁取り（F25）。プレビューと同じ切り取り・同じ拡大で重ねる。記録には写らない
                            AssistOverlay(image: img)
                                .frame(width: width, height: previewHeight)
                                .clipped()
                                .scaleEffect(x: desqueezeScale.width, y: desqueezeScale.height)
                                .scaleEffect(magnify ? 3 : 1)
                        }
                      }
                      .frame(width: width, height: previewHeight)
                      .clipped()
                      overlays(size: CGSize(width: width, height: previewHeight), bottomInset: covered)
                    }
                    .frame(width: width, height: previewHeight)
                    // 写真（4:3）とビデオ（16:9）の切り替えで、プレビューの枠をいきなり変えずに伸び縮みさせる
                    // （そのあいだはカメラの組み直しをぼかしで隠している）
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: isVideo)
                    Spacer(minLength: 0)
                }
                VStack(spacing: 0) {
                    topBar(compact: width < Self.compactTopWidth)
                        .frame(height: Self.topBarHeight)
                    Spacer(minLength: 0)
                    VStack(spacing: 0) {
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
                        } else if let p = model.panoramaStatus {
                            panoramaRow(p)
                                .padding(.vertical, 8)
                        } else if !model.cam.recording {
                            modeRow
                                .padding(.vertical, 8)
                        }
                        Spacer(minLength: 0)
                        bottomRow
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                    .frame(height: Self.controlsHeight)
                }
            }
        }
        // カメラの操作は大きくしない（大きな文字でもプレビューを隠さない）。代わりに長押しで「大きな内容の表示」（design-spec §5・D1）。
        // シートは外側から出すので、この上限は掛からない（設定などは大きな文字に合わせて組み替わる）
        .dynamicTypeSize(...DynamicTypeSize.large)
        .overlay {
            // 録画中に画面を暗くする（F33）。操作を全部隠し、触れると元に戻る
            if model.screenDimmed && model.cam.recording {
                DimCover(start: model.recordStart) { model.screenDimmed = false }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        // カメラ画面だけ常に暗くする（シートとビューアはシステムの外観に従う）
        .environment(\.colorScheme, .dark)
        // 横に持ったとき、小さな部品だけを持ち方に合わせて回す（RotatesWithDevice）
        .environment(\.deviceTurn, deviceTurn)
        // 録画中は目盛りの振動を出さない（S3）
        .environment(\.hapticsMuted, model.cam.recording)
        .statusBarHidden(true)
        // プロ（F21〜F30）の変化を受ける（本体の式が長くなりすぎないよう、見えない部品にまとめた）
        .background(proObservers)
        .sheet(isPresented: $showSettings) {
            settingsSheet
        }
        .sheet(isPresented: $showFormat) {
            FormatSheet(model: model, settings: settings)
        }
        .sheet(isPresented: $showSlate) {
            SlateSheet(model: model, settings: settings)
        }
        .fullScreenCover(isPresented: $showDocs, onDismiss: {
            model.reviewingDocument = false
        }) {
            DocumentReviewScreen(doc: model.doc)
        }
        .onChange(of: showDocs) { _, now in
            if now { model.reviewingDocument = true }
        }
        // ビューア・書類のまとめ・設定を出しているあいだはカメラを止める（電池と熱。録画中は止めない。C1）
        .onChange(of: showViewer || showDocs || showSettings) { _, open in
            if open { model.pauseForOverlay() } else { model.resumeFromOverlay() }
        }
        .onChange(of: model.doc.retakeFinished) { _, _ in
            // 撮り直しが終わったら、まとめに戻って入れ替わったページを見せる（F67）
            showDocs = true
        }
        .alert("録画を保存しました", isPresented: Binding(
            get: { model.recordingAlert != nil },
            set: { if !$0 { model.recordingAlert = nil } }
        )) {
            Button("OK") { model.recordingAlert = nil }
        } message: {
            Text(model.recordingAlert ?? "")
        }
        // シート・ビューア・書類のまとめを開いているあいだは受けない（見えていないカメラで撮らない。音量ボタンは音量に戻る）
        // 音量ボタン・カメラコントロール（F10）。押し終えたときに撮る。
        // primary と secondary を分けて受ける（F65）：secondary（音量を上げるボタン。Apple の説明にはどのボタンかが書かれていないので実機で確かめる P127）は設定の役
        // https://developer.apple.com/documentation/swiftui/view/oncameracaptureevent(isenabled:primaryaction:secondaryaction:)
        // 録画中はシステムの既定の音（AirPods の軸を押したときなどに鳴る）を消す。マイクに入らないように（S2）
        // https://developer.apple.com/documentation/swiftui/view/oncameracaptureevent(isenabled:defaultsounddisabled:primaryaction:secondaryaction:)
        .onCameraCaptureEvent(isEnabled: !(showSettings || showFormat || showViewer || showDocs || showSlate),
                              defaultSoundDisabled: model.cam.recording, primaryAction: { event in
            if event.phase == .ended { model.hardwareShutter() }
        }, secondaryAction: { event in
            if event.phase == .ended { model.hardwareSecondary() }
        })
        .onChange(of: settings.photoResolution) { _, _ in model.applyConfig() }
        .onChange(of: settings.portrait48) { _, _ in model.applyConfig() }
        .onChange(of: settings.cinematic4K) { _, _ in model.applyConfig() }
        .onChange(of: settings.video) { _, _ in model.applyConfig() }
        .onChange(of: settings.timelapseResolution) { _, _ in model.applyConfig() }
        .onChange(of: settings.raw) { _, _ in model.applyConfig() }
        .onChange(of: settings.night) { _, _ in model.applyConfig() }
        .onChange(of: settings.longExposure) { _, _ in model.applyConfig() }
        .onChange(of: settings.bestShot) { _, _ in model.applyConfig() }
        // 全レンズ（F55）
        .onChange(of: settings.allLenses) { _, _ in model.applyConfig() }
        .onChange(of: settings.contentAwareDistortion) { _, _ in model.applyConfig() }
        .onChange(of: settings.burst) { _, _ in model.applyConfig() }
        .onChange(of: settings.lowLightVideoNR) { _, _ in model.applyConfig() }
        .onChange(of: settings.cinematicRefocus) { _, _ in model.applyConfig() }
        .onChange(of: settings.micChannels) { _, _ in model.applyConfig() }
        .onChange(of: settings.audioZoom) { _, _ in model.applyConfig() }
        .onChange(of: settings.subjectBoxes) { _, _ in model.applyConfig() }
        .onChange(of: settings.lensSwitchOnlyOnZoom) { _, _ in model.applyConfig() }
        .onChange(of: settings.handTimer) { _, _ in model.applyConfig() }
        .onChange(of: settings.autoVideoFrameRate) { _, _ in model.applyConfig() }
        // 構図のアドバイス（F47）
        .onChange(of: settings.compositionCoach) { _, _ in model.applyConfig() }
        .onChange(of: settings.aspect) { _, _ in model.applyConfig() }
        // 前のカメラの左右とレンズの歪み補正（F37）
        .onChange(of: settings.mirrorFront) { _, _ in model.applyConfig() }
        .onChange(of: settings.mixAudio) { _, _ in model.mixAudioChanged() }
        .onChange(of: settings.windNoise) { _, _ in model.windNoiseChanged() }
        .onChange(of: settings.distortionCorrection) { _, _ in model.applyConfig() }
        // レンズの汚れの検出（F38）
        .onChange(of: settings.smudgeNotice) { _, _ in model.applyConfig() }
        // 被写体の追従（F40）
        .onChange(of: settings.proTracking) { _, _ in model.applyConfig() }
        // LUT の帯は、モードを替えたとき・シートを開いたとき・ビューアへ行ったときに閉じる（design-spec §2）
        // 「写り」の帯（F19）も同じときに閉じる
        .onChange(of: settings.mode) { _, _ in closeStrips() }
        .onChange(of: settings.videoKind) { _, _ in closeStrips() }
        .onChange(of: settings.portrait) { _, _ in closeStrips() }
        .onChange(of: settings.pro) { _, _ in closeStrips() }
        .onChange(of: showFormat) { _, v in if v { closeStrips() } }
        .onChange(of: showSettings) { _, v in if v { closeStrips() } }
        .onChange(of: showViewer) { _, v in if v { closeStrips() } }
        // 録画中もプロの操作の帯は開いたまま（明るさ・ピント・WB は変えられる。design-spec §9）
        .onChange(of: model.cam.recording) { _, v in if v { lutOpen = false; lookOpen = false } }
        .fileImporter(isPresented: $importingLUT, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data]) { result in
            switch result {
            case .success(let url):
                do {
                    let info = try LUTStore.shared.importCube(from: url)
                    model.chooseLUT(info.id)
                } catch {
                    lutError = LUTError.message(for: error)
                }
            case .failure(let error):
                // ファイルを渡してもらえなかった（選ぶのをやめたときは何も出さず、元の状態のまま）
                let text = LUTError.message(for: error)
                if !text.isEmpty { lutError = text }
            }
        }
        .alert("LUT を読み込めませんでした", isPresented: Binding(get: { lutError != nil }, set: { if !$0 { lutError = nil } })) {
            Button("OK") { lutError = nil }
        } message: {
            Text(lutError ?? "")
        }
        .fullScreenCover(isPresented: $showViewer, onDismiss: {
            Task { await model.loadLatestThumbnail() }
        }) {
            ViewerScreen(library: model.library, host: model.host)
        }
        .onChange(of: model.flashCount) { _, _ in flash() }
        .onChange(of: model.wantsSettings, initial: true) { _, want in
            // ロック中の拡張から「設定」でアプリを開いたとき
            if want { showSettings = true; model.wantsSettings = false }
        }
        .onChange(of: model.wantsViewer, initial: true) { _, want in
            if want { showViewer = true; model.wantsViewer = false }
        }
        .onChange(of: model.recordStart != nil || model.countdown != nil, initial: true) { _, busy in
            // 三脚で触らずに録っていても、画面が自動で消えて録画が止まらないようにする
            model.host.keepAwake(busy)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                model.refreshSaveStatus()
                Task { await model.start() }
            case .background:
                model.stop()
                settings.flushWrites()
            default: break
            }
        }
        .task {
            // ロック中の拡張では画面が出ても active の合図が来ないことがある（ビルド 19 の実機で、カメラが動かなかった）。
            // Apple の見本 AVCam の拡張と同じく、画面が出たらすぐに動かす。
            // 動かさないままだとシステムに終了させられる（Apple の資料）
            if model.host.locked { await model.start() }
        }
        // 撮影場所はカメラが動いているあいだだけ追う（F11）
        .onChange(of: model.cam.running, initial: true) { _, _ in model.syncLocation() }
        .onChange(of: settings.location) { _, _ in model.syncLocation() }
        .onChange(of: model.location.status) { _, _ in model.syncLocation() }
        // 数値の帯（DESIGN.md の案 B）。帯を出すあいだだけ値を読む
        .onChange(of: settings.numbers || model.proActive, initial: true) { _, on in model.setNumbers(on) }
        .onChange(of: settings.level, initial: true) { _, on in
            level.setLevel(on)
        }
        // 長時間露光（F43）は、端末が止まっているかを見る（水準器を出していなくても）
        .onChange(of: model.motionWanted, initial: true) { _, on in level.setMotion(on) }
        .onChange(of: level.isLevel) { _, now in
            // 録画中は震わせない（マイクに振動の音が入らないように。S3）
            if now && settings.haptic && !model.cam.recording { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    private var settingsSheet: some View {
        SettingsScreen(settings: settings, photoOptions: model.cam.photoOptions, location: model.location,
                       openSystemSettings: model.openSystemSettings, deleteLUT: model.deleteLUT,
                       // プロの試験は写真の出力で撮るので、無音の備え（F69）では出さない
                       proTest: model.host.locked || !Experimental.enabled || !Experimental.proOffered || SilentFallback.framesOnly ? nil : ProTestHooks(library: model.library, begin: model.beginProTest, end: model.endProTest),
                       setPro: settingsSetPro,
                       controlsSupported: model.cam.pro.controlsSupported,
                       distortionSupported: model.cam.distortionCorrectionAvailable,
                       contentAwareSupported: model.cam.contentAwareAvailable,
                       lowLightNRSupported: model.cam.lowLightNRAvailable,
                       micChannelModes: model.cam.micChannelModes,
                       audioZoomSupported: model.cam.audioZoomAvailable,
                       autoFrameRateSupported: model.cam.autoFrameRateAvailable,
                       lensSwitchSupported: model.cam.lensSwitchSettable,
                       smudgeSupported: model.cam.smudgeDetectionAvailable,
                       recording: model.cam.recording,
                       resetSettings: settingsReset, model: model)
    }

    /// 設定の「設定を最初に戻す」（F37。ロック中の拡張では出さない。拡張の設定はアプリから渡されるため）
    private var settingsReset: (@MainActor () -> Void)? {
        if model.host.locked { return nil }
        let m = model
        return { m.resetSettings() }
    }

    /// 設定の「撮り方」（ロック中の拡張では出さない）
    private var settingsSetPro: (@MainActor (Bool) -> Void)? {
        // 提出用のビルドはおまかせだけ（撮り方の行を出さない）
        if model.host.locked || !Experimental.proOffered { return nil }
        let m = model
        return { on in m.setPro(on, fromSettings: true) }
    }

    /// プロの設定と状態が変わったとき
    private var proObservers: some View {
        Color.clear
            .onChange(of: settings.proPhoto48) { _, _ in model.applyConfig() }
            .onChange(of: settings.proBayer) { _, _ in model.applyConfig() }
            .onChange(of: settings.controlAssignment) { _, _ in model.applyConfig() }
            // カメラコントロールのつまみが全画面で出たら、操作の帯を閉じる（重ねない）
            .onChange(of: model.cam.pro.controlsFullscreen) { _, v in if v { proPanel = nil; magnify = false } }
            // 手動の値を自動に戻したときなどの知らせ（docs/06 §8.2）
            .onChange(of: model.cam.pro.noteCount) { _, _ in
                if let n = model.cam.pro.note { model.show(notice: n) }
            }
            .onChange(of: model.proActive) { _, on in if !on { proPanel = nil; magnify = false } }
            .onChange(of: settings.peakingColor) { _, _ in model.pushAssist() }
            .onChange(of: settings.zebraLevel) { _, _ in model.pushAssist() }
            .onChange(of: settings.lutLogMode) { _, _ in model.applyConfig() }
            // F33 撮影の基本
            .onChange(of: settings.videoCodec) { _, _ in model.applyConfig() }
            .onChange(of: settings.proResKind) { _, _ in model.applyConfig() }
            .onChange(of: settings.bitrate) { _, _ in model.applyConfig() }
            .onChange(of: settings.stabilization) { _, _ in model.applyConfig() }
            .onChange(of: settings.flicker) { _, _ in model.applyConfig() }
            .onChange(of: settings.timelapseInterval) { _, _ in model.pushTimelapse() }
            .onChange(of: settings.timelapseLength) { _, _ in model.pushTimelapse() }
            // F35 音の記録
            .onChange(of: settings.audioRecord) { _, _ in model.applyConfig() }
            // 録画を止めたら、録画中に選んだ確認の表示をつなぐ
            .onChange(of: model.cam.recording) { _, v in if !v { model.assistChanged() } }
    }

    private static let topBarHeight: CGFloat = 56
    /// モードの列とシャッターの列の高さ
    private static let controlsHeight: CGFloat = 148

    private var isVideo: Bool { settings.mode == .video }
    private var isDocument: Bool { settings.mode == .document }
    /// 全面 4:3 のビデオ（F36）
    private var openGate: Bool { isVideo && model.cam.video?.resolution == .openGate }
    /// タイムラプス（F33）
    private var isTimelapse: Bool { isVideo && model.timelapseOn }
    /// レンズの伸ばし（F36）を当てているときの倍率
    private var desqueezeFactor: Double? {
        model.proVideo && !model.dualRunning && settings.desqueeze > 0 ? settings.desqueeze : nil
    }
    /// 伸ばして見せる：記録の横（景色の横）を f 倍にする代わりに、景色の縦を 1/f にして全体を収める（余りは黒）
    private var desqueezeScale: CGSize {
        guard let f = desqueezeFactor else { return CGSize(width: 1, height: 1) }
        return model.capturesLandscape ? CGSize(width: 1 / f, height: 1) : CGSize(width: 1, height: 1 / f)
    }

    // MARK: - 上の行

    /// この幅より狭い画面（393pt・402pt など）では、上の行を詰める（U1）
    static let compactTopWidth: CGFloat = 420

    private func topBar(compact: Bool) -> some View {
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
                    if showsAspect && aspect { aspectChip }
                    if isTimelapse { TimelapseIntervalChip(settings: settings) }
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

    /// 部品を回す角度（記録の向きから。前後同時撮影は縦のまま）
    private var deviceTurn: Double {
        DeviceTurn.degrees(captureAngle: model.captureAngle, dual: model.dualRunning)
    }

    /// 数値の帯の値を長押しして戻す（帯を開かずに 1 つだけ。ProTopBand.reset）
    private func resetPro(_ panel: ProPanel) {
        switch panel {
        case .iso: model.setISO(nil)
        case .shutter: model.setShutter(nil)
        case .aperture: model.setAperture(nil)
        case .wb: model.setWhiteBalance(kelvin: nil, tint: 0)
        case .focus: model.setLensPosition(nil)
        case .ev:
            // SS と ISO が両方手動のあいだは露出計なので、両方を自動に戻す。それ以外は露出補正を 0 に
            let m = model.cam.pro.manual
            if m.duration != nil && m.iso != nil { model.autoExposure() } else { model.setBias(0) }
        case .view: break
        }
    }

    private func closeStrips() {
        lutOpen = false
        lookOpen = false
        proPanel = nil
        magnify = false
    }

    /// 縦横比を使うか（F14）。写真のモードで、ProRAW でないとき
    private var showsAspect: Bool { settings.mode == .photo && !model.rawOn && !model.bayerOn && !model.panoramaOn }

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
        Button {
            showFormat = true
        } label: {
            Text(formatText)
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
        .accessibilityValue(formatText)
        .accessibilityShowsLargeContentViewer { Text(formatText) }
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

    // MARK: - プレビュー

    /// カメラの画。App Store のスクリーンショット用の場面（シミュレータだけ。StoreDemo）では、渡した画像を出す
    @ViewBuilder
    private var previewCore: some View {
        if let image = StoreDemo.image {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped().accessibilityHidden(true)
        } else {
                PreviewView(
                    session: model.engine.session,
                    onLayer: { model.attach(previewLayer: $0) },
                    onTap: { p, device in
                        // 写りの帯が開いているあいだのタップは、帯を閉じる（閉じ方が分からないため。2026-12-22）
                        if lookOpen { lookOpen = false } else { model.tap(at: p, devicePoint: device) }
                    },
                    onLongPress: { model.longPress(at: $0, devicePoint: $1) },
                    onVerticalDrag: { model.verticalDrag($0, ended: $1) },
                    onPinch: { model.pinch($0, at: $1, ended: $2) },
                    switching: model.switching,
                    flip: model.switchFlip,
                    reduceMotion: reduceMotion,
                    pro: model.proActive
                )
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch model.permission {
        case .denied:
            noPermission
        default:
            previewCore
            .background(Theme.surf)
            .overlay {
                // 前後同時撮影（F16）：2 つのカメラを合成したプレビュー
                // カメラごとの同時撮影（F68）は選んだカメラを並べたプレビュー（描く層を持ち替えるので、切り替えで作り直す）
                if model.dualRunning {
                    FramePreview(presenter: model.quadRunning ? model.quad.presenter : model.dual.presenter)
                        .id(model.quadRunning)
                        .background(Color.black)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                // LUT を当てたプレビュー（F15）。同じ大きさ・同じ切り取りで上に重ね、操作は下のプレビューが受ける
                // 写り（F19）も同じ画面に出す（LUT を選んでいなくても、写りを選んでいれば重ねる）
                if (model.lutActive || model.lookActive) && !model.dualRunning && !model.cam.lutMonitorFailed {
                    FramePreview(presenter: model.engine.lut.presenter)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                // LUT・写り・同時撮影の画面は下のプレビューの上に重なるので、切り替えのぼかしも上から掛ける
                // （掛けないと、組み直しのあいだ止まったコマや黒いコマがそのまま見える）
                if model.switching && (model.lutActive || model.lookActive || model.dualRunning) {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: model.switching)
        }
    }

    private var noPermission: some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(Theme.dim)
                .accessibilityHidden(true)
            Text("カメラを使えません")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text("設定アプリで、Sotto に\nカメラの使用を許可してください。")
                .font(.subheadline)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
            Button("設定アプリを開く") { model.openSystemSettings() }
                .font(.body.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 28)
                .frame(minHeight: 44)
                .background(Capsule().fill(Theme.ink))
                .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surf)
    }

    @ViewBuilder
    private func overlays(size: CGSize, bottomInset: CGFloat) -> some View {
        if model.permission == .allowed {
            ZStack {
                if isVideo, let z = settings.safeZone.insets {
                    SafeZoneOverlay(insets: z, name: settings.safeZone.name)
                }
                // カメラごとの同時撮影（F68）は並べて出すので、画面全体の覆いは出さない（縦横比は保存する 1 枚ずつに当てる）
                if showsAspect && settings.aspect != .r4x3 && !model.quadRunning {
                    AspectMask(aspect: settings.aspect).allowsHitTesting(false)
                }
                // 構図の線と枠（F32）。書類では出さない。縦横比で切り抜くあいだ、線は切り抜きの内側に描き、枠は出さない
                // パノラマ（F45）のあいだは、真ん中の帯と重なるので線と枠・水準器を出さない（A10）
                if !isDocument && !magnify && !model.quadRunning && !panoramaShown && (settings.grid || settings.guideFrame != .off) {
                    let cropped = showsAspect && settings.aspect != .r4x3
                    GuideOverlay(line: settings.grid ? settings.guideLine : nil, turn: settings.guideTurn,
                                 frame: cropped || settings.guideFrame.isSocial ? .off : settings.guideFrame,
                                 area: cropped ? AspectMask.rect(aspect: settings.aspect, in: size) : nil,
                                 landscape: model.capturesLandscape,
                                 color: settings.guideColor.color, opacity: Double(settings.guideOpacity) / 100,
                                 safe: CGFloat(settings.safeArea) / 100)
                }
                if openGate && !magnify {
                    // 全面 4:3（F36）：9:16 と 16:9 の切り出しの目安
                    OpenGateGuides(landscape: model.capturesLandscape)
                }
                if showsAssignButtons && !proLandscape {
                    // 割り当てたボタン（F36）：プレビューの右端に縦に 3 つ。下の操作に隠れていない範囲の真ん中に置く（B4。スコープは左下なので重ならない）
                    HStack {
                        Spacer()
                        AssignButtonsColumn(actions: settings.assignButtons, isOn: { model.assignOn($0) },
                                            run: { runAssign($0) })
                            .padding(.trailing, 12)
                    }
                    .padding(.bottom, max(bottomInset, 0))
                }
                if isDocument, let q = model.doc.quad {
                    DocQuadOverlay(quad: q, size: size)
                }
                if settings.level && !isDocument && !magnify && !panoramaShown {
                    // 傾きは毎秒 30 回変わるので、小さな部品の中で読む（カメラ画面の全体を作り直さない。C4）
                    LevelReader(level: level) { l in
                        if !l.flat {
                            LevelMark(angle: l.angle, isLevel: l.isLevel)
                                .position(x: size.width / 2, y: size.height / 2)
                                .allowsHitTesting(false)
                        }
                    }
                }
                if panoramaShown {
                    // パノラマ（F45）：プレビューの真ん中の細長い帯に、つないだ画と動かす向きの矢印（上下のずれに付いて動く）
                    PanoramaGuide(status: model.panoramaStatus, bandWidth: (size.width * 0.72).rounded(),
                                  hintWidth: max(size.width - 48, 0))
                        .position(x: size.width / 2, y: size.height / 2)
                        .allowsHitTesting(false)
                }
                if model.quadRunning {
                    QuadLabels(lenses: model.cam.quadLenses, zoom: model.cam.lensZoom) { model.zoomLens($0, to: $1) }
                } else if model.dualRunning {
                    // 写真（F48）で縦横比を切り抜くときは、小窓は切り抜きの枠の角に置く（保存する写真と同じ位置）
                    let area = model.dualPhotoOn && settings.aspect != .r4x3
                        ? AspectMask.rect(aspect: settings.aspect, in: size) : CGRect(origin: .zero, size: size)
                    PiPHandle(spot: settings.dualCorner, area: area,
                              floor: min(area.maxY, size.height - max(bottomInset, 0)), swapped: model.dualSwapped) {
                        model.moveDual(to: $0, save: $1)
                    }
                    let big: QuadCamera.Lens = model.dualSwapped ? .front : .wide
                    if let z = model.cam.lensZoom[big] {
                        LensTag(name: nil, zoom: z) { model.zoomLens(big, to: 1) }
                            .position(x: size.width / 2, y: size.height - max(bottomInset, 0) - 28)
                    }
                }
                // 顔・体・犬猫の枠（F63）。タップは下のプレビューが受け、枠の中なら CameraModel.tap がその物に合わせる
                // 枠は届くたびに動くので、小さな部品の中で読む（C4）
                if model.cam.subjectBoxes && !model.dualRunning {
                    SubjectBoxesLayer(model: model)
                }
                if model.cam.tracking {
                    TrackLayer(model: model, reduceMotion: reduceMotion)
                }
                if let p = model.focusPoint {
                    FocusBox(locked: model.cam.locked, bias: model.cam.exposureBias)
                        .position(p)
                        .id(model.focusStamp)
                        .allowsHitTesting(false)
                }
                if proLandscape {
                    // 横に持ったプロ（B5）：数値の帯・2 行目・凡例・スコープ・下の情報の帯を、持ち方に合わせて回した 1 枚にまとめる
                    proHUD(size: size, bottomInset: bottomInset)
                }
                VStack(spacing: 8) {
                    if proLandscape {
                        // 数値の帯などは proHUD に出している
                    } else if model.proActive && model.cam.running {
                        // プロ（F21。案 A）：数値の帯を常に出し、左端にプロの切り替え
                        proBand(width: size.width)
                            // プレビューの上端に接する（LP のファインダーの上の行と同じ）
                            .padding(.top, -12)
                    } else {
                        if model.showsProToggle {
                            // おまかせ：プレビューの左上に「プロ」
                            HStack {
                                ProToggle(on: false) { model.setPro(true) }
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                        }
                        if showsNumbers, let e = model.exposure {
                            NumbersTopBand(reading: e, video: isVideo ? model.cam.video : nil)
                        }
                    }
                    if isVideo && model.cam.lutMonitor && !model.proActive {
                        // Log を LUT の色で見ている（F28）。録画中も残す。プロでは数値の帯の 2 行目の印で出す（B4）
                        HStack {
                            chip(Text("表示は LUT・記録は Log"))
                                .accessibilityLabel("表示は LUT、記録は Log")
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                    }
                    // 操作の帯を開いているあいだは、帯が収まるように凡例を隠す（B4）
                    if showsLegend && !proLandscape {
                        FalseColorLegend()
                    }
                    if let f = desqueezeFactor, !model.proActive {
                        HStack {
                            DesqueezeChip(factor: f)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                    }
                    if isTimelapse && model.cam.recording {
                        TimelapseStatus(frames: model.timelapseFrames, videoSeconds: model.timelapseVideoSeconds,
                                        remaining: { model.timelapseRemaining })
                    }
                    // 注意・知らせ・状態は、大事な順に 2 つまで（B4）
                    ForEach(topNotes, id: \.self) { note in
                        topNoteView(note)
                    }
                    Spacer()
                    if !isVideo && !isDocument, let code = model.readCode {
                        CodeBanner(code: code, copy: model.copyQR, open: model.openQR)
                    }
                    if isDocument && model.doc.waiting {
                        chip(Text("そのまま動かさないでください"))
                    }
                    if showsScopes, !proLandscape, let f = model.assistFrame {
                        scopes(f)
                    }
                    // ここから下の固まりの高さを測る（横に持ったプロの表示を、これに重ならない長さにする。B5）
                    VStack(spacing: 8) {
                    if proPanel == .view, model.proActive, model.cam.running {
                        ProViewStrip(settings: settings, video: isVideo, assistNote: assistNote,
                                     orientationLocked: model.cam.pro.orientationLocked,
                                     setOrientationLock: { model.setOrientationLock($0) },
                                     assistWarning: assistWarning,
                                     close: { closeStrips() },
                                     changed: { model.assistChanged() })
                    } else if let panel = proPanel, model.proActive, model.cam.running {
                        ProStrip(panel: panel, pro: model.cam.pro, reading: model.exposure,
                                 fps: isVideo ? model.cam.video?.fps : nil,
                                 bias: model.cam.exposureBias, minBias: model.cam.minBias, maxBias: model.cam.maxBias,
                                 setShutter: { model.setShutter($0) }, setISO: { model.setISO($0) },
                                 autoExposure: { model.autoExposure() }, setBias: { model.setBias($0) },
                                 setFocus: { model.setLensPosition($0) },
                                 setAperture: { model.setAperture($0) },
                                 setWB: { model.setWhiteBalance(kelvin: $0, tint: $1) },
                                 lockWB: { model.lockWhiteBalanceToCurrent() },
                                 focusEditing: { magnify = $0 },
                                 // ピント送りは無音を確かめるまで Experimental.enabled のときだけ（A1）
                                 rackRow: !Experimental.enabled ? nil : RackFocusRow(positions: settings.rackPositions,
                                                       current: model.cam.pro.manual.lensPosition ?? model.exposure?.lensPosition,
                                                       duration: settings.rackDuration,
                                                       go: { model.rackFocus(slot: $0) },
                                                       store: { model.storeRack(slot: $0) },
                                                       setDuration: { settings.rackDuration = $0 }),
                                 // 使えないフォーマットでも、オンのままならボタンを出す（オフに戻せるように）
                                 tracking: model.cam.trackingAvailable || settings.proTracking ? settings.proTracking : nil,
                                 trackingUsable: model.cam.trackingAvailable,
                                 trackingLocked: model.cam.recording,
                                 setTracking: { settings.proTracking = $0 },
                                 close: { closeStrips() })
                    }
                    if lutOpen && showsLUT {
                        LUTStrip(store: LUTStore.shared, selected: model.lutInfo?.id,
                                 strength: model.lutStrength,
                                 choose: { model.chooseLUT($0) },
                                 setStrength: { model.setLUTStrength($0) },
                                 importFile: model.host.locked ? nil : { importingLUT = true },
                                 logMode: model.lutLogChoice ? $settings.lutLogMode : nil,
                                 note: model.lutStripNote)
                    }
                    if lookOpen && showsLook {
                        LookStrip(lensSide: $settings.lookLensSide, look: model.lookSelection,
                                  lensNote: lensNote, bokeh: model.cam.portrait && model.cam.depth,
                                  blocked: model.lookLimitNote, lensBlocked: model.lensBlockedNote,
                                  eraBlocked: { model.eraBlockedNote($0) },
                                  showsFilms: model.filmShown,
                                  filmBlocked: { model.filmBlockedNote($0) },
                                  showsComputed: model.computedLensShown,
                                  computedBlocked: { model.computedLensBlockedNote($0) },
                                  setAperture: { model.setLookAperture($0) },
                                  dateOn: settings.eraDate,
                                  chooseBody: { model.chooseBody($0) },
                                  chooseLens: { model.chooseLens($0) },
                                  setStrength: { model.setLookStrength($0, lens: settings.lookLensSide) },
                                  setDate: { model.setEraDate($0) },
                                  restingBody: model.restingBody, restingLens: model.restingLens)
                    }
                    if showsVideoDate {
                        // ビデオでは記録の右下の日付がシャッターの列に隠れるので、画面では下の行の上の右端に出す（design-spec F20）
                        VideoDateMark()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.trailing, 20)
                            .padding(.bottom, 6)
                    }
                    ZStack {
                        if model.cam.zoomPresets.count > 1 && !isDocument && !lutOpen && !(lookOpen && showsLook) && proPanel == nil {
                            ZoomPill(presets: model.cam.zoomPresets, active: model.activePreset, current: model.cam.displayZoom,
                                     captions: model.cam.pro.lens == nil ? nil : model.cam.pro.lenses.map(\.lens.name)) {
                                model.selectZoom($0)
                            }
                        }
                        if showsLUT || lutOff != nil {
                            // 倍率のカプセルと 12pt 以上空ける。入りきらない名前は末尾を省く（design-spec §2）
                            let pillWidth = Double(max(model.cam.zoomPresets.count, 1)) * 50 + 12
                            let maxWidth = max(72, (size.width - pillWidth) / 2 - 16 - 12)
                            // 使えない撮り方では消さずに薄くして残し、押すと理由を出す（A2）
                            LUTButton(name: model.lutActive ? model.lutInfo?.name : nil, open: lutOpen, maxWidth: maxWidth,
                                      monitorOnly: model.cam.lutMonitor, off: lutOff) {
                                if let why = lutOff { model.show(notice: why); return }
                                lutOpen.toggle()
                                if lutOpen { lookOpen = false; proPanel = nil }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 16)
                        }
                        if showsLook || lookOff != nil {
                            LookButton(look: model.lookSelection, open: lookOpen, off: lookOff) {
                                if let why = lookOff { model.show(notice: why); return }
                                lookOpen.toggle()
                                if lookOpen { lutOpen = false; proPanel = nil }
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.trailing, 16)
                        }
                    }
                    // 日付を写し込むあいだ（F20）は、プレビューの右下の日付を隠さないように下の行を上げる
                    .padding(.bottom, dateLift(size: size))
                    if showsNumbers && !proLandscape {
                        bottomBand
                    }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { clusterHeight = $0 }
                }
                .padding(.top, 12)
                .padding(.bottom, 12 + bottomInset)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: model.coachHint)
                // 構図のアドバイスは少しのあいだで消えるので、VoiceOver でも読む（録画中は声が入るので読まない。U9）
                .onChange(of: model.coachHint) { _, h in
                    // 2 つまでの枠に入って、画面に出ているときだけ読む
                    if let h, topNotes.contains(.coach(h)), !model.cam.recording, UIAccessibility.isVoiceOverRunning {
                        UIAccessibility.post(notification: .announcement, argument: "構図のアドバイス、\(h)")
                    }
                }
                if let c = model.countdown {
                    Text("\(c)")
                        .font(.system(size: 96, weight: .semibold, design: .default).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .shadow(color: .black.opacity(0.4), radius: 8)
                        .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                        .rotatesWithDevice()
                        .accessibilityLabel("あと \(c) 秒")
                        .allowsHitTesting(false)
                }
                Color.black.opacity(dimOpacity).allowsHitTesting(false)
                if frameFlash {
                    Rectangle().strokeBorder(Theme.ink, lineWidth: 6).allowsHitTesting(false)
                }
            }
        }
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
    private func panoramaRow(_ p: PanoramaStatus) -> some View {
        HStack(spacing: 16) {
            Button("やめる") { model.cancelPanorama() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.plain)
        }
        .frame(minHeight: 44)
    }

    /// 日付の写し込み（F20）がオンのあいだ、下の行（LUT・倍率・写り）を上げる量。
    /// 縦横比で切り抜くときは、切り抜いた枠の右下に日付が出るので、枠の下の帯の分も上げる（枠の内側で同じだけ上げる）
    private func dateLift(size: CGSize) -> CGFloat {
        guard model.lookSelection.date, !(lookOpen && showsLook), !isVideo else { return 0 }
        var band: CGFloat = 0
        if showsAspect && settings.aspect != .r4x3, size.width > 0, size.height > 0 {
            // AspectMask と同じ枠（縦持ちの短い辺÷長い辺 = 幅÷高さ）
            let r = settings.aspect.shortOverLong
            if size.width / size.height <= r { band = max(0, (size.height - size.width / r) / 2) }
        }
        return 26 + band
    }

    /// ビデオの日付を画面に重ねるか（F20。同時撮影は合成した画に入れるので重ねない）
    private var showsVideoDate: Bool {
        isVideo && model.lookSelection.date && !model.dualRunning && !(lookOpen && showsLook) && model.cam.running
    }

    /// パノラマ（F45）の帯をプレビューの真ん中に出している
    private var panoramaShown: Bool { model.panoramaStatus != nil || (model.panoramaOn && model.cam.running) }

    /// 数値の帯を出すか。書類と前後同時撮影では出さない（同時撮影は小窓と重なるため。値も 1 台分しか読めない）
    /// プロのあいだは常に出す（設定の「数値を表示」はおまかせのときだけ効く。docs/06 §7.3）
    private var showsNumbers: Bool { (settings.numbers || model.proActive) && !isDocument && !model.dualRunning && model.cam.running }

    /// ヒストグラム・ウェーブフォームを出すか。LUT・写りの帯を開いているあいだは、右端の割り当てたボタンと重なるので隠す
    /// プロの操作の帯・表示の帯を開いているあいだも、帯が収まるように隠す（B4）
    private var showsScopes: Bool {
        model.proActive && model.cam.running && (settings.histogram || settings.waveform)
            && !stripOpen && !magnify && !isDocument
    }

    /// 下の情報の帯（残り・電池・音のレベル・傾き）
    private var bottomBand: some View {
        // 傾き・音のレベルは細かく変わるので、小さな部品の中で読む（C4）
        LevelReader(level: level) { l in
            NumbersBottomBand(remaining: model.remainingText, battery: model.batteryText,
                              // 角度の数字は、傾いているあいだだけ（水平のときは出さない。B4）
                              angle: settings.level && !l.flat && !l.isLevel ? l.angle : nil,
                              audio: isVideo && model.proActive ? model.audioLevels : nil,
                              ppm: settings.audioMeter == .ppm, reference: Float(settings.audioReference))
        }
    }

    /// フォルスカラーの凡例を出すか。操作の帯を開いているあいだは、帯が収まるように隠す（B4）
    private var showsLegend: Bool {
        model.proActive && settings.falseColor && settings.falseColorLegend && model.assistFrame?.falseColor != nil && !stripOpen
    }

    /// 割り当てたボタン（F36）を出すか。帯を開いているあいだは隠す
    private var showsAssignButtons: Bool {
        model.proActive && model.cam.running && !stripOpen && !isDocument && !magnify && !model.dualRunning
    }

    /// 横に持ったプロ（B5）：プロの表示を持ち方に合わせて回す。上下逆さ（180 度）は縦の並びのまま
    private var proLandscape: Bool {
        model.proActive && model.cam.running && !isDocument && abs(deviceTurn) == 90
    }

    /// 横に持ったプロの表示（B5）。プレビューの「高さ×幅」の入れ物に、数値の帯・2 行目・凡例・割り当てたボタン・スコープ・下の情報の帯を横長に並べ、
    /// 入れ物ごと持ち方の角度だけ回す（回した見た目のとおりに押せる）。長い辺は、下の固まり（操作の帯・倍率・LUT・写り）に重ならない長さにする。
    /// 中の部品は入れ物といっしょに回るので、部品ごとの回転（rotatesWithDevice）は止める
    private func proHUD(size: CGSize, bottomInset: CGFloat) -> some View {
        let long = max(size.height - max(12 + bottomInset + clusterHeight + 8, 0), 240)
        return VStack(spacing: 6) {
            proBand(width: long)
            if showsLegend {
                FalseColorLegend()
            }
            Spacer(minLength: 0)
            if showsScopes, let f = model.assistFrame {
                scopes(f)
            }
            if showsNumbers {
                bottomBand
            }
        }
        .overlay(alignment: .trailing) {
            if showsAssignButtons {
                AssignButtonsColumn(actions: settings.assignButtons, isOn: { model.assignOn($0) },
                                    run: { runAssign($0) })
                    .padding(.trailing, 12)
            }
        }
        .environment(\.deviceTurn, 0)
        .frame(width: long, height: size.width)
        .rotationEffect(.degrees(deviceTurn))
        .frame(width: size.width, height: long)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// 帯（プロの操作・表示、LUT、写り）を 1 つでも開いている
    private var stripOpen: Bool { proPanel != nil || lutOpen || lookOpen }

    /// オンにした確認の表示を、録画中なのでいまは出せないときの注意（B4。切り替えたボタンの近くに出す）
    private var assistWarning: String? {
        model.assistOptions.any && !model.cam.pro.assistAttached && !model.cam.pro.assistFailed && model.cam.recording
            ? "録画中は出せません。録画を止めると出ます" : nil
    }

    /// 割り当てたボタンを押した。確認の表示をオンにしたのに録画中で出せないときは、その場で知らせる（B4）
    private func runAssign(_ a: AssignAction) {
        model.runAssign(a)
        let assist: Set<AssignAction> = [.falseColor, .zebra, .peaking, .meter, .waveform]
        if assist.contains(a), model.assignOn(a), let w = assistWarning { model.show(notice: w) }
    }

    /// 「プロ」の長押しの「全部を自動に」（B4）：手動にした値（フォーカス・絞り・ISO・シャッター・WB）を自動へ、露出補正を 0 へ
    private func autoAllPro() {
        let m = model.cam.pro.manual
        if m.duration != nil || m.iso != nil { model.autoExposure() }
        if m.aperture != nil { model.setAperture(nil) }
        if m.kelvin != nil { model.setWhiteBalance(kelvin: nil, tint: 0) }
        if m.lensPosition != nil { model.setLensPosition(nil) }
        model.setBias(0)
        model.show(notice: "全部を自動に戻しました")
    }

    /// プロの数値の帯（1 行目）と、その下の 2 行目（スレート・タイムコード・状態の印・白とび・無音の印）
    private func proBand(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ProTopBand(reading: model.exposure, manual: model.cam.pro.manual,
                       fps: isVideo ? model.cam.video?.fps : nil,
                       showsToggle: model.showsProToggle, showsView: true,
                       compact: width < 420,
                       apertureAvailable: Experimental.enabled && !model.cam.pro.ranges.apertureStops.isEmpty,
                       exposureEditable: model.manualExposureAllowed, open: proPanel,
                       toggle: { model.setPro(false) },
                       select: { p in
                           lutOpen = false
                           lookOpen = false
                           magnify = false
                           proPanel = proPanel == p ? nil : p
                       },
                       reset: { resetPro($0) },
                       autoAll: { autoAllPro() })
            // 白とびの数字は、スコープを出していないときだけ（スコープで読めるので二重に出さない。B4）
            ProStatusRow(clipPercent: showsScopes ? nil : model.assistFrame?.clipPercent) {
                proStatusItems
            }
        }
    }

    /// 2 行目の左：スレートとタイムコード（プロのビデオ。帯を開いているあいだは隠す）、向きの固定・LUT の表示・デスクイーズの印
    @ViewBuilder
    private var proStatusItems: some View {
        if model.proVideo && !model.dualRunning && !stripOpen {
            // 録画中はスレートを開かない（シートを開くと音量ボタン・カメラコントロールで止められなくなる。
            // スレートは次の録画に入る情報なので、録り終えてから変える）
            if !model.cam.recording {
                SlateChip(slate: settings.slate, compact: true) { showSlate = true }
            }
            TimecodeChip(recording: model.cam.recording, fps: model.timecodeFps,
                         seconds: { model.currentTimecodeSeconds(at: $0) })
        }
        if model.cam.pro.orientationLocked {
            ProStateMark(symbol: "lock.rotation", text: model.capturesLandscape ? "横" : "縦",
                         spoken: model.capturesLandscape ? "向きを横で固定" : "向きを縦で固定")
        }
        if isVideo && model.cam.lutMonitor {
            // Log を LUT の色で見ている（F28）。録画中も残す
            ProStateMark(symbol: "eye", text: "LUT", spoken: "表示は LUT、記録は Log")
        }
        if let f = desqueezeFactor {
            ProStateMark(symbol: "arrow.left.and.right", text: Desqueeze.name(f),
                         spoken: "デスクイーズ \(Desqueeze.name(f))。記録は伸ばしません")
        }
    }

    /// ヒストグラム・ウェーブフォーム（プレビューの左下。120×60。B4）。両方オンのときは 1 つだけ出し、押すと入れ替える
    @ViewBuilder
    private func scopes(_ f: AssistFrame) -> some View {
        let hist = settings.histogram && f.histogram.count == 4
        HStack(alignment: .bottom, spacing: 8) {
            if hist, settings.waveform, let img = f.waveform {
                Group {
                    if scopeSwap {
                        WaveformScope(image: img, clipPercent: f.clipPercent)
                    } else {
                        HistogramScope(frame: f)
                    }
                }
                .frame(width: 120, height: 60)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.8))
                        .padding(4)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .onTapGesture { scopeSwap.toggle() }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(scopeSwap ? "ダブルタップでヒストグラムに替えます" : "ダブルタップでウェーブフォームに替えます")
            } else if hist {
                HistogramScope(frame: f)
                    .frame(width: 120, height: 60)
            } else if settings.waveform, let img = f.waveform {
                WaveformScope(image: img, clipPercent: f.clipPercent)
                    .frame(width: 120, height: 60)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    /// プレビューの上に出す注意・知らせ・状態（B4）。大事な順（注意 > 知らせ > 状態）に並べ、出すのは 2 つまで
    private enum TopNote: Hashable {
        // 注意（琥珀の帯）
        case lutFailed, saveDenied, failure(String), stopped(String), lowSpace(Int), hotLook, hotRecording
        // 知らせ
        case retake(Int), notice(String), spatial, portrait(String), coach(String)
        // 状態
        case docEmpty, locked, magnify
    }

    private var topNotes: [TopNote] {
        var n: [TopNote] = []
        if isVideo && model.cam.lutMonitorFailed { n.append(.lutFailed) }
        // 写真アプリへの保存を断られていると、撮っても残らない。撮る前に気づけるように出し続ける（A5）
        if model.photoSaveDenied { n.append(.saveDenied) }
        // 失敗の知らせ（A7）：時間で消さず、次の知らせにも上書きされない。閉じるまで残す
        if let f = model.failure { n.append(.failure(f)) }
        // 着信・ほかのアプリ・画面の分割・熱で止まったとき、プレビューが止まった理由を出す（中断が終われば消える）
        if let why = model.cam.interruption, !model.cam.running { n.append(.stopped(why)) }
        if let m = model.lowSpaceMinutes, isVideo { n.append(.lowSpace(m)) }
        // 録画中は写りを変えない（軽くしない）ので、待機中だけ出す。録画中に熱くなったら、止まる前に知らせる
        if model.cam.hot && model.lookActive && !model.cam.recording {
            n.append(.hotLook)
        } else if model.cam.hot && model.cam.recording {
            n.append(.hotRecording)
        }
        // 撮り直し（F67）：どのページを入れ替えるかを出し、やめられるようにする
        if isDocument, let target = model.doc.retakeID, let i = model.doc.pages.firstIndex(where: { $0.id == target }) {
            n.append(.retake(i))
        }
        if let t = model.notice { n.append(.notice(t)) }
        // 空間ビデオは横向きでだけ録る（B9）
        if model.spatialNeedsLandscape && !model.cam.recording && model.cam.running && model.notice == nil { n.append(.spatial) }
        if let t = portraitHint, model.notice == nil { n.append(.portrait(t)) }
        // 構図のアドバイス（F47）：1 つだけ、少しのあいだ出して消える
        if let h = model.coachHint, model.notice == nil, !isVideo { n.append(.coach(h)) }
        if isDocument && model.doc.quad == nil { n.append(.docEmpty) }
        if model.cam.locked { n.append(.locked) }
        if magnify { n.append(.magnify) }
        // 押した結果の知らせは、ほかの注意が 2 つ出ていても必ず見せる
        if n.count > 2, let i = n.firstIndex(where: { if case .notice = $0 { true } else { false } }), i >= 2 { return [n[0], n[i]] }
        return Array(n.prefix(2))
    }

    @ViewBuilder
    private func topNoteView(_ note: TopNote) -> some View {
        switch note {
        case .lutFailed:
            WarnBand(text: "LUT を表示に当てられません。記録は Log です")
        case .saveDenied:
            SaveDeniedBand(open: model.openSystemSettings)
        case .failure(let f):
            FailureBand(text: f) { model.clearFailure() }
        case .stopped(let why):
            WarnBand(text: why)
        case .lowSpace(let m):
            WarnBand(text: m > 0 ? "空きが少ない　残り約 \(m) 分" : "空きが少ない　残り 1 分未満")
        case .hotLook:
            WarnBand(text: "熱いので、写りを軽くしています")
        case .hotRecording:
            WarnBand(text: "熱いので、録画が止まることがあります")
        case .retake(let i):
            HStack(spacing: 4) {
                Text("\(i + 1) ページ目を撮り直します")
                    .padding(.leading, 14)
                Button("やめる") { model.doc.cancelRetake() }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .accessibilityHint("撮り直さずに、次に撮った分をページに足します")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .camGlass(Capsule())
        case .notice(let t):
            chip(Text(t))
        case .spatial:
            chip(Label(CaptureEngine.spatialLandscapeNote, systemImage: "rotate.right"))
        case .portrait(let t):
            // 出たまま残さない：文が替わるたびに 4 秒だけ出す（A9）。理由は「写り」の帯の説明の行でも読める
            BriefChip(key: t, seconds: 4) { chip(Text(t)) }
        case .coach(let h):
            chip(Text(h))
                .transition(.opacity)
                .accessibilityLabel("構図のアドバイス、\(h)")
        case .docEmpty:
            chip(Text("紙を画面に入れてください"))
        case .locked:
            // おまかせはやさしい言葉、プロはカメラの用語（A21）
            chip(Label("AE/AF ロック中・タップで解除", systemImage: "lock.fill"))
        case .magnify:
            chip(Text("拡大 3×"))
        }
    }

    /// 確認の表示を出せないときの理由（表示の帯の注意の行）
    private var assistNote: String? {
        if model.cam.pro.assistFailed { return "この記録形式では、確認の表示を出せません" }
        if model.assistOptions.any && !model.cam.pro.assistAttached && model.cam.recording { return "録画を止めると出ます" }
        return "どれもプレビューに重ねるだけで、写真とビデオには写りません"
    }

    /// LUT のボタンを出すか：写真（ProRAW 以外）とふつうのビデオ。録画中は出さない（F15・design-spec §2）
    private var showsLUT: Bool { model.lutAllowed && !model.cam.recording && model.cam.running }

    /// 「写り」のボタンを出すか（F19）：写真（ProRAW 以外）・ポートレート・ふつうのビデオ・前後同時撮影。録画中とロック中の拡張では出さない
    private var showsLook: Bool { model.lookAllowed && !model.cam.recording && model.cam.running }

    /// LUT・写りのボタンを薄くして残すときの理由（A2）。録画中・カメラが止まっているあいだは出さない（ボタンも出さない）
    private var lutOff: String? { !model.cam.recording && model.cam.running && model.panoramaStatus == nil ? model.lutOffReason : nil }
    private var lookOff: String? { !model.cam.recording && model.cam.running && model.panoramaStatus == nil ? model.lookOffReason : nil }

    /// ポートレートのあいだ、背景のボケがどうなるかを 1 行で伝える。
    /// 画面のボケは粗い奥行きで計算した目安で、撮った写真とは境目が少し違う（docs/02 F19）。出せないときは理由を添える
    private var portraitHint: String? {
        guard model.cam.portrait, model.cam.running, model.countdown == nil else { return nil }
        if !model.cam.depth { return "奥行きを測れないため、背景はぼけません" }
        if !model.lookAllowed || model.lookSelection.lens == nil { return "「写り」でレンズを選ぶと、背景がぼけます" }
        switch model.cam.bokehPreview {
        case .on: return "プレビューのボケは目安です"
        case .hot, .slow, .noDepth, .none, .failed: return "撮ると背景がぼけます"
        }
    }

    /// ポートレートで奥行きを取れているとき、画面のボケの様子（「写り」の帯の説明の行に添える。A9）
    private var bokehPreviewNote: String? {
        guard model.lookSelection.lens != nil else { return "レンズを選ぶと、背景がぼけます" }
        switch model.cam.bokehPreview {
        case .on: return "プレビューのボケは目安です。写真では境目がより正確になります"
        case .hot: return "iPhone が熱いため、プレビューではぼけませんが、写真ではぼけます"
        case .slow: return "プレビューではぼけませんが、写真ではぼけます"
        case .noDepth: return "プレビューではぼけませんが、写真ではぼけます"
        case .none, .failed: return "プレビューではぼけませんが、写真ではぼけます"
        }
    }

    /// 帯の「レンズ」の説明に添える文（背景のボケが付かない撮り方のとき）
    private var lensNote: String? {
        if model.cam.portrait { return model.cam.depth ? bokehPreviewNote : "奥行きを測れないため、背景はぼけません" }
        if model.cam.cinematic {
            // ボケの形はカメラが決める（レンズごとの形にはならない）。量だけがレンズの絞り値で変わる
            guard let f = model.cam.cinematicAperture else { return "背景のボケの量は、この機種では変えられません" }
            return "背景のボケの量：F\(String(format: "%.1f", f))（レンズの絞り値と強さで変わります）"
        }
        if isVideo { return nil }
        return model.cam.portraitAvailable ? "背景のボケはポートレートで" : nil
    }

    private func chip<Content: View>(_ content: Content) -> some View {
        // 角丸の四角・最大 2 行・左右に 16pt の余白（長い文でも端が切れない。A7）
        content
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 30)
            .camGlass(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)
    }

    /// 撮れたときの合図。視差効果を減らす設定では、暗くする代わりに枠を一瞬出す（design-spec §5）。
    private func flash() {
        if reduceMotion {
            frameFlash = true
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                frameFlash = false
            }
        } else {
            dimOpacity = 0.7
            withAnimation(.easeOut(duration: 0.25)) { dimOpacity = 0 }
        }
    }

    // MARK: - 下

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

    private var bottomRow: some View {
        HStack {
            if model.cam.recording && (isTimelapse || model.cam.cinematicRefocus || !model.stillWhileRecordingAvailable) {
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
            }
            Spacer()
            if isDocument {
                ShutterButton(enabled: model.shutterEnabled, counting: false, auto: settings.docAuto) {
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
                              burstBegin: { model.burstBegin() }, burstEnd: { model.burstEnd() }) {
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

/// パノラマ（F45）の目安：プレビューの真ん中の細長い帯。左から、ここまでつないだ画を帯の高さで並べ、
/// まだの所は空けておく。真ん中の横線が始めた高さで、矢印はつないだ所の右端にあり、上下のずれに合わせて上下する。
/// 帯の下に、動かし方と注意を出す。撮る前（status が nil）は、空の帯と左端の矢印
private struct PanoramaGuide: View {
    let status: PanoramaStatus?
    let bandWidth: CGFloat
    let hintWidth: CGFloat
    static let bandHeight: CGFloat = 64
    /// 矢印の大きさと、注意の色にする上下のずれ
    static let arrowSize: CGFloat = 22
    static let driftWarn = 0.35

    var body: some View {
        let h = Self.bandHeight
        let fraction = CGFloat(min(max(status?.fraction ?? 0, 0), 1))
        let filled = bandWidth * fraction
        let drift = CGFloat(min(max(status?.drift ?? 0, -1), 1))
        let half = Self.arrowSize / 2
        // 矢印は動きを付けずに置くだけ（視差効果を減らす設定でも、そうでなくても）
        let arrowX = min(max(filled + half, half), max(bandWidth - half, half))
        let arrowY = h / 2 + drift * (h / 2)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.black.opacity(0.35))
            if let cg = status?.preview, filled >= 1 {
                Image(decorative: cg, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: filled, height: h)
            }
            Rectangle()
                .fill(Theme.ink.opacity(0.5))
                .frame(width: bandWidth, height: 1)
                .offset(y: (h - 1) / 2)
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: Self.arrowSize))
                .foregroundStyle(abs(drift) > Self.driftWarn ? Theme.warn : Theme.ink)
                .shadow(color: .black.opacity(0.4), radius: 3)
                .position(x: arrowX, y: arrowY)
        }
        .frame(width: bandWidth, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.ink.opacity(0.5), lineWidth: 1))
        .accessibilityHidden(true)
        .overlay(alignment: .top) {
            // 帯の大きさは変えず、文だけ帯の下に（大きな文字では 2 行に折り返す）
            Text(hint)
                .font(.subheadline)
                .foregroundStyle(status?.warning == nil ? Theme.ink : Theme.warn)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                // 明るい景色の上でも読めるよう、黒 50% の地を敷く（U7）
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.5)))
                .frame(width: hintWidth)
                .offset(y: h + 12)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("パノラマ")
        .accessibilityValue(accessibilityValue)
    }

    private var hint: String {
        guard let status else { return "シャッターを押して、iPhone を右へ動かしてください" }
        return status.warning ?? "止めずに、同じ速さで右へ動かしてください"
    }

    private var accessibilityValue: String {
        guard let status else { return hint }
        let percent = "\(Int((status.fraction * 100).rounded()))%"
        return status.warning.map { "\(percent)、\($0)" } ?? percent
    }
}

/// 水準器：左右の線と中央の点。水平のときは線を太く長くし、点を輪にする（色だけで伝えない）。
private struct LevelMark: View {
    let angle: Double
    let isLevel: Bool

    var body: some View {
        HStack(spacing: isLevel ? 6 : 14) {
            Rectangle().frame(width: isLevel ? 36 : 28, height: isLevel ? 2.5 : 1.5)
            Circle()
                .strokeBorder(Theme.ink, lineWidth: isLevel ? 2 : 0)
                .background(Circle().fill(isLevel ? Color.clear : Theme.ink))
                .frame(width: isLevel ? 10 : 4, height: isLevel ? 10 : 4)
            Rectangle().frame(width: isLevel ? 36 : 28, height: isLevel ? 2.5 : 1.5)
        }
        .foregroundStyle(Theme.ink.opacity(0.9))
        .rotationEffect(.degrees(isLevel ? 0 : -angle))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("水平")
        .accessibilityValue(isLevel ? "水平です" : String(format: "%.1f 度", angle))
    }
}

private struct FocusBox: View {
    let locked: Bool
    let bias: Float
    @State private var appear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Theme.ink, lineWidth: 1.5)
                .frame(width: 76, height: 76)
                // 視差効果を減らす設定では縮む動きをしない（design-spec §5）
                .scaleEffect(appear || reduceMotion ? 1 : 1.25)
            if locked || bias != 0 {
                VStack(spacing: 2) {
                    Image(systemName: "sun.max.fill").font(.system(size: 13))
                    if bias != 0 {
                        Text(String(format: "%+.1f", bias)).font(.caption2.monospacedDigit())
                    }
                }
                .foregroundStyle(Theme.ink)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { appear = true } }
        .accessibilityHidden(true)
    }
}

/// 被写体の追従（F40）：追っている物を囲む枠。四隅だけを描く（ピントの枠と見分ける）
private struct TrackBox: View {
    var body: some View {
        Canvas { ctx, size in
            let l = min(16, min(size.width, size.height) / 3)
            var p = Path()
            let w = size.width, h = size.height
            p.move(to: CGPoint(x: 0, y: l)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: l, y: 0))
            p.move(to: CGPoint(x: w - l, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: l))
            p.move(to: CGPoint(x: w, y: h - l)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - l, y: h))
            p.move(to: CGPoint(x: l, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - l))
            ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct ZoomPill: View {
    let presets: [Double]
    let active: Double
    let current: Double
    /// プロ（F21）：倍率のボタンはレンズを選ぶもの。数字の下にレンズの名前（超広角・広角・望遠）を出す
    var captions: [String]?
    let select: (Double) -> Void

    var body: some View {
        // ボタンどうしの間を空けず、1 つを幅 50 にする（並びの幅は 50×個数＋12 のまま。LUT のボタンの幅の計算と合わせる）。
        // 当たる範囲は文字や丸だけでなく枠いっぱい（contentShape）。これが無いと、選んでいない倍率は数字の上しか反応せず、
        // 外れた所はプレビューのタップ（ピント合わせ）になっていた
        HStack(spacing: 0) {
            ForEach(Array(presets.enumerated()), id: \.element) { i, p in
                let on = p == active
                let caption = captions.flatMap { i < $0.count ? $0[i] : nil }
                Button {
                    select(p)
                } label: {
                    VStack(spacing: 0) {
                        Text(on ? "\(current.zoomLabel)×" : p.zoomLabel)
                            .font(.footnote.weight(on ? .bold : .medium).monospacedDigit())
                        if let caption {
                            Text(caption)
                                .font(.system(size: 11, weight: on ? .bold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .foregroundStyle(Theme.ink)
                    // 数字（とレンズの名前）だけを回す。どちらも短いので、丸・カプセルの内側に収まる
                    .rotatesWithDevice()
                    .frame(width: 50, height: 44)
                    .background(Group {
                        if caption != nil {
                            Capsule().fill(on ? Theme.surf : Color.clear).frame(width: 48, height: 38)
                        } else {
                            Circle().fill(on ? Theme.surf : Color.clear).frame(width: 36, height: 36)
                        }
                    })
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(caption.map { "\($0)のレンズ、\(p.zoomLabel) 倍" } ?? "倍率 \(p.zoomLabel)")
                // 選んでいるボタンは、いまの本当の倍率を読む（ピンチで変えた値も。U8）
                .accessibilityValue(on ? "いま \(current.zoomLabel) 倍" : "")
                .accessibilityAddTraits(on ? .isSelected : [])
                // 上下のスワイプで、となりの倍率へ移る（U8）
                .accessibilityAdjustableAction { dir in
                    let idx = presets.firstIndex(of: active) ?? i
                    switch dir {
                    case .increment: if idx + 1 < presets.count { select(presets[idx + 1]) }
                    case .decrement: if idx > 0 { select(presets[idx - 1]) }
                    @unknown default: break
                    }
                }
                .accessibilityShowsLargeContentViewer {
                    Text((on ? "\(current.zoomLabel)×" : "\(p.zoomLabel)×") + (caption.map { " \($0)" } ?? ""))
                }
            }
        }
        .padding(.horizontal, 6)
        .camGlass(Capsule())
    }
}

/// SNS の隠れやすい場所を薄く暗くし、残る範囲を細い線で囲む（F18）。録画には入らない
private struct SafeZoneOverlay: View {
    let insets: SafeZone.Insets
    let name: String

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let top = h * insets.top, bottom = h * (1 - insets.bottom)
            let left = w * insets.left, right = w * (1 - insets.right)
            let colLeft = right - w * insets.columnWidth
            let colTop = max(top, h * insets.columnTop)
            // 残る範囲（右下の列のぶんを欠いた形）
            let safe = Path { p in
                p.move(to: CGPoint(x: left, y: top))
                p.addLine(to: CGPoint(x: right, y: top))
                if insets.columnWidth > 0 && colTop < bottom {
                    p.addLine(to: CGPoint(x: right, y: colTop))
                    p.addLine(to: CGPoint(x: colLeft, y: colTop))
                    p.addLine(to: CGPoint(x: colLeft, y: bottom))
                } else {
                    p.addLine(to: CGPoint(x: right, y: bottom))
                }
                p.addLine(to: CGPoint(x: left, y: bottom))
                p.closeSubpath()
            }
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.addRect(CGRect(x: 0, y: 0, width: w, height: h))
                    p.addPath(safe)
                }
                .fill(Color.black.opacity(0.35), style: FillStyle(eoFill: true))
                safe.stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                Text("\(name) の目安")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.ink.opacity(0.85))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    // 明るい景色の上でも読めるよう、黒 50% の地を敷く（U7）
                    .background(Capsule().fill(Color.black.opacity(0.5)))
                    .position(x: left + 50, y: max(top - 10, 10))
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) で隠れやすい場所の目安を表示中")
    }
}

/// 検出した紙の四隅の枠（F7）。Vision の座標（原点は左下）をプレビューの座標にする
private struct DocQuadOverlay: View {
    let quad: DocQuad
    let size: CGSize

    var body: some View {
        let pts = quad.corners.map { CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }
        ZStack {
            Path { p in
                p.addLines(pts)
                p.closeSubpath()
            }
            .fill(Theme.ink.opacity(0.12))
            Path { p in
                p.addLines(pts)
                p.closeSubpath()
            }
            .stroke(Theme.ink, lineWidth: 2.5)
            ForEach(0..<pts.count, id: \.self) { i in
                Circle().fill(Theme.ink).frame(width: 10, height: 10).position(pts[i])
            }
        }
        .animation(.linear(duration: 0.1), value: quad)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("紙を検出しました")
    }
}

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

/// 数値の帯の上段（DESIGN.md の案 B、S-01-hud・S-02-hud）。写真は露出補正、ビデオは記録の方式を出す
private struct NumbersTopBand: View {
    let reading: ExposureReading
    /// ビデオのときの記録形式（写真は nil）
    let video: VideoSpec?

    var body: some View {
        HStack(spacing: 0) {
            item("ISO", reading.isoText)
            item("SS", reading.shutterText)
            item("WB", reading.kelvinText)
            if let video {
                item("記録", video.log ? "ProRes" : "HEVC")
            } else {
                item("EV", reading.biasText)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .numbersBandBackground()
        .padding(.horizontal, 16)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func item(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.caption2).foregroundStyle(Theme.dim)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 数値の帯の下段：残り（枚数・時間の目安）と水平の角度
private struct NumbersBottomBand: View {
    let remaining: String?
    /// 電池の残り（F37）。読めないときは nil
    var battery: String?
    /// 水準器がオフ、または画面が上か下を向いているときは nil
    let angle: Double?
    /// 音声のレベル（F28。プロのビデオだけ）
    var audio: [AudioLevel]?
    /// PPM の形と基準（F35）
    var ppm = false
    var reference: Float?

    var body: some View {
        HStack {
            Text(remaining ?? "残り —")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
            if let battery {
                Text(battery)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 8)
            if let audio {
                AudioMeter(levels: audio, ppm: ppm, reference: reference)
                Spacer(minLength: 8)
            }
            if let angle {
                Text(String(format: "水平 %.1f°", abs(angle)))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.dim)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(minHeight: 32)
        .numbersBandBackground()
        .padding(.horizontal, 16)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// 注意の帯（琥珀＋三角＋文）。時間では消さない
private struct WarnBand: View {
    let text: String
    /// 録画中か（読み上げの声が録画に入るので、録画中は読まない。U9）
    @Environment(\.hapticsMuted) private var recording

    var body: some View {
        // 2 行になっても形が崩れないよう、角丸の四角にする（A8）
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.black)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.warn))
            .padding(.horizontal, 16)
            // 出たとき・文が変わったときに VoiceOver で読む（U9）
            .onAppear { announce(text) }
            .onChange(of: text) { _, t in announce(t) }
    }

    private func announce(_ t: String) {
        guard !recording, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: t)
    }
}

/// 失敗の知らせの帯（A7）。注意の帯と同じ琥珀。時間では消さず、右の「×」で閉じる。読み上げは CameraModel.show(failure:) がする
private struct FailureBand: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 14)
                .padding(.vertical, 8)
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("知らせを閉じる")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color.black)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.warn))
        .padding(.horizontal, 16)
    }
}

/// 少しのあいだだけ出して消える部品（A9）。key が替わるたびに出し直す。出たときに VoiceOver で読む（録画中は読まない。U9）
private struct BriefChip<Content: View>: View {
    let key: String
    let seconds: Double
    @ViewBuilder let content: Content
    @State private var visible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hapticsMuted) private var recording

    var body: some View {
        ZStack {
            if visible {
                content.transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: visible)
        .task(id: key) {
            visible = true
            if !recording, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: key)
            }
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { visible = false }
        }
    }
}

/// 水準器の値を読む小さな部品（C4）。傾きを読むのをこの body の中に閉じ込め、カメラ画面の本体が毎秒 30 回作り直されないようにする
private struct LevelReader<Content: View>: View {
    let level: LevelMonitor
    @ViewBuilder let content: (LevelMonitor) -> Content

    var body: some View { content(level) }
}

/// 顔・体・犬猫の枠（F63）。タップは下のプレビューが受け、枠の中なら CameraModel.tap がその物に合わせる
private struct SubjectBoxesLayer: View {
    let model: CameraModel

    var body: some View {
        ForEach(model.subjectBoxes) { b in
            RoundedRectangle(cornerRadius: b.kind == .face ? 10 : 6)
                .stroke(Theme.ink.opacity(0.55), lineWidth: 1)
                .frame(width: b.rect.width, height: b.rect.height)
                .position(x: b.rect.midX, y: b.rect.midY)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 追従している物の枠（F40）
private struct TrackLayer: View {
    let model: CameraModel
    let reduceMotion: Bool

    var body: some View {
        if let r = model.trackedRect {
            TrackBox()
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: r.midY)
                .animation(reduceMotion ? nil : .linear(duration: 0.1), value: r)
                .allowsHitTesting(false)
        }
    }
}

/// 写真アプリへの保存の許可が無いときの帯（A5）。WarnBand と同じ見た目に「設定アプリを開く」
private struct SaveDeniedBand: View {
    let open: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            // 設計書の文（design-spec §2）。393pt でも 1 行に収まる長さ（A8）
            Label("写真に保存できません", systemImage: "exclamationmark.triangle.fill")
                .lineLimit(1)
                .padding(.leading, 14)
            Button("設定アプリを開く", action: open)
                .underline()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .accessibilityHint("撮った写真とビデオを残すには、写真への追加を許可します")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color.black)
        .background(Capsule().fill(Theme.warn))
        .padding(.horizontal, 16)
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

private struct ShutterButton: View {
    let enabled: Bool
    let counting: Bool
    /// 書類の自動撮影のあいだ、外側に点線の輪を出す（S-04）
    var auto = false
    /// 押し続けると連写する（F13）。押してすぐ離せば 1 枚
    var burst = false
    var burstBegin: () -> Void = {}
    var burstEnd: () -> Void = {}
    let action: () -> Void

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

    var body: some View {
        let face = ZStack {
            Circle().strokeBorder(Theme.ink, lineWidth: 4).frame(width: 78, height: 78)
            Circle().fill(Theme.ink).frame(width: bursting ? 56 : 64, height: bursting ? 56 : 64)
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

        if burst {
            // 連写：押した瞬間ではなく、離したとき（短く押した）か、押し続けたときに撮る
            face
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($touching) { _, state, _ in state = true }
                        .onChanged { _ in
                            guard !pressed, enabled else { return }
                            pressed = true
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
            Button(action: action) { face }
                .buttonStyle(.plain)
                .disabled(!enabled && !counting)
                .accessibilityLabel(counting ? "タイマーを止める" : "シャッター")
                .accessibilityHint(auto ? "自動でも撮りますが、押してもすぐに撮れます" : "")
                // 連写の形（長押しで連写）には付けない（長押しが大きな内容の表示とぶつかるため）
                .accessibilityShowsLargeContentViewer { Label(counting ? "タイマーを止める" : "シャッター", systemImage: "circle.inset.filled") }
        }
    }
}

/// 縦横比（F14）：4:3 のプレビューの上で、切り抜く枠の外を暗くする。縦持ちの形で描く
private struct AspectMask: View {
    let aspect: AspectRatio

    var body: some View {
        GeometryReader { geo in
            let rect = Self.rect(aspect: aspect, in: geo.size)
            Path { p in
                p.addRect(CGRect(origin: .zero, size: geo.size))
                p.addRect(rect)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            Rectangle()
                .strokeBorder(Color.white.opacity(0.7), lineWidth: 1)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        }
        .accessibilityHidden(true)
    }

    /// 切り抜く枠（縦持ちの短い辺÷長い辺 = 幅÷高さ）。構図の線（F32）もこの内側に描く
    static func rect(aspect: AspectRatio, in size: CGSize) -> CGRect {
        let w = size.width, h = size.height
        guard w > 0, h > 0 else { return .zero }
        let r = aspect.shortOverLong
        let frame: CGSize = (w / h) <= r ? CGSize(width: w, height: w / r) : CGSize(width: h * r, height: h)
        return CGRect(x: (w - frame.width) / 2, y: (h - frame.height) / 2, width: frame.width, height: frame.height)
    }
}

/// カメラごとの同時撮影（F68）のプレビューの区画の名前（2 つは上下、3 つは上に 2 つ・下に 1 つ、4 つは 2×2。QuadCamera.cells）。
/// プレビューは操作を受けないので、読み上げ用にここで並びを伝える
private struct QuadLabels: View {
    /// 並べているカメラ（プレビューの順）
    let lenses: [QuadCamera.Lens]
    /// 拡大しているカメラの倍率
    let zoom: [QuadCamera.Lens: Double]
    let setZoom: (QuadCamera.Lens, Double) -> Void

    var body: some View {
        GeometryReader { geo in
            // QuadCamera.grid と同じ区画。各区画の中央に保存する範囲（3:4）を収めて描いているので、その下端の内側に名前を置く
            let cells = QuadCamera.cells(count: lenses.count, size: geo.size)
            let places = QuadCamera.placeNames(count: lenses.count)
            ForEach(Array(lenses.enumerated()), id: \.element.rawValue) { n, lens in
                if n < cells.count {
                    let fit = QuadCamera.fitted(cells[n])
                    let z = zoom[lens] ?? 1
                    LensTag(name: lens.name, zoom: zoom[lens]) { setZoom(lens, 1) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(n < places.count ? places[n] : "")、\(lens.longName)")
                        .accessibilityValue("ズーム \(String(format: "%.1f", z)) 倍")
                        .accessibilityHint("上下にスワイプでズームします")
                        .accessibilityAdjustableAction { d in
                            switch d {
                            case .increment: setZoom(lens, min(z * 1.5, LensControl.maxZoom))
                            case .decrement: setZoom(lens, max(z / 1.5, 1))
                            @unknown default: break
                            }
                        }
                        .position(x: fit.midX, y: fit.maxY - 16)
                }
            }
        }
    }
}

/// 同時撮影のカメラの名前と、拡大しているときの倍率。拡大しているあいだは押すと元の画角に戻る
private struct LensTag: View {
    let name: String?
    let zoom: Double?
    let reset: () -> Void

    var body: some View {
        if let zoom {
            Button(action: reset) {
                HStack(spacing: 5) {
                    if let name { Text(name) }
                    Text(String(format: "ズーム %.1f×", zoom)).monospacedDigit()
                    Image(systemName: "xmark").font(.caption2.weight(.bold))
                }
                .modifier(TagLook())
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("ズーム \(String(format: "%.1f", zoom)) 倍")
            .accessibilityHint("ダブルタップで元の画角に戻します")
        } else if let name {
            Text(name).modifier(TagLook()).allowsHitTesting(false)
        }
    }

    private struct TagLook: ViewModifier {
        func body(content: Content) -> some View {
            content
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.5)))
        }
    }
}

/// 同時撮影の小窓の上に重ねる、置き場所を変えるための透明な部品（F16）。
/// ドラッグすると小窓の画が指についてきて、離した所に留まる。つまむと大きさが変わる。押すと 4 つの角と大きさから選べる。録画中もできる
private struct PiPHandle: View {
    let spot: PiPSpot
    /// 小窓を置く枠（プレビューの全体か、写真の縦横比の枠）
    let area: CGRect
    /// 小窓の下の端を置ける、いちばん下。操作の下に入ると、つかみ直せなくなるため
    let floor: CGFloat
    let swapped: Bool
    /// 動かす。離したときだけ 2 つ目が true
    let move: (PiPSpot, Bool) -> Void
    /// ドラッグのあいだの場所と、つかんだときの小窓
    @State private var live: PiPSpot?
    @State private var grabbed: CGRect?
    /// ドラッグの途中で取り消された（電話など）ときに、つかんだままにしない
    @GestureState private var touching = false
    @State private var choosing = false
    /// 動かせることの案内を、いま出しているか
    @State private var showsHint = false
    /// 一度でも動かしたか。動かした人には案内を出さない（設定を最初に戻しても出し直さない）
    @AppStorage("hint.pipMoved") private var moved = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func place(_ s: PiPSpot) -> CGRect {
        s.rect(width: area.width, height: area.height).offsetBy(dx: area.minX, dy: area.minY)
    }

    /// 角・大きさを選んだ（動かし方を知っている人には、案内を出さない）
    private func choose(_ s: PiPSpot) {
        moved = true
        showsHint = false
        move(s, true)
    }

    /// 真ん中を保ったまま、大きさを変えて t だけ動かす。枠と操作の内側に収める
    private func changed(from start: CGRect, by t: CGSize, scale: Double) -> PiPSpot {
        let gap: CGFloat = 8
        let bottom = floor - gap
        var size = place(PiPSpot(.topLeft, scale: scale)).size
        let fit = min(1, (area.width - gap * 2) / size.width, (bottom - area.minY - gap) / size.height)
        let s = scale * Double(fit)
        size = place(PiPSpot(.topLeft, scale: s)).size
        let x = min(max(start.midX + t.width - size.width / 2, area.minX + gap), area.maxX - gap - size.width)
        let y = min(max(start.midY + t.height - size.height / 2, area.minY + gap), max(bottom - size.height, area.minY + gap))
        return PiPSpot(origin: CGPoint(x: x - area.minX, y: y - area.minY), scale: s, width: area.width, height: area.height)
    }

    /// 大きさだけ変える（角に置いているときは、その角のまま）
    private func resized(_ scale: Double) -> PiPSpot {
        if let c = spot.corner { return PiPSpot(c, scale: scale) }
        return changed(from: place(spot), by: .zero, scale: scale)
    }

    /// ドラッグを終える（離したとき・取り消されたとき）。いまの場所を覚える
    private func settle() {
        guard let s = live else { return }
        live = nil
        grabbed = nil
        moved = true
        showsHint = false
        move(s, true)
    }

    var body: some View {
        let r = place(live ?? spot)
        Color.clear
            .frame(width: r.width, height: r.height)
            .contentShape(Rectangle())
            .onTapGesture { choosing = true }
            // 部品ごと動くので、移動の量は画面の座標で測る
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .simultaneously(with: MagnifyGesture(minimumScaleDelta: 0.02))
                    .updating($touching) { _, t, _ in t = true }
                    .onChanged { v in
                        let start = grabbed ?? place(spot)
                        grabbed = start
                        let s = changed(from: start, by: v.first?.translation ?? .zero,
                                        scale: spot.scale * Double(v.second?.magnification ?? 1))
                        live = s
                        move(s, false)
                    }
                    .onEnded { _ in settle() }
            )
            .onChange(of: touching) { _, now in if !now { settle() } }
            .confirmationDialog("小窓の位置と大きさ", isPresented: $choosing) {
                ForEach(PiPCorner.allCases) { c in
                    Button(c.name) { choose(PiPSpot(c, scale: spot.scale)) }
                }
                Button("大きく") { choose(resized(spot.scale * 1.3)) }
                    .disabled(spot.scale >= PiPSpot.scales.upperBound)
                Button("小さく") { choose(resized(spot.scale / 1.3)) }
                    .disabled(spot.scale <= PiPSpot.scales.lowerBound)
                if spot.scale != 1 {
                    Button("標準の大きさ") { choose(resized(1)) }
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(swapped ? "背面カメラ" : "前面カメラ")
            .accessibilityValue(spot.name)
            .accessibilityHint("ダブルタップで位置と大きさを選びます")
            .accessibilityAction { choosing = true }
            .position(x: r.midX, y: r.midY)
            .overlay(alignment: .topLeading) { hint(r) }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: showsHint)
            .task {
                // 動かしたことが無い人にだけ、始めてから 8 秒出す（読み上げでは上の説明で伝わる）
                guard !moved else { return }
                showsHint = true
                try? await Task.sleep(for: .seconds(8))
                showsHint = false
            }
    }
}

private extension PiPHandle {
    /// 動かせることの案内。小窓が上の半分なら下、下の半分なら上に、近いほうの左右の端にそろえて置く
    @ViewBuilder
    func hint(_ r: CGRect) -> some View {
        if showsHint && live == nil {
            let isLeft = r.midX <= area.midX
            let isTop = r.midY <= area.midY
            let gap: CGFloat = 10
            let height: CGFloat = 32
            HStack(spacing: 0) {
                if !isLeft { Spacer(minLength: 0) }
                Label("ドラッグで移動、ピンチで拡大縮小", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(height: height)
                    .camGlass(Capsule(), fallback: Theme.surf)
                if isLeft { Spacer(minLength: 0) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.leading, isLeft ? r.minX : 0)
            .padding(.trailing, isLeft ? 0 : max(area.maxX - r.maxX, 0))
            .frame(width: area.maxX, height: height)
            .offset(y: isTop ? r.maxY + gap : r.minY - gap - height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }
}

/// ビデオのプレビューに重ねる日付（F20）。記録に入る日付と同じ 7 本の線の数字を、画面の大きさで描く。
/// 日付が変わったら描き直す（録画中は録画を始めた日のまま記録されるが、画面は今日の日付）
private struct VideoDateMark: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        TimelineView(.everyMinute) { context in
            let text = EraDate.text(for: context.date)
            // 数字の高さは 13pt（写真のプレビューで画面の短い辺の約 3.2% にあたる大きさ）
            if let cg = EraDate.screenImage(text, height: 13 * scale) {
                Image(decorative: cg, scale: scale)
                    .accessibilityElement()
                    .accessibilityLabel("日付 \(EraDate.spoken(for: context.date))")
            }
        }
        .allowsHitTesting(false)
    }
}

