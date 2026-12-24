import SwiftUI

/// カメラ画面のプレビューに重ねる部品。
///
/// 上の半分は「値を読むだけの層」：倍率・ピント・明るさ・検出した紙・パノラマの進み具合などは 1 秒に何十回も変わる。
/// 画面の本体（CameraScreen）で読むと画面が丸ごと作り直しになるので、変わる値はこの小さな層の中だけで読む（C4）

/// 倍率のボタン。つまんでいるあいだ、倍率は細かく変わり続ける
struct ZoomLayer: View {
    let model: CameraModel

    var body: some View {
        ZoomPill(presets: model.cam.zoomPresets, active: model.activePreset, current: model.cam.displayZoom,
                 captions: model.cam.pro.lens == nil ? nil : model.cam.pro.lenses.map(\.lens.name)) {
            model.selectZoom($0)
        }
    }
}

/// ピントの枠と明るさの補正。なぞっているあいだ、明るさは細かく変わり続ける
struct FocusLayer: View {
    let model: CameraModel

    var body: some View {
        if let p = model.focusPoint {
            FocusBox(locked: model.cam.locked, bias: model.cam.exposureBias)
                .position(p)
                .id(model.focusStamp)
                .allowsHitTesting(false)
        }
    }
}

/// 検出した紙の四隅の枠（F7）
struct DocQuadLayer: View {
    let doc: DocumentSession
    let size: CGSize

    var body: some View {
        if let q = doc.quad {
            DocQuadOverlay(quad: q, size: size)
        }
    }
}

/// 書類の自動撮影を待っているあいだの案内
struct DocWaitingNote: View {
    let doc: DocumentSession

    var body: some View {
        if doc.waiting {
            NoteChip { Text("そのまま動かさないでください") }
        }
    }
}

/// パノラマ（F45）：プレビューの真ん中の細長い帯に、つないだ画と動かす向きの矢印（上下のずれに付いて動く）
struct PanoramaLayer: View {
    let model: CameraModel
    let size: CGSize

    var body: some View {
        PanoramaGuide(status: model.panoramaStatus, bandWidth: (size.width * 0.72).rounded(),
                      hintWidth: max(size.width - 48, 0))
            .position(x: size.width / 2, y: size.height / 2)
            .allowsHitTesting(false)
    }
}

/// カメラごとの同時撮影（F68）の、区画の名前と倍率
struct QuadLabelsLayer: View {
    let model: CameraModel

    var body: some View {
        QuadLabels(lenses: model.cam.quadLenses, zoom: model.cam.lensZoom) { model.zoomLens($0, to: $1) }
    }
}

/// 小窓の同時撮影（F16）で、大きい画面のカメラを拡大しているときの倍率
struct DualZoomLayer: View {
    let model: CameraModel
    let size: CGSize
    let bottomInset: CGFloat

    var body: some View {
        let big: QuadCamera.Lens = model.dualSwapped ? .front : .wide
        if let z = model.cam.lensZoom[big] {
            LensTag(name: nil, zoom: z) { model.zoomLens(big, to: 1) }
                .position(x: size.width / 2, y: size.height - max(bottomInset, 0) - 28)
        }
    }
}

/// 数値の帯の上段（おまかせで「数値を表示」がオンのとき）。値は 1 秒に数回変わる
struct NumbersTopLayer: View {
    let model: CameraModel

    var body: some View {
        if let e = model.exposure {
            NumbersTopBand(reading: e, video: model.isVideo ? model.cam.video : nil)
        }
    }
}

/// タイムラプス（F33）で録っているあいだの、コマの数と仕上がりの長さ
struct TimelapseLayer: View {
    let model: CameraModel

    var body: some View {
        TimelapseStatus(frames: model.timelapseFrames, videoSeconds: model.timelapseVideoSeconds,
                        remaining: { model.timelapseRemaining })
    }
}

/// 撮れたときの合図。視差効果を減らす設定では、暗くする代わりに枠を一瞬出す（design-spec §5）
struct ShutterFlash: View {
    let model: CameraModel
    @State private var dimOpacity: Double = 0
    @State private var frameFlash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.opacity(dimOpacity)
            if frameFlash {
                Rectangle().strokeBorder(Theme.ink, lineWidth: 6)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: model.flashCount) { _, _ in flash() }
    }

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
}

/// 水平になったときの軽い振動（F9）。傾きは毎秒 30 回変わるので、見えないこの部品の中で見る
struct LevelHaptics: View {
    let model: CameraModel
    let settings: AppSettings

    var body: some View {
        Color.clear
            .onChange(of: model.level.isLevel) { _, now in
                // 録画中は震わせない（マイクに振動の音が入らないように。S3）。
                // 夜・長時間露光・パノラマでコマを集めているあいだも震わせない（ぶれないように）
                guard now, settings.haptic, !model.cam.recording, model.nightProgress == nil, model.panoramaStatus == nil else { return }
                UISelectionFeedbackGenerator().selectionChanged()
            }
    }
}

