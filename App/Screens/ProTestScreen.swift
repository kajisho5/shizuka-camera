import AVFoundation
import SwiftUI
import UIKit

/// 設定からプロの試験を開くために、カメラ画面が渡すもの（ロック中の拡張では渡さない）
struct ProTestHooks {
    let library: PhotoLibrary
    /// 本体のカメラを止めてから、渡した処理を呼ぶ
    let begin: @MainActor (@escaping @MainActor () -> Void) -> Void
    /// 試験のセッションを止めたあとで呼ぶ（本体のカメラを動かし直す）
    let end: @MainActor () -> Void
}

/// 1 回の撮影の記録
struct ProShotRecord: Identifiable {
    enum Sound: String {
        case rang = "鳴った"
        case silent = "鳴らなかった"
    }

    let id = UUID()
    let number: Int
    let lens: ProLens
    let shot: ProShot
    let manual: Bool
    /// 結果の説明（寸法、保存できたか、撮れなかった理由）
    let lines: [String]
    let ok: Bool
    var sound: Sound?

    var title: String { "\(number). \(shot.test) \(lens.name)・\(shot.name)・\(manual ? "手動" : "自動")" }

    var text: String {
        ([title] + lines + ["音：\(sound?.rawValue ?? "未記録")"]).joined(separator: "\n  ")
    }
}

