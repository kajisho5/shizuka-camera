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
    /// 少しだけ出す知らせ（BriefChip）のうち、出し終えた文。持ち替えて出す場所が替わっても、出し直さない
    @State private var briefDone: String?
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
                    CameraTopBar(model: model, settings: settings, compact: width < CameraTopBar.compactWidth,
                                 showFormat: $showFormat, showSettings: $showSettings)
                        .frame(height: Self.topBarHeight)
                    Spacer(minLength: 0)
                    VStack(spacing: 0) {
                        CameraModeArea(model: model, settings: settings)
                        Spacer(minLength: 0)
                        CameraBottomRow(model: model, settings: settings, showViewer: $showViewer, showDocs: $showDocs)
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
        // 撮影方法は、帯を開いたままでも選べる（案1）
        .onChange(of: model.shootKind) { _, _ in closeStrips() }
        .onChange(of: portraitHint) { _, t in if t != briefDone { briefDone = nil } }
        .onChange(of: settings.portrait) { _, _ in closeStrips() }
        .onChange(of: settings.pro) { _, _ in closeStrips() }
        .onChange(of: showFormat) { _, v in
            model.formatSheetOpen = v
            if v { closeStrips() }
        }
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
            ViewerCover(model: model)
        }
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
        // 水準器は、画面に出しているあいだだけ傾きを読む（出していないのに震えたり、電池を使ったりしない）
        .onChange(of: levelShown && !(showSettings || showViewer || showDocs), initial: true) { _, on in
            level.setLevel(on)
        }
        // 長時間露光（F43）は、端末が止まっているかを見る（水準器を出していなくても）
        .onChange(of: model.motionWanted, initial: true) { _, on in level.setMotion(on) }
        .background(LevelHaptics(model: model, settings: settings))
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

    private var isVideo: Bool { model.isVideo }
    private var isDocument: Bool { model.isDocument }
    /// 全面 4:3 のビデオ（F36）
    private var openGate: Bool { isVideo && model.cam.video?.resolution == .openGate }
    /// タイムラプス（F33）
    private var isTimelapse: Bool { model.isTimelapse }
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
    private var showsAspect: Bool { model.showsAspect }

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
                        // 写りの帯が開いているあいだのタップは、帯を閉じる（閉じ方が分からないため。2026-12-22）。
                        // 帯を出せなくなって消えているときは、印だけ残っていても、ふつうにピントを合わせる
                        let shown = lookOpen && showsLook
                        lookOpen = false
                        if !shown { model.tap(at: p, devicePoint: device) }
                    },
                    onLongPress: { model.longPress(at: $0, devicePoint: $1) },
                    onVerticalDrag: { model.verticalDrag($0, ended: $1) },
                    onPinch: { model.pinch($0, at: $1, ended: $2) },
                    switching: model.switching,
                    flip: model.switchFlip,
                    reduceMotion: reduceMotion,
                    pro: model.proActive,
                    touch: !model.dualRunning ? .single : model.quadRunning ? .each : .window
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
                // 最初の 1 コマが出るまでは透かして、ぼかした直前の画を見せる（黒い画面を挟まない）
                ForEach(model.dualShown, id: \.self) { shown in
                    FramePreview(presenter: shown == .each ? model.quad.presenter : model.dual.presenter)
                        .background(model.switching && model.dualRunning && shown == model.dualShown.last ? Color.clear : Color.black)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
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
                if model.switching && (model.lutActive || model.lookActive || !model.dualShown.isEmpty) {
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
                if isDocument {
                    DocQuadLayer(doc: model.doc, size: size)
                }
                if levelShown {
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
                    PanoramaLayer(model: model, size: size)
                }
                if model.quadRunning {
                    QuadLabelsLayer(model: model)
                } else if model.dualRunning {
                    let area = pipArea(size)
                    PiPHandle(spot: settings.dualCorner, area: area, ceiling: max(area.minY, 0),
                              floor: min(area.maxY, size.height - max(bottomInset, 0)), swapped: model.dualSwapped) {
                        model.moveDual(to: $0, save: $1)
                    }
                    DualZoomLayer(model: model, size: size, bottomInset: bottomInset)
                }
                // 顔・体・犬猫の枠（F63）。タップは下のプレビューが受け、枠の中なら CameraModel.tap がその物に合わせる
                // 枠は届くたびに動くので、小さな部品の中で読む（C4）
                if model.cam.subjectBoxes && !model.dualRunning {
                    SubjectBoxesLayer(model: model)
                }
                if model.cam.tracking {
                    TrackLayer(model: model, reduceMotion: reduceMotion)
                }
                FocusLayer(model: model)
                if proLandscape {
                    // 横に持ったプロ（B5）：数値の帯・2 行目・凡例・スコープ・下の情報の帯を、持ち方に合わせて回した 1 枚にまとめる
                    proHUD(size: size, bottomInset: bottomInset)
                } else if notesTurned {
                    turnedNotes(size: size, bottomInset: bottomInset)
                        .transition(.opacity.animation(.easeInOut(duration: 0.2)))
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
                        if showsNumbers {
                            NumbersTopLayer(model: model)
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
                        TimelapseLayer(model: model)
                    }
                    // 横に持っているあいだは、持った向きに出す（turnedNotes・proHUD）
                    if !notesTurned { topNoteList }
                    Spacer()
                    if !notesTurned { bottomNotes }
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
                            ZoomLayer(model: model)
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
                        if model.stylePicksOnScreen && !model.cam.recording {
                            // 撮影方法・ビデオの種類（案1）。プロではこの場所が LUT のボタンなので、記録形式のシートで選ぶ
                            ShootStyleButton(model: model, settings: settings, free: styleRoom(size.width))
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
                    // 夜・パノラマなどでコマを集めているあいだは、画角と写りを変えられない
                    .disabled(model.collecting)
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
                ShutterFlash(model: model)
            }
        }
    }

    /// 倍率のカプセルの左に、カプセルと 8pt 空けて置けるボタンの幅（左端の余白 16pt を除く）。カプセルが無いときは画面の左半分
    private func styleRoom(_ width: CGFloat) -> CGFloat {
        let presets = model.cam.zoomPresets.count
        let pill = presets > 1 ? CGFloat(presets) * 50 + 12 : 0
        return (width - pill) / 2 - 16 - 8
    }

    /// 小窓を置く枠（プレビューの座標）。保存する画と同じ位置になるようにする
    private func pipArea(_ size: CGSize) -> CGRect {
        if model.dualPhotoOn {
            // 写真（F48）で縦横比を切り抜くときは、切り抜きの枠の中に置く
            return settings.aspect != .r4x3 ? AspectMask.rect(aspect: settings.aspect, in: size) : CGRect(origin: .zero, size: size)
        }
        // ビデオは 16:9。画面が短い機種では、プレビューの上下が切れて見える（切れた分も枠に入れる）
        let height = size.width * 16 / 9
        return CGRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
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
    private var panoramaShown: Bool { model.panoramaActive || (model.panoramaOn && model.cam.running) }

    /// 水準器をプレビューに出しているか（書類・拡大表示・パノラマでは出さない）
    private var levelShown: Bool { settings.level && !isDocument && !magnify && !panoramaShown }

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
                              angle: levelShown && !l.flat && !l.isLevel ? l.angle : nil,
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
            topNoteList
            Spacer(minLength: 0)
            bottomNotes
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
        if isDocument && !model.doc.found { n.append(.docEmpty) }
        if model.cam.locked { n.append(.locked) }
        if magnify { n.append(.magnify) }
        // 押した結果の知らせは、ほかの注意が 2 つ出ていても必ず見せる
        if n.count > 2, let i = n.firstIndex(where: { if case .notice = $0 { true } else { false } }), i >= 2 { return [n[0], n[i]] }
        return Array(n.prefix(2))
    }

    // MARK: - 横に持ったときの知らせ（案3。2026-12-24）

    /// 知らせを横向きに出すか。上下逆さ（180 度）と同時撮影は、縦の並びのまま
    private var notesTurned: Bool { abs(deviceTurn) == 90 }

    /// 注意・知らせ・状態は、大事な順に 2 つまで（B4）
    private var topNoteList: some View {
        ForEach(topNotes, id: \.self) { note in
            topNoteView(note)
        }
    }

    /// プレビューの下の端に出すもの：読み取ったコードと、書類の「動かさないでください」
    @ViewBuilder
    private var bottomNotes: some View {
        if !isVideo && !isDocument, let code = model.readCode {
            CodeBanner(code: code, copy: model.copyQR, open: model.openQR)
        }
        if isDocument {
            DocWaitingNote(doc: model.doc)
        }
    }

    /// 横に持ったとき：知らせを、持った向きの上の真ん中（コードなどは下の真ん中）に出す。
    /// proHUD と同じように、プレビューの「高さ×幅」の入れ物に並べて、入れ物ごと持ち方の角度だけ回す（回した見た目のとおりに押せる）
    private func turnedNotes(size: CGSize, bottomInset: CGFloat) -> some View {
        // 縦の並びのままの上の帯（おまかせの数値・タイムラプスの様子）と、下の固まり（倍率・写り）に重ねない
        let top: CGFloat = (showsNumbers ? 52 : 0) + (isTimelapse && model.cam.recording ? 44 : 0)
        let long = max(size.height - top - max(12 + bottomInset + clusterHeight + 8, 0), 240)
        return VStack(spacing: 8) {
            topNoteList
            Spacer(minLength: 0)
            bottomNotes
        }
        .padding(.vertical, 12)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: model.coachHint)
        .environment(\.deviceTurn, 0)
        .frame(width: long, height: size.width)
        .rotationEffect(.degrees(deviceTurn))
        .frame(width: size.width, height: long)
        .padding(.top, top)
        .frame(maxHeight: .infinity, alignment: .top)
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
            BriefChip(key: t, seconds: 4, done: $briefDone) { chip(Text(t)) }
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
    private var lutOff: String? { !model.cam.recording && model.cam.running && !model.panoramaActive ? model.lutOffReason : nil }
    private var lookOff: String? { !model.cam.recording && model.cam.running && !model.panoramaActive ? model.lookOffReason : nil }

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
        NoteChip { content }
    }
}

/// ビューア。保存の残りの数は開いているあいだも減っていくので、この部品の body で読んで渡す
/// （カメラの画面の中で読むと、数が変わるたびにカメラの画面が描き直される）
private struct ViewerCover: View {
    let model: CameraModel

    var body: some View {
        ViewerScreen(library: model.library, host: model.host, finishing: model.finishing)
    }
}