/// 知らせ・状態の 1 行。角丸の四角・最大 2 行・左右に 16pt の余白（長い文でも端が切れない。A7）
struct NoteChip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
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
struct LevelMark: View {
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
struct SafeZoneOverlay: View {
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
struct NumbersBottomBand: View {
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
struct WarnBand: View {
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
struct FailureBand: View {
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
struct BriefChip<Content: View>: View {
    let key: String
    let seconds: Double
    /// 出し終えた key。この部品が作り直されても（横に持ち替えて場所が替わるなど）、出し終えたものは出さない
    @Binding var done: String?
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hapticsMuted) private var recording

    private var visible: Bool { done != key }

    var body: some View {
        ZStack {
            if visible {
                content.transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: visible)
        .task(id: key) {
            guard visible else { return }
            if !recording, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: key)
            }
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { done = key }
        }
    }
}

/// 水準器の値を読む小さな部品（C4）。傾きを読むのをこの body の中に閉じ込め、カメラ画面の本体が毎秒 30 回作り直されないようにする
struct LevelReader<Content: View>: View {
    let level: LevelMonitor
    @ViewBuilder let content: (LevelMonitor) -> Content

    var body: some View { content(level) }
}

/// 顔・体・犬猫の枠（F63）。タップは下のプレビューが受け、枠の中なら CameraModel.tap がその物に合わせる
struct SubjectBoxesLayer: View {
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
struct TrackLayer: View {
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
struct SaveDeniedBand: View {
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

/// 縦横比（F14）：4:3 のプレビューの上で、切り抜く枠の外を暗くする。縦持ちの形で描く
struct AspectMask: View {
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
struct PiPHandle: View {
    let spot: PiPSpot
    /// 小窓を置く枠（プレビューの全体か、写真の縦横比の枠）
    let area: CGRect
    /// 小窓の上の端を置ける、いちばん上（枠の上が画面の外に切れているときは、見えている所の上）
    let ceiling: CGFloat
    /// 小窓の下の端を置ける、いちばん下。操作の下に入ると、つかみ直せなくなるため
    let floor: CGFloat
    let swapped: Bool
    /// 動かす。離したときだけ 2 つ目が true
    let move: (PiPSpot, Bool) -> Void
    /// ドラッグのあいだの場所と、つかんだときの小窓
    @State private var live: PiPSpot?
    @State private var grabbed: CGRect?
    /// つかんでからの移動の量と倍率。片方の指を先に離しても、画が飛ばないように最後の値を持つ
    @State private var shift: CGSize = .zero
    @State private var zoom: Double = 1
    /// つまみ始めたときの倍率（つまんでいなければ nil）と、つかんでから一度でもつまんだか
    @State private var pinchBase: Double?
    @State private var pinched = false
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
        let top = ceiling + gap
        let fit = min(1, (area.width - gap * 2) / size.width, (bottom - top) / size.height)
        let s = scale * Double(fit)
        size = place(PiPSpot(.topLeft, scale: s)).size
        let x = min(max(start.midX + t.width - size.width / 2, area.minX + gap), area.maxX - gap - size.width)
        let y = min(max(start.midY + t.height - size.height / 2, top), max(bottom - size.height, top))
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
        shift = .zero
        zoom = 1
        pinchBase = nil
        pinched = false
        moved = true
        showsHint = false
        move(s, true)
    }

    /// ドラッグとピンチの続き。つまんだあとは大きさだけを変える（2 本の指の真ん中のずれや、残った 1 本の指で動かさない）
    private func follow(drag: CGSize?, pinch: CGFloat?) {
        let start = grabbed ?? place(spot)
        grabbed = start
        if let pinch {
            let base = pinchBase ?? zoom
            pinchBase = base
            pinched = true
            zoom = base * Double(pinch)
        } else {
            pinchBase = nil
            if !pinched, let drag { shift = drag }
        }
        let s = changed(from: start, by: shift, scale: spot.scale * zoom)
        live = s
        move(s, false)
    }

    /// 好きな場所に置いた小窓が、操作の下に入っていれば出す（写真で下のほうに置いてからビデオにすると、つかめなくなるため）
    private func liftAboveControls() {
        let r = place(spot)
        // 大きさがまだ決まっていないとき・置く余地が無いときは触らない（覚えている場所を壊さない）
        guard live == nil, spot.corner == nil, r.height > 0, floor - ceiling > r.height / 2, r.maxY > floor - 8 else { return }
        let s = changed(from: r, by: .zero, scale: spot.scale)
        if s != spot { move(s, true) }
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
                    .onChanged { follow(drag: $0.first?.translation, pinch: $0.second?.magnification) }
                    .onEnded { _ in settle() }
            )
            .onChange(of: touching) { _, now in if !now { settle() } }
            .onChange(of: floor, initial: true) { _, _ in liftAboveControls() }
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
struct VideoDateMark: View {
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