/// プロの試験（docs/06 §10 の P1〜P5）。確認用ビルドだけの画面。提出の前に消す（docs/05 §9）
struct ProTestScreen: View {
    let hooks: ProTestHooks
    @State private var test = ProTestSession()
    @State private var state = ProTestState()
    @State private var visible = false
    @State private var lens: ProLens = ProLens.available.contains(.wide) ? .wide : (ProLens.available.first ?? .wide)
    @State private var shot: ProShot = .heif12
    @State private var manual = true
    @State private var duration: Double = 1.0 / 60
    @State private var iso: Float = 100
    @State private var records: [ProShotRecord] = []
    @State private var capturing = false
    @State private var rawLines: [String] = []
    @State private var switchLines: [String] = []
    /// カメラごとの同時撮影（F68）の組み合わせと負荷
    @State private var quadLines: [String] = []
    @State private var quadBusy = false
    @State private var copied = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                ProTestPreview(session: test.session, token: "\(state.lens?.rawValue ?? "")-\(state.shot.rawValue)-\(state.busy)-\(state.running)")
                    .frame(height: 280)
                    .listRowInsets(EdgeInsets())
                if ProLens.available.isEmpty {
                    Text("この機種では背面のレンズを見つけられませんでした")
                        .foregroundStyle(Theme.warn)
                } else {
                    Picker("レンズ", selection: $lens) {
                        ForEach(ProLens.available) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            } footer: {
                let missing = ProLens.singles.filter { !ProLens.available.contains($0) }
                Text("超広角・広角・望遠はレンズ 1 本のカメラ、「まとめた」は本体と同じカメラ（比べるため）です。試しているあいだ、ふつうのカメラは止めています。"
                     + (missing.isEmpty ? "" : "この機種に無いレンズ：\(missing.map(\.name).joined(separator: "、"))"))
                    .foregroundStyle(Theme.secondaryText)
            }

            exposureSection
            shotSection
            recordsSection
            rawSection
            switchSection
            rangeSection
            quadSection
        }
        .navigationTitle("プロの試験（P1〜P5）")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            visible = true
            test.onState = { s in state = s }
            hooks.begin {
                guard visible else { return }
                test.start(lens: lens, shot: shot)
                test.setExposure(manual: manual, duration: duration, iso: iso)
            }
        }
        .onDisappear {
            visible = false
            test.stop { hooks.end() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard visible else { return }
            switch phase {
            case .background: test.stop()
            case .active: test.start(lens: lens, shot: shot)
            default: break
            }
        }
        .onChange(of: lens) { _, l in test.select(lens: l, shot: shot) }
        .onChange(of: shot) { _, s in test.select(lens: lens, shot: s) }
        .onChange(of: manual) { _, _ in pushExposure() }
        .task {
            // 自動の露出のときも今の値が分かるように、カメラの値を読み直す
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(500))
                } catch {
                    break
                }
                test.refreshActual()
            }
        }
    }

    private func pushExposure() {
        test.setExposure(manual: manual, duration: duration, iso: iso)
    }

    // MARK: - P1・P2：露出

    private var exposureSection: some View {
        Section {
            Toggle("手動の露出", isOn: $manual)
            if manual {
                stopSlider(
                    title: "シャッター速度",
                    value: ProTestSession.shutterText(nearest(duration, in: state.shutterStops) ?? duration),
                    count: state.shutterStops.count,
                    index: Binding(
                        get: { Double(index(of: duration, in: state.shutterStops)) },
                        set: { i in
                            guard state.shutterStops.indices.contains(Int(i)) else { return }
                            duration = state.shutterStops[Int(i)]
                            pushExposure()
                        }
                    )
                )
                stopSlider(
                    title: "ISO",
                    value: "\(Int((nearest(iso, in: state.isoStops) ?? iso).rounded()))",
                    count: state.isoStops.count,
                    index: Binding(
                        get: { Double(index(of: iso, in: state.isoStops)) },
                        set: { i in
                            guard state.isoStops.indices.contains(Int(i)) else { return }
                            iso = state.isoStops[Int(i)]
                            pushExposure()
                        }
                    )
                )
            }
            LabeledContent("カメラの今の値", value: "\(ProTestSession.shutterText(state.actualDuration))・ISO \(Int(state.actualISO.rounded()))")
            if let p = state.exposureProblem {
                Text(p).foregroundStyle(Theme.warn)
            }
        } header: {
            Text("露出（P1・P2）")
        } footer: {
            Text("写真の画質の優先度は「速度」で撮ります（手動の値をそのまま使わせるため）。目盛りはこのレンズと形式で選べる範囲です。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func stopSlider(title: String, value: String, count: Int, index: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: value)
            if count > 1 {
                Slider(value: index, in: 0...Double(count - 1), step: 1)
                    .accessibilityLabel(title)
                    .accessibilityValue(value)
            } else {
                Text("このレンズでは選べる値がありません").font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func nearest<T: BinaryFloatingPoint>(_ v: T, in list: [T]) -> T? {
        list.indices.isEmpty ? nil : list[index(of: v, in: list)]
    }

    private func index<T: BinaryFloatingPoint>(of v: T, in list: [T]) -> Int {
        guard !list.isEmpty else { return 0 }
        var best = 0
        for i in list.indices where abs(Double(list[i]) - Double(v)) / Double(list[i]) < abs(Double(list[best]) - Double(v)) / Double(list[best]) {
            best = i
        }
        return best
    }

    // MARK: - 形式と撮影

    private var shotSection: some View {
        Section {
            Picker("形式", selection: $shot) {
                ForEach(ProShot.allCases) { Text("\($0.test) \($0.name)").tag($0) }
            }
            .pickerStyle(.menu)
            if state.photoWidth > 0 {
                LabeledContent("指定した寸法", value: "\(state.photoWidth)×\(state.photoHeight)")
            }
            if let p = state.problem {
                Text("撮れません：\(p)").foregroundStyle(Theme.warn)
            }
            Button {
                capture()
            } label: {
                HStack {
                    Text(capturing ? "撮っています…" : "撮る")
                    if state.busy || capturing { Spacer(); ProgressView() }
                }
            }
            .disabled(capturing || state.busy || !state.running || state.problem != nil)
        } header: {
            Text("形式（P1〜P3）")
        } footer: {
            Text("撮った写真は写真アプリに保存します。撮ったあと、音が鳴ったかを下の一覧で記録してください。24MP は後から仕上げる方式で試します。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func capture() {
        capturing = true
        let lens = lens
        let shot = state.shot
        let manual = manual
        let number = records.count + 1
        test.capture { result in
            Task {
                let record: ProShotRecord
                switch result {
                case .failure(let why):
                    record = ProShotRecord(number: number, lens: lens, shot: shot, manual: manual, lines: ["撮れませんでした：\(why)"], ok: false)
                case .success(let c):
                    record = await save(c, number: number, lens: lens, shot: shot, manual: manual)
                }
                records.insert(record, at: 0)
                capturing = false
            }
        }
    }

    private func save(_ c: ProCaptured, number: Int, lens: ProLens, shot: ProShot, manual: Bool) async -> ProShotRecord {
        var lines: [String] = []
        lines.append("露出：\(ProTestSession.shutterText(c.duration))・ISO \(Int(c.iso.rounded()))、優先度「速度」")
        lines.append("指定：\(c.requested.width)×\(c.requested.height)、撮影の情報：\(c.resolved)")
        if let w = c.fileWidth, let h = c.fileHeight {
            let mp = PhotoResolution.nominalMegapixels(width: w, height: h)
            lines.append("ファイルの画素数：\(w)×\(h)（\(mp)MP）\(c.isRAW ? "、DNG" : "")\(c.isProxy ? "、仮の画像" : "")")
        } else {
            lines.append("ファイルの画素数：読めませんでした\(c.isRAW ? "（DNG）" : "")")
        }
        if shot == .heif24 {
            let got = c.isProxy ? c.proxyDimensions : c.photoDimensions
            let want = PhotoResolution.mp24.dimensions
            if got.width == want.width && got.height == want.height {
                lines.append("24MP：\(c.isProxy ? "後から仕上げる方式の仮の画像として" : "")24MP で返りました")
            } else {
                lines.append("24MP にならなかった：返った寸法は \(got.width)×\(got.height)。"
                             + (c.isProxy ? "仮の画像として返った" : "後から仕上げる方式で返らなかった（優先度「速度」では使われないことがある）"))
            }
        }
        var ok = true
        do {
            try await hooks.library.savePhoto(CapturedPhoto(data: c.data, isProxy: c.isProxy, isRAW: c.isRAW))
            lines.append("写真アプリに保存しました")
        } catch {
            ok = false
            lines.append("保存できませんでした：\(error.localizedDescription)")
        }
        return ProShotRecord(number: number, lens: lens, shot: shot, manual: manual, lines: lines, ok: ok)
    }

    // MARK: - 記録

    private var recordsSection: some View {
        Section {
            if records.isEmpty {
                Text("まだ撮っていません").foregroundStyle(Theme.secondaryText)
            }
            ForEach($records) { $r in
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.title).font(.subheadline.weight(.semibold))
                    ForEach(r.lines, id: \.self) { line in
                        Text(line).font(.footnote).foregroundStyle(r.ok ? Theme.secondaryText : Theme.warn)
                    }
                    HStack {
                        Text("音：")
                        Button("鳴った") { r.sound = .rang }
                            .buttonStyle(.bordered)
                            .tint(r.sound == .rang ? Theme.rec : nil)
                        Button("鳴らなかった") { r.sound = .silent }
                            .buttonStyle(.bordered)
                            .tint(r.sound == .silent ? .green : nil)
                    }
                    .font(.footnote)
                }
                .padding(.vertical, 2)
            }
            Button(copied ? "コピーしました" : "結果をコピー") {
                UIPasteboard.general.string = report()
                copied = true
            }
        } header: {
            Text("撮った結果")
        } footer: {
            Text("コピーには、機種・iOS のバージョン・P3〜P5 の結果も入ります。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func report() -> String {
        var t: [String] = ["Sotto プロの試験（P1〜P5）"]
        t.append("機種：\(Self.modelIdentifier())、iOS \(UIDevice.current.systemVersion)、アプリ \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")（ビルド \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")）")
        t.append("日時：\(Date().formatted(date: .numeric, time: .standard))")
        t.append("")
        t.append("【撮った結果】")
        t += records.reversed().map(\.text)
        t.append("")
        t.append("【P3 Bayer RAW】")
        t += rawLines.isEmpty ? ["調べていません"] : rawLines
        t.append("")
        t.append("【P4 切り替えの時間】")
        t += switchLines.isEmpty ? ["測っていません"] : switchLines
        t.append("")
        t.append("【P5 範囲（\(state.lens?.name ?? "—")・\(state.shot.name)）】")
        t += state.ranges.isEmpty ? ["読めていません"] : state.ranges
        t.append("")
        t.append("【カメラごとの同時撮影（F68）】")
        t += quadLines.isEmpty ? ["調べていません"] : quadLines
        return t.joined(separator: "\n")
    }

    /// 機種の識別子（iPhone18,2 など）
    private static func modelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    // MARK: - P3・P4・P5

    private var rawSection: some View {
        Section {
            Button("レンズごとに調べる") {
                test.scanRAW { rawLines = $0 }
            }
            .disabled(state.busy || capturing || !state.running)
            ForEach(rawLines, id: \.self) { Text($0).font(.footnote) }
        } header: {
            Text("Bayer RAWの有無（P3）")
        } footer: {
            Text("撮るときは、上の形式で「Bayer RAW」を選びます。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var switchSection: some View {
        Section {
            Button("測る（レンズごとに 3 回）") {
                test.measureSwitch { switchLines = $0 }
            }
            .disabled(state.busy || capturing || !state.running)
            ForEach(switchLines, id: \.self) { Text($0).font(.footnote) }
        } header: {
            Text("切り替えの時間（P4）")
        } footer: {
            Text("今の本体と同じまとめたカメラと、レンズ 1 本のカメラを入れ替えるのにかかる時間です。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var quadSection: some View {
        Section {
            Button {
                probeQuad()
            } label: {
                HStack {
                    Text(quadBusy ? "調べています…" : "調べる")
                    if quadBusy { Spacer(); ProgressView() }
                }
            }
            .disabled(quadBusy || state.busy || capturing || !state.running)
            ForEach(quadLines, id: \.self) { Text($0).font(.footnote) }
        } header: {
            Text("カメラごとの同時撮影（F68）")
        } footer: {
            Text("この機種で同時に使えるカメラの組み合わせと、超広角・広角・望遠・前から選べる組（2〜4 つ）を 1 組ずつつないだときの負荷（hardwareCost・systemPressureCost。1 以下なら動かせる）を調べます。調べるあいだ、上のプレビューは止まります。結果はコピーにも入ります。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// 試験のセッションを止めてから、選べる組を 1 組ずつ別のセッションにつないで負荷を読み、試験のセッションを動かし直す
    /// （同じカメラの形式を 2 つのセッションで同時に変えないため）
    private func probeQuad() {
        quadBusy = true
        let sets = QuadCamera.setLines()
        test.stop {
            let resume = {
                quadBusy = false
                guard visible else { return }
                test.start(lens: lens, shot: shot)
                test.setExposure(manual: manual, duration: duration, iso: iso)
            }
            guard QuadCamera.isSupported else {
                quadLines = sets + ["同時に使える組が無いので、負荷は調べていません"]
                resume()
                return
            }
            QuadCamera().probe { lines in
                quadLines = sets + lines
                resume()
            }
        }
    }

    private var rangeSection: some View {
        Section {
            if state.ranges.isEmpty {
                Text("まだ読めていません").foregroundStyle(Theme.secondaryText)
            }
            ForEach(state.ranges, id: \.self) { Text($0).font(.footnote) }
        } header: {
            Text("範囲（P5）：\(state.lens?.name ?? "—")・\(state.shot.name)")
        }
    }
}

/// 試験のプレビュー（縦持ちの向きで出す）
private struct ProTestPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// レンズ・形式・動作の状態。変わるとつなぎが作り直されているので、向きを合わせ直す
    let token: String

    func makeUIView(context: Context) -> ProTestPreviewView {
        let v = ProTestPreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        v.isAccessibilityElement = true
        v.accessibilityLabel = "プレビュー"
        return v
    }

    func updateUIView(_ uiView: ProTestPreviewView, context: Context) {
        uiView.orient()
    }
}

private final class ProTestPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    // layerClass で AVCaptureVideoPreviewLayer にしてあるので、この型変換は必ず通る
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override func layoutSubviews() {
        super.layoutSubviews()
        orient()
    }

    /// 縦持ちの向きで映す（入力を入れ替えるとつなぎが作り直される）
    func orient() {
        if let c = previewLayer.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
            c.videoRotationAngle = 90
        }
    }
}
