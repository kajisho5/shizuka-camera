import AVFoundation
import SwiftUI

/// S-03 記録形式（シート）。選んだ瞬間に効くので「完了」は置かない（design-spec §2）。
/// 機種が対応しない形式は行ごと出さない（F13：押せないのではなく出ない）。
/// どのモードでも同じ 3 つの組で出す（B3）：画の大きさ（解像度・フレームレート・縦横比）／ファイル（形式・色）／枚数と重ね方（写真だけ）。
/// 選べない組は消さずに、決まっている値と理由を 1 行で出す。
struct FormatSheet: View {
    @Bindable var model: CameraModel
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    /// 選んだことで外れたもの（ProRAW・夜など）を、注記の頭に 1 行出す（A4。黙って外さない）
    @State private var dropped: String?
    /// 最初のページの中身の高さ（上の帯を含む）。短いときは中身の高さで開き、長いときは最初から大きく開く（B3）
    @State private var contentHeight: CGFloat = 0
    /// この高さまでは「短い」とみなして、中身の高さで開く
    private static let shortLimit: CGFloat = 520

    var body: some View {
        NavigationStack {
            Group {
                if settings.mode == .video {
                    videoForm
                } else {
                    photoForm
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { g in
                (g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom).rounded()
            } action: { _, h in
                contentHeight = h
            }
            .navigationTitle(settings.mode == .video ? "ビデオの記録形式" : "写真の記録形式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("閉じる")
                }
            }
        }
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
    }

    /// 中身が短いときは中身の高さ（と大）、長いときは大だけ。測る前は、種類から見当を付ける
    private var detents: Set<PresentationDetent> {
        if contentHeight > 0 {
            return contentHeight <= Self.shortLimit ? [.height(contentHeight), .large] : [.large]
        }
        let short = settings.mode == .video && (settings.videoKind == .slow || settings.videoKind == .spatial)
        return short ? [.medium, .large] : [.large]
    }

    /// 1 つの組の中に 2 つ以上の選び方を並べるときの、小さい見出しつきの行（見出しは読み上げない。選ぶ部品が同じ名前を持つ）
    func captioned<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            content()
        }
        .padding(.vertical, 2)
    }

    // MARK: - 写真

    var cam: CameraState { model.cam }

    // 部品は小さく分ける（型の確認が終わらなくなるのを避ける）
    private var photoForm: some View {
        List {
            photoQuadSections
            photoSizeSection
            photoFileSection
            photoShootSection
        }
    }

    /// 写真の同時の撮り方（確認用のビルドで、対応する機種だけ）
    @ViewBuilder
    private var photoQuadSections: some View {
        if model.quadAvailable {
            // 写真の同時の撮り方（F48 の小窓・F68 のカメラごと）。カメラごとは機種が対応する確認用のビルドだけ
            let lenses = model.quadLenses
            let usable = QuadCamera.usable(lenses)
            Section {
                row(title: "小窓", detail: "後ろの画に前の小窓を重ねた 1 枚", selected: !model.quadOn) {
                    model.setQuad(false)
                }
                row(title: "カメラごと",
                    detail: usable == .ok ? "\(QuadCamera.label(lenses))で 1 枚ずつ（\(lenses.count) 枚）" : "選んだ組は使えません：\(usable.text)",
                    selected: model.quadOn) {
                    model.setQuad(true)
                }
                .disabled(usable != .ok || model.recordBusy)
            } header: {
                Text("同時")
            } footer: {
                Text("カメラごとは、1 回押すと下で選んだカメラで同時に撮り、カメラごとに 1 枚ずつ保存します。いくつものカメラを同時に動かすので、1 枚の大きさは小さくなります（プレビューのコマから作ります）。試験中の機能です。")
                    .foregroundStyle(Theme.secondaryText)
            }
            Section {
                ForEach(QuadCamera.Lens.allCases, id: \.rawValue) { lens in
                    quadLensRow(lens, in: lenses)
                }
            } header: {
                Text("カメラごとに使うカメラ")
            } footer: {
                Text("2〜4 つ選べます。この機種で同時に使えない組み合わせは選べず、理由を出します。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// 画の大きさ：解像度と縦横比
    private var photoSizeSection: some View {
        Section {
            if model.dualPhotoOn {
                // 前後同時（F48）：後ろのカメラのコマの中央 3:4 を土台にした合成を、縦横比で切り抜いて保存する
                fixedRow(title: cam.formatLabel, detail: cam.photoWidth > 0 ? "\(cam.photoWidth) × \(cam.photoHeight)" : "準備中")
            } else if model.panoramaOn {
                // パノラマ（F45）：高さ 1920 まで、幅は動かした分（上限 10000）
                fixedRow(title: "パノラマ HEIF", detail: "高さ \(PanoramaStitcher.height) まで・幅 \(PanoramaStitcher.maxWidth) まで")
            } else if model.allLensesWanted {
                // 全レンズ（F55）：まとめたカメラの機種の標準の大きさで、レンズごとに 1 枚ずつ
                fixedRow(title: "HEIF 全レンズ",
                    detail: cam.allLenses ? "\(cam.allLensesCount) 枚・\(cam.photoWidth) × \(cam.photoHeight) まで" : "準備中")
            } else if model.framePhotoOn {
                // 夜（重ね撮り。F41）・長時間露光（F43）：受け取るコマの大きさで保存する（24MP・48MP は使わない）
                fixedRow(title: "\(model.framePhotoName ?? "") HEIF",
                    detail: cam.nightWidth > 0 ? "\(cam.nightWidth) × \(cam.nightHeight)" : "準備中")
            } else if model.filmActive {
                // フィルム（F70）：ProRAW で撮って現像し、HEIF（Display P3）で保存する。48MP は選んでいて撮れる機種だけ
                row(title: "フィルム 標準", detail: "ProRAW 12MP から現像", selected: settings.photoResolution != .mp48) {
                    settings.photoResolution = .mp24
                }
                if cam.photoOptions.contains(.mp48) {
                    let d = PhotoResolution.mp48.dimensions
                    row(title: "フィルム 48MP", detail: "\(d.width) × \(d.height)・現像に時間がかかります", selected: settings.photoResolution == .mp48) {
                        settings.photoResolution = .mp48
                    }
                }
            } else if let era = model.eraPhotoSize {
                // 平成デジカメ風・ガラケー風（F20）：当時の画素数で保存する
                fixedRow(title: era.label, detail: "\(era.width) × \(era.height)")
            } else if cam.portrait && cam.portrait48Available {
                // ポートレート：奥行きつきで 48MP を撮れるカメラでは、標準の大きさと 48MP を選べる（F19）
                row(title: "HEIF 標準", detail: cam.portrait48 ? "奥行きを確実に取れる大きさ" : "\(cam.photoWidth) × \(cam.photoHeight)",
                    selected: !cam.portrait48) {
                    settings.portrait48 = false
                }
                let d = PhotoResolution.mp48.dimensions
                row(title: PhotoResolution.mp48.label, detail: "\(d.width) × \(d.height)", selected: cam.portrait48) {
                    settings.portrait48 = true
                }
            } else if let lens = cam.pro.lens {
                // プロ（F21）：レンズ 1 本で撮るので、24MP（まとめたカメラの後から仕上げる方式）は使わない。
                // そのレンズが 48MP を出せるときだけ 48MP を選べる
                // RAW（合成なし）は機種の標準の大きさだけ（48MP の設定は使わない）
                let bayer = formatBinding.wrappedValue == .bayer
                if cam.pro.photo48Available && !bayer {
                    let d = PhotoResolution.mp48.dimensions
                    row(title: "\(kindName) 48MP", detail: "\(d.width) × \(d.height)・\(lens.name)",
                        selected: settings.proPhoto48) {
                        settings.proPhoto48 = true
                    }
                }
                row(title: "\(kindName) 標準", detail: cam.photoResolution == nil ? "\(cam.photoWidth) × \(cam.photoHeight)・\(lens.name)" : "機種の標準の大きさ",
                    selected: bayer || !settings.proPhoto48 || !cam.pro.photo48Available) {
                    settings.proPhoto48 = false
                }
            } else if cam.front || cam.photoOptions.isEmpty || cam.portrait || model.lockedStandard {
                // 選べるものが 1 つだけのとき（前面、24MP／48MP に対応しない機種）
                fixedRow(title: cam.formatLabel, detail: "\(cam.photoWidth) × \(cam.photoHeight)")
            } else {
                // 48MP を選んでいて、いまの倍率だけ標準の大きさで撮っているあいだ（F3）も、選んだ 48MP に印を付ける
                let active: PhotoResolution? = cam.stage48 == .standard ? .mp48 : cam.photoResolution
                ForEach(cam.photoOptions) { r in
                    if r == .mp24 && model.rawOn {
                        // ProRAW は 24MP（後から仕上げる方式）と組めず機種の標準（12MP）で撮るので、24MP の行の代わりに出す（B8）
                        row(title: "ProRAW 12MP", detail: cam.photoResolution == nil ? "\(cam.photoWidth) × \(cam.photoHeight)" : "機種の標準の大きさ",
                            selected: active == nil) {
                            settings.photoResolution = .mp24
                        }
                    } else {
                        row(title: "\(kindName) \(r.rawValue)MP", detail: "\(r.dimensions.width) × \(r.dimensions.height)",
                            selected: active == r) {
                            settings.photoResolution = r
                        }
                    }
                }
            }
            // 縦横比も「画の大きさ」の組に入れる（B3）。選べないときは、決まっている値を出す
            if let fixed = aspectFixed {
                LabeledContent("縦横比", value: fixed.value)
            } else {
                captioned("縦横比") {
                    Picker("縦横比", selection: $settings.aspect) {
                        ForEach(AspectRatio.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
        } header: {
            Text("画の大きさ")
        } footer: {
            Text(photoNote + "\n" + (aspectFixed?.why ?? aspectNote))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// ファイル：HEIF・ProRAW（・Bayer RAW）
    private var photoFileSection: some View {
        Section {
            if let why = fileFixed {
                // 選べないときも組は消さず、決まっている形式と理由を出す（B3）
                fixedRow(title: "HEIF", detail: why)
            } else {
                Picker("形式", selection: formatBinding) {
                    Text("HEIF").tag(PhotoFileKind.heif)
                    if cam.rawAvailable {
                        Text("ProRAW").tag(PhotoFileKind.proRAW)
                    }
                    if bayerChoice {
                        Text("Bayer RAW").tag(PhotoFileKind.bayer)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        } header: {
            Text("ファイル")
        } footer: {
            if fileFixed == nil {
                Text(withDropped(formatNote, when: model.rawOn || model.bayerWanted))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// 枚数と重ね方：1 枚・連写・夜・長時間露光・ベストショット・全レンズ・AE ブラケット・パノラマ
    private var photoShootSection: some View {
        Section {
            if let why = shootFixed {
                fixedRow(title: "1 枚", detail: why)
            } else {
            // 4 つ以上あるので、横に並べず 1 行ずつ出す（日本語の名前が切れないように）。夜もこの一覧の 1 行（B3）
            Picker("枚数と重ね方", selection: shootBinding) {
                Text("1 枚").tag(ShootKind.single)
                Text("連写").tag(ShootKind.burst)
                if frameKindsChoice {
                    Text("夜（重ね撮り）").tag(ShootKind.night)
                    Text("長時間露光").tag(ShootKind.longExposure)
                    Text("ベストショット").tag(ShootKind.bestShot)
                }
                if allLensesChoice {
                    Text("全レンズ").tag(ShootKind.allLenses)
                }
                if bracketChoice {
                    Text("AE ブラケット").tag(ShootKind.bracket)
                }
                if panoramaChoice {
                    Text("パノラマ").tag(ShootKind.panorama)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if model.longExposureOn {
                Picker("長さ", selection: $settings.longExposureSeconds) {
                    ForEach(AppSettings.longExposureChoices, id: \.self) { Text("\($0) 秒").tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("長時間露光の長さ")
            }
            }
        } header: {
            Text("枚数と重ね方")
        } footer: {
            if shootFixed == nil {
                Text(model.nightOn ? withDropped(nightNote, when: true)
                     : withDropped(shootNote, when: model.longExposureOn || model.bestShotOn || model.allLensesWanted))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// 縦横比を選べないときの、決まっている値と理由。選べるときは nil
    private var aspectFixed: (value: String, why: String)? {
        if model.panoramaOn { return ("動かした分", "パノラマの幅は、動かした分で決まります。") }
        if (model.rawOn || model.bayerOn) && !cam.portrait { return ("4:3", "ProRAW・Bayer RAW の縦横比は 4:3 だけです。") }
        return nil
    }

    /// 形式（HEIF・ProRAW）を選べない理由。選べるときは nil
    private var fileFixed: String? {
        if model.filmActive { return "フィルムは ProRAW で撮って現像し、HEIF で保存します" }
        if cam.portrait { return "ポートレートは HEIF だけです" }
        if model.panoramaOn { return "パノラマは HEIF だけです" }
        if model.dualPhotoOn { return "同時は HEIF だけです" }
        if !cam.rawAvailable && !bayerChoice { return "このカメラは HEIF だけです" }
        return nil
    }

    /// 枚数と重ね方を選べない理由（1 枚ずつ撮る）。選べるときは nil。パノラマはここで選ぶので、パノラマのあいだも選べる（B1）
    private var shootFixed: String? {
        if model.panoramaOn { return nil }
        if model.filmActive { return "フィルムは 1 枚ずつ撮ります" }
        if cam.portrait { return "ポートレートは 1 枚ずつ撮ります" }
        if model.dualPhotoOn { return "同時は 1 枚ずつ撮ります" }
        return nil
    }

    /// 夜・長時間露光・ベストショット（プレビューのコマから作る）を一覧に出すか。カーネルを読めた機種で、ロック中の拡張以外
    private var frameKindsChoice: Bool { NightKernels.shared != nil && !model.host.locked }

    // MARK: - RAW（合成なし。F26）とブラケット（F27）。プロの写真だけ

    private enum PhotoFileKind: Hashable { case heif, proRAW, bayer }
    private enum ShootKind: Hashable { case single, burst, night, bracket, longExposure, bestShot, allLenses, panorama }

    /// パノラマ（F45）を出すか：後ろのカメラだけ（C10）。ロック中の拡張では出さない。選んでいるあいだは、外せるように出す
    private var panoramaChoice: Bool { model.panoramaOn || (!model.host.locked && !settings.front && !cam.portrait) }

    /// 全レンズ（F55）を出すか：背面のまとめたカメラがあり、おまかせ（プロはレンズ 1 本で撮る）・ロック中の拡張以外のとき
    private var allLensesChoice: Bool {
        Experimental.enabled && cam.allLensesAvailable && !settings.front && !model.proActive && !model.host.locked
    }

    /// RAW（合成なし）を出すか：プロのレンズ 1 本で、そのレンズに Bayer の形式があるとき
    private var bayerChoice: Bool { Experimental.enabled && cam.pro.lens != nil && (cam.pro.bayerAvailable || model.bayerWanted) }

    /// ブラケットを出すか：プロの写真で、この構成で 3 枚以上撮れるとき
    private var bracketChoice: Bool {
        Experimental.enabled && !SilentFallback.framesOnly && cam.pro.lens != nil && (cam.pro.bracketMax >= CaptureEngine.bracketStops.count || (settings.bracket && model.proActive))
    }

    /// 大きさの行の頭に付ける形式の名前（選んでいる形式に合わせる。HEIF のまま出すと ProRAW と食い違う）
    private var kindName: String {
        switch formatBinding.wrappedValue {
        case .heif: return "HEIF"
        case .proRAW: return "ProRAW"
        case .bayer: return "Bayer RAW"
        }
    }

    private var formatBinding: Binding<PhotoFileKind> {
        Binding {
            if model.rawOn { return .proRAW }
            return model.bayerWanted ? .bayer : .heif
        } set: { kind in
            let name = kind == .proRAW ? "ProRAW" : "Bayer RAW"
            let lost = [model.nightOn ? "夜" : nil, model.longExposureOn ? "長時間露光" : nil,
                        model.bestShotOn ? "ベストショット" : nil, model.allLensesWanted ? "全レンズ" : nil].compactMap { $0 }
            dropped = kind != .heif && !lost.isEmpty ? "\(name) にしたので、\(lost.joined(separator: "・"))を外しました（HEIF だけで使えます）。" : nil
            settings.raw = kind == .proRAW
            settings.proBayer = kind == .bayer
            // 夜（重ね撮り）・長時間露光・全レンズは HEIF だけ
            if kind != .heif {
                settings.night = false
                settings.longExposure = false
                settings.bestShot = false
                settings.allLenses = false
            }
        }
    }

    private var shootBinding: Binding<ShootKind> {
        Binding {
            if model.panoramaOn { return .panorama }
            if model.nightOn { return .night }
            if model.longExposureOn { return .longExposure }
            if model.bestShotOn { return .bestShot }
            if model.allLensesWanted { return .allLenses }
            if Experimental.enabled && !SilentFallback.framesOnly && model.proActive && settings.bracket { return .bracket }
            return settings.burst ? .burst : .single
        } set: { kind in
            let heifOnly = kind == .night || kind == .longExposure || kind == .bestShot || kind == .allLenses
            let name = kind == .night ? "夜" : kind == .longExposure ? "長時間露光" : kind == .bestShot ? "ベストショット" : "全レンズ"
            let raw = model.rawOn ? "ProRAW" : model.bayerWanted ? "Bayer RAW" : nil
            dropped = heifOnly ? raw.map { "\(name)は HEIF だけなので、\($0) を外しました。" } : nil
            settings.burst = kind == .burst
            settings.bracket = kind == .bracket
            settings.longExposure = kind == .longExposure
            settings.bestShot = kind == .bestShot
            settings.allLenses = kind == .allLenses
            if heifOnly {
                // 夜・長時間露光・ベストショット・全レンズは HEIF だけ
                settings.raw = false
                settings.proBayer = false
            }
            // 夜は一覧の 1 行（B3）。ほかを選んだら外れる
            settings.night = kind == .night
            // パノラマ（B1）：モードの列にあったときと同じ道（setPanorama）で入り、ほかを選んだら出る
            if kind == .panorama { model.setPanorama() } else { model.clearPanorama() }
        }
    }

    // MARK: - 夜（重ね撮り。F41）

    private var nightNote: String {
        guard model.nightOn else {
            return "暗い所で、シャッターを押すとプレビューのコマを何枚か重ねて、ざらつきを減らした 1 枚にします。"
        }
        return """
        押すと約 1〜3 秒のあいだに最大 \(NightStacker.targetFrames) コマを受け取り、位置を合わせて重ねます。そのあいだは端末を動かさないでください。もう一度押すとやめます。
        1 コマの明るさは変わらないので、明るくなるより、ざらつきが減る写りです。暗い場面では少し持ち上げます。動いている物は重ねません。
        三脚や置いた状態で押すと、「三脚を検出」と出して \(Int(CameraModel.astroSeconds)) 秒まで集め、星空のような暗い場面のざらつきをさらに減らします。
        大きさはプレビューのコマと同じで、24MP・48MP は使いません。\(Experimental.naming("写り・LUT", "写り"))・連写は使えません。
        """
    }

    /// 外れたものの 1 行（A4）を、その区画の注記の頭に付ける。その区画で選んだものが効いているあいだだけ
    private func withDropped(_ note: String, when shown: Bool) -> String {
        guard shown, let dropped else { return note }
        return dropped + "\n" + note
    }

    private var formatNote: String {
        if model.rawOn {
            return "ProRAW は DNG で保存します。色を後で整えられますが、1 枚が大きくなります（48MP で約 75MB）。縦横比は 4:3 だけです。\(Experimental.naming("写りと LUT", "写り"))は使えません。" + (cam.photoResolution == .mp48 ? "\n2 倍で撮ると、センサーの中央だけを使うので 12MP の ProRAW になります。" : "")
        }
        if model.bayerWanted {
            return cam.pro.bayer
                ? "Bayer RAW は、何枚も重ねる処理を通さずにセンサーの値を DNG で保存します。機種の標準の大きさで、縦横比は 4:3 だけです。LUT と写りは当てません。"
                : "このレンズでは Bayer RAW を撮れません。HEIF で撮ります。"
        }
        return bayerChoice
            ? "ProRAW と Bayer RAW は、色を後で整えられる DNG で保存します。Bayer RAW は重ねる処理を通しません。"
            : "ProRAW にすると、色を後で整えられる DNG で保存します。"
    }

    private var shootNote: String {
        if model.allLensesWanted {
            return """
            1 回押すと、後ろのレンズ（超広角・広角・望遠など）で同時に撮り、レンズごとに 1 枚ずつ保存します。
            大きさは機種の標準（24MP・48MP は使いません）。ProRAW・連写・夜は使えません。保存に少し時間がかかります。
            """
        }
        if model.bestShotOn {
            return """
            押す前の約 1 秒と押したあとの約 0.5 秒のコマから、ぶれの少なさと、顔があれば目の開き・向きなどの写りで、いちばん良い 1 枚を選んで保存します。
            選んでいるあいだはプレビューのコマを受け取り続けるので、電池を少し多く使います。大きさはプレビューのコマと同じで、\(Experimental.naming("写り・LUT", "写り"))は使えません。
            """
        }
        if model.longExposureOn {
            return """
            押すと \(settings.longExposureSeconds) 秒のあいだのコマを全部平均して 1 枚にします。動く光は筋に、流れる水はなめらかになります。もう一度押すとやめます。
            三脚や置いた状態なら位置を合わせずに重ね、手持ちなら位置を合わせて重ねます。そのあいだはシャッター速度を長くします。
            明るい場所ではシャッター速度を長くできず、動きが途切れて写ることがあります。大きさはプレビューのコマと同じで、\(Experimental.naming("写り・LUT", "写り"))は使えません。
            """
        }
        if model.proActive && settings.bracket && !SilentFallback.framesOnly {
            return bracketChoice && cam.pro.bracketMax >= CaptureEngine.bracketStops.count
                ? "1 回押すと、明るさを −1・0・＋1 段変えて 3 枚撮ります。手動の明るさのあいだはシャッター速度で変えます。"
                : "この記録形式では AE ブラケットを撮れません。1 枚ずつ撮ります。"
        }
        return settings.burst ? "シャッターを押し続けているあいだ連写します。短く押すと 1 枚です。タイマーを使うときは 1 枚です。"
                              : "連写にすると、シャッターを押し続けているあいだ続けて撮ります。"
    }

    private var aspectNote: String {
        if settings.aspect == .r4x3 {
            return "元のまま（4:3）は、センサーの形のまま切り抜かずに保存します。ほかの比は、撮った写真の中央を切り抜いて保存します（切り抜いた部分は残りません）。"
        }
        var lines = ["中央を \(settings.aspect.rawValue) に切り抜いて保存します。縦に持てば縦長、横に持てば横長になります。"]
        if model.lockedStandard {
            lines.append("ロック画面から開いたときは、\(megapixels)MP で撮って切り抜きます。")
        } else if settings.photoResolution == .mp24 && !SilentFallback.framesOnly && model.eraPhotoSize == nil && !model.framePhotoOn && !model.dualPhotoOn {
            lines.append("24MP は切り抜けないので、4:3 以外のあいだは 48MP で撮ります。")
        }
        return lines.joined(separator: "\n")
    }

    private var photoNote: String {
        if model.filmActive {
            return "フィルムのあいだは ProRAW で撮り、撮ったあとに現像して HEIF で保存します（ProRAW のファイルは残しません）。現像には数秒かかり、そのあいだも撮れます。\n形式（HEIF・ProRAW）や枚数と重ね方は選べません。選ぶには、「写り」でフィルムを外してください。"
        }
        if model.quadOn {
            return "カメラごとのあいだは、それぞれのカメラのコマの中央 3:4 で 1 枚ずつ保存します（上の大きさは広角の値。広角を使わないときは最初のカメラの値で、ほかのカメラも同じくらいの大きさ）。縦横比・写りは 1 枚ずつ当てます。ProRAW・24MP・48MP・夜・長時間露光・ベストショット・連写は使えません。"
        }
        if model.dualPhotoOn {
            return "同時のあいだは、後ろのカメラの画に前のカメラの小窓を重ねた 1 枚を、プレビューのコマから作って保存します。前のカメラの小窓は縦横比の枠の内側に入ります。ProRAW・24MP・48MP・夜・長時間露光・ベストショット・連写は使えません。上の「同時」を切ると使えます。"
        }
        if model.allLensesWanted {
            return "全レンズのあいだは、機種の標準の大きさで撮ります。設定の解像度は変えずに覚えておき、「枚数と重ね方」を 1 枚にすると元に戻ります。"
        }
        if model.panoramaOn {
            return "縦に持ってシャッターを押し、右へゆっくり動かします。もう一度押すと、そこまでをつないで保存します。上下にずれたり速すぎたりすると、そこで終えます。縦横比・\(Experimental.naming("写り・LUT", "写り"))・タイマーは使いません。やめるには、下の「枚数と重ね方」でほかを選びます。"
        }
        if model.framePhotoOn {
            let name = model.framePhotoName ?? ""
            return "\(name)のあいだは、プレビューのコマの大きさで保存します。設定の解像度は変えずに覚えておき、\(name)をやめると元に戻ります。"
        }
        if let era = model.eraPhotoSize, let name = model.lookSelection.body?.name {
            return "\(name)のあいだは、\(era.width) × \(era.height) で保存します（縦に持てば縦長）。設定の解像度は変えずに覚えておき、ほかの写りにすると元に戻ります。"
        }
        if cam.portrait {
            if cam.portrait48Available {
                return "ポートレートは奥行きを一緒に取ります。48MP は 1 枚の保存に時間がかかります。ProRAW と連写は使えません。\n変えた形式は、次に撮る写真から使います。"
            }
            return "ポートレートは \(megapixels)MP で記録します（奥行きを一緒に取るため）。ProRAW と連写は使えません。"
        }
        if SilentFallback.framesOnly {
            // 無音の備え（F69）：写真はすべてビデオのコマから作る
            return "写真はビデオのコマから作り、\(megapixels)MP で記録します。ProRAW・24MP・48MP・ポートレート・AE ブラケットは使えません。"
        }
        if let lens = cam.pro.lens {
            return cam.pro.photo48Available
                ? "プロでは\(lens.name)のレンズ 1 本で撮ります。24MP は使えません。\n変えた形式は、次に撮る写真から使います。"
                : "プロでは\(lens.name)のレンズ 1 本で撮ります。このレンズは \(megapixels)MP で記録します。"
        }
        if model.lockedStandard {
            return "ロック画面から開いたときは、\(Experimental.naming("写り・LUT", "写り"))・4:3 以外の縦横比で撮る写真を \(megapixels)MP で記録します。24MP・48MP で撮るには、ロックを外してアプリを開いてください。"
        }
        if cam.front {
            return "前のカメラは \(megapixels)MP で記録します。24MP・48MP は後ろのカメラで選べます。"
        }
        if cam.photoOptions.isEmpty {
            return "この機種では \(megapixels)MP で記録します。"
        }
        var lines: [String] = []
        if cam.photoOptions.contains(.mp48) {
            lines.append(cam.ultraWideIn48 ? "48MP で撮れるのは 0.5 倍と 1〜2 倍です。ほかの倍率は 12MP で記録します。"
                                           : "48MP で撮れるのは 1〜2 倍です。ほかの倍率は 12MP で記録します。")
            if let t = cam.telephotoZoom, cam.photoOptions.contains(.mp24) {
                lines.append("望遠（\(t.zoomLabel) 倍）を大きく残すときは 24MP を選んでください。")
            }
        }
        lines.append("変えた形式は、次に撮る写真から使います。")
        return lines.joined(separator: "\n")
    }

    private var megapixels: Int {
        PhotoResolution.nominalMegapixels(width: cam.photoWidth, height: cam.photoHeight)
    }

    /// 「カメラごと」で使うカメラの 1 行。入れる・外すと使えない組になるときは押せず、理由を出す（2 つ未満になるときは下の説明で伝える）
    private func quadLensRow(_ lens: QuadCamera.Lens, in lenses: Set<QuadCamera.Lens>) -> some View {
        let on = lenses.contains(lens)
        let reason = QuadCamera.blockReason(toggling: lens, in: lenses)
        let shown = reason == QuadCamera.Usable.tooFew.text ? nil : reason
        return Toggle(isOn: Binding(get: { on }, set: { model.setQuadLens(lens, on: $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lens.longName)
                if let shown {
                    Text(shown)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .disabled(reason != nil || model.recordBusy)
        .accessibilityHint(reason ?? "")
    }

    func row(title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowContent(title: title, detail: detail, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 選べるものが 1 つだけの行（押しても何も起きないので、ボタンにしない。U10）
    func fixedRow(title: String, detail: String) -> some View {
        rowContent(title: title, detail: detail, selected: true)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isSelected)
    }

    private func rowContent(title: String, detail: String, selected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color.primary)
                Text(detail)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: - ビデオ

    /// いま使っている記録形式（カメラが録れる形式に合わせたもの）
    var current: VideoSpec { cam.video ?? settings.video }

    private var resolutions: [VideoResolution] {
        // 平成デジカメ風・ガラケー風（F20）は 1080p だけ
        VideoResolution.allCases.filter { r in cam.videoOptions.contains { $0.resolution == r } && (!model.eraSmallActive || r == .hd) }
    }

    /// この解像度・形式で選べるフレームレート（色は問わない。選んだ色で録れないときは SDR にする）。
    /// 平成デジカメ風・ガラケー風は 24・30 だけ（60 は当時らしく見えないため。F20）
    private var frameRates: [Int] {
        VideoSpec.frameRates.filter { f in
            cam.videoOptions.contains { $0.resolution == current.resolution && $0.log == current.log && $0.fps == f }
                && (!model.eraSmallActive || f == 24 || f == 30)
                // LUT・写りを当てて録るあいだは、録れる値だけ（T4）
                && (!sdrOnly || CameraModel.writerFrameRates.contains(f))
        }
    }

    /// 写り・LUT を当てて録るので、60fps などが選べなくなっているときの 1 行（A4。理由なしに消さない）。そうでなければ nil
    var writerRatesNote: String? {
        guard sdrOnly, !model.eraSmallActive else { return nil }
        let hidden = cam.videoOptions.contains {
            $0.resolution == current.resolution && $0.log == current.log && !CameraModel.writerFrameRates.contains($0.fps)
        }
        return hidden ? "\(Experimental.naming("写り・LUT", "写り"))を当てているあいだは 24・30fps だけです。外すと、ほかのフレームレートも選べます。" : nil
    }

    private var hdrAvailable: Bool {
        !current.log && cam.videoOptions.contains(VideoSpec(resolution: current.resolution, fps: current.fps, hdr: true))
    }

    /// 写り・LUT を当てて録るので SDR だけになる（LUT を表示だけに当てる Log は除く）
    var sdrOnly: Bool { model.lookActive || (model.lutActive && !model.lutMonitorOnly) }

    /// Log（ProRes）を選べるか。機種が対応しないときは行ごと出さない（F13）
    var logAvailable: Bool { cam.videoOptions.contains { $0.log } }

    /// ビデオの種類（B1。以前はモードの列にあった）。機種が対応するものだけ（F13）。タイムラプスは Experimental.enabled のときだけ
    private var videoKinds: [VideoKind] {
        var list: [VideoKind] = [.normal]
        if cam.slowAvailable { list.append(.slow) }
        if !model.host.locked && Experimental.enabled { list.append(.timelapse) }
        if cam.spatialAvailable { list.append(.spatial) }
        if cam.cinematicAvailable && !model.host.locked { list.append(.cinematic) }
        // 選んでいる種類は、いつでも出す（選択中が一覧に無い、という形にしない）
        if !list.contains(settings.videoKind) { list.append(settings.videoKind) }
        return list
    }

    /// 「種類」の行（ビデオのシートのいちばん上）。選ぶと、モードの列で選んだときと同じ道（setVideoKind）で切り替える
    @ViewBuilder
    var videoKindSection: some View {
        let kinds = videoKinds
        if kinds.count > 1 {
            Section {
                Picker("種類", selection: Binding(get: { settings.videoKind }, set: { model.setVideoKind($0) })) {
                    ForEach(kinds) { Text($0.kindName).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(model.recordBusy)
            }
        }
    }

    @ViewBuilder
    private var videoForm: some View {
        switch settings.videoKind {
        case .timelapse:
            timelapseForm
        case .slow, .spatial:
            List {
                videoKindSection
                Section {
                    fixedRow(title: current.label, detail: "\(current.resolution.width) × \(current.resolution.height)・\(current.fps)fps")
                } header: {
                    Text("画の大きさ")
                } footer: {
                    Text(settings.videoKind == .slow
                         ? "スローは 1080p・240fps で、後ろのカメラで録ります。"
                         : "空間ビデオは 1080p・30fps で、後ろの 2 つのカメラを使って録ります。空間ビデオに対応した機器で立体で見られます。iPhone を横に持って録ってください。")
                        .foregroundStyle(Theme.secondaryText)
                }
                fixedFileSection(why: settings.videoKind == .slow ? "スローは SDR の HEVC だけです。" : "空間ビデオは SDR の HEVC だけです。")
                micSection
                destinationSection
            }
        case .cinematic:
            List {
                videoKindSection
                Section {
                    ForEach(cam.videoOptions, id: \.self) { s in
                        row(title: "\(s.resolution.rawValue) \(s.fps)", detail: "\(s.resolution.width) × \(s.resolution.height)・\(s.fps)fps",
                            selected: current.resolution == s.resolution) {
                            settings.cinematic4K = s.resolution == .uhd
                        }
                    }
                } header: {
                    Text("画の大きさ")
                } footer: {
                    Text(settings.cinematicRefocus
                         ? "シネマティックは、背景をぼかして録ります。30fps・SDR の HEVC です。タップでその物にピントを合わせ、長押しでその距離に固定します。"
                         : "シネマティックは、背景をぼかして録ります。30fps・SDR の HEVC です。ボケの量は「写り」のレンズで変わります（録る前だけ）。タップでその物にピントを合わせ、長押しでその距離に固定します。ぼかした画をそのまま記録するので、あとからピントを変えることはできません。")
                        .foregroundStyle(Theme.secondaryText)
                }
                fixedFileSection(why: "シネマティックは SDR の HEVC だけです。")
                if cam.cinematicRefocusAvailable {
                    Section {
                        Toggle("あとからピント直し", isOn: $settings.cinematicRefocus)
                    } footer: {
                        Text("オンにすると、ピントの情報もファイルに入れ、対応するアプリであとからピントの位置やボケの量を変えられる形で録ります。\(Experimental.naming("写り・LUT", "写り"))は当たらず、録画中の静止画は撮れません。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .disabled(cam.recording)
                }
                micSection
            }
        case .normal:
            if cam.videoOptions.isEmpty {
                List {
                    videoKindSection
                    Text("このカメラで録れる記録形式が見つかりません。")
                        .foregroundStyle(Theme.secondaryText)
                    micSection
                }
            } else if model.proVideo && !model.dualRunning {
                // プロ（F33〜F36）：細かいフレームレート・形式・ビットレート・手ぶれ補正・ちらつき防止（design-spec §10 の S-03-video-pro）
                proVideoForm
            } else {
                normalVideoForm
            }
        }
    }

    private var normalVideoForm: some View {
        Form {
            videoKindSection
            Section {
                captioned("解像度") {
                    Picker("解像度", selection: Binding(get: { current.resolution }, set: { choose(resolution: $0) })) {
                        ForEach(resolutions) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                captioned("フレームレート") {
                    Picker("フレームレート", selection: Binding(get: { current.fps }, set: { choose(fps: $0) })) {
                        ForEach(frameRates, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            } header: {
                Text("画の大きさ")
            } footer: {
                if let note = sizeNote {
                    Text(note)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Section {
                // 選べないときも組は消さず、決まっている値を出す（B3）。理由は下の注記
                if logAvailable && !model.eraSmallActive && !model.dualRunning {
                    captioned("形式") {
                        Picker("形式", selection: Binding(get: { current.log }, set: { choose(log: $0) })) {
                            Text("HEVC").tag(false)
                            Text("ProRes Log").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                } else {
                    LabeledContent("形式", value: "HEVC")
                }
                if hdrAvailable && !model.eraSmallActive && !sdrOnly && !model.dualRunning {
                    captioned("色") {
                        Picker("色", selection: Binding(get: { current.hdr }, set: { choose(hdr: $0) })) {
                            Text("SDR").tag(false)
                            Text("HDR").tag(true)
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
                Text(fileNote)
                    .foregroundStyle(Theme.secondaryText)
            }
            micSection
            destinationSection
            proStorageSection
        }
    }

    /// 「画の大きさ」の注記（同時撮影・年代の写り・写りと LUT で選べる値が減っているとき）。無ければ nil
    private var sizeNote: String? {
        if model.dualRunning { return "同時撮影のあいだは 1080p・30fps で、縦向きの 1 本のビデオにします。" }
        if model.eraSmallActive, let name = model.lookSelection.body?.name {
            return "\(name)のあいだは 1080p の 24・30fps だけで、見た目だけを当時の画質にします。ほかの写りにすると、選んでいた形式に戻ります。"
        }
        return writerRatesNote
    }

    /// 「ファイル」の注記。選べないものがあるときは、その理由を先に書く
    private var fileNote: String {
        if model.dualRunning { return "同時撮影のあいだは SDR の HEVC だけです。" }
        if model.eraSmallActive, let name = model.lookSelection.body?.name { return "\(name)のあいだは SDR の HEVC だけです。" }
        var lines: [String] = []
        if current.log {
            lines.append("ProRes 422 HQ・Apple Log で記録します。24・30fps だけです。ファイルがとても大きくなり、色は編集アプリで仕上げる前提の淡い色になります。写りは使えません。")
        } else {
            if !logAvailable { lines.append("このカメラの形式は HEVC だけです。") }
            if hdrAvailable && sdrOnly {
                // 写り・LUT を当てる録画は SDR だけ（F15・F19）。HDR を選べるように見せない（B12）
                lines.append("\(Experimental.naming("写り・LUT", "写り"))を当てているあいだは SDR で録ります。外すと、選んでいた色に戻ります。")
            } else if hdrAvailable {
                lines.append("HDR は HLG で記録します。形式は HEVC です。")
            } else {
                lines.append("この解像度・フレームレートの色は SDR だけです。")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 形式と色を選べない種類（スロー・空間ビデオ・シネマティック）の「ファイル」。組は消さず、決まっている値と理由を出す（B3）
    func fixedFileSection(why: String) -> some View {
        Section {
            LabeledContent("形式", value: "HEVC")
            LabeledContent("色", value: "SDR")
        } header: {
            Text("ファイル")
        } footer: {
            Text(why)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// ProRes 用の領域（F60）：ProRes（Apple Log を含む）を本体に録るときだけ出す（ロック中の拡張では出さない）
    @ViewBuilder
    var proStorageSection: some View {
        if model.recordedCodec == .prores && !model.recordsExternal && !model.host.locked && AVProVideoStorage.isSupported {
            ProVideoStorageSection()
        }
    }

    /// 保存先（F29）：プロで外部ストレージをつないでいるときだけ出す
    @ViewBuilder
    var destinationSection: some View {
        if model.proActive && model.external.device != nil {
            Section {
                row(title: "この iPhone", detail: "写真アプリに保存", selected: !model.recordsExternal) {
                    settings.recordExternal = false
                }
                if model.externalRecordable {
                    row(title: model.external.name, detail: externalDetail, selected: model.recordsExternal) {
                        settings.recordExternal = true
                    }
                }
            } header: {
                Text("保存先")
            } footer: {
                Text(destinationNote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private var externalDetail: String {
        guard let free = model.external.freeSize else { return "外部ストレージ" }
        return "空き " + ByteCountFormatter.string(fromByteCount: Int64(free), countStyle: .file)
    }

    private var destinationNote: String {
        if !model.externalRecordable {
            return "LUT・写りを当てて録るあいだは、この iPhone に保存します。"
        }
        var lines = ["外部ストレージに録ったビデオは、写真アプリには入りません。ファイルアプリなどで開けます。"]
        if !model.external.notRecommended.isEmpty {
            lines.append("この機器は録画に向かないとシステムが知らせています（\(model.external.notRecommended.joined(separator: "・"))）。途中で止まることがあります。")
        }
        if current.log || current.resolution == .uhd {
            // ProRes は 4K 30・1080p 60 までしか出さない（B11）
            lines.append("ProRes の 4K 30 は、毎秒 100MB ほどを書き続けられる機器が要ります（目安）。")
        }
        return lines.joined(separator: "\n")
    }

    /// マイク（F17）。押すとマイクの一覧に進む
    var micSection: some View {
        Section {
            NavigationLink {
                MicList(model: model)
            } label: {
                LabeledContent("マイク", value: model.currentMic.name)
            }
            // 許可していないときは、その場で設定アプリへ行けるようにする（D6）
            if model.micDenied {
                Button("設定アプリを開く") { model.openSystemSettings() }
                    .accessibilityHint("マイクの使用を許可します")
            }
        } footer: {
            if model.micDenied {
                Text("マイクの使用が許可されていないので、音なしで録ります。設定アプリで許可できます。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// 選んだ組み合わせが録れないときは、近いもの（形式と解像度を保ち、色を SDR に、近いフレームレートに）にする。
    /// 設定の形式から作り、変えた項目だけ差し替える（current はカメラが合わせた形式なので、LUT・写りで SDR にしている間や
    /// 前面で近い形式にしている間に作ると、変えていない HDR・Log なども書き換えてしまう）
    func choose(resolution: VideoResolution? = nil, fps: Int? = nil, ntsc: Bool? = nil, hdr: Bool? = nil, log: Bool? = nil) {
        var s = settings.video
        s.kind = .normal
        if let resolution {
            s.resolution = resolution
            // 全面 4:3 は SDR（Log・HDR なし）
            if resolution == .openGate { s.log = false; s.hdr = false }
        }
        if let fps { s.fps = fps }
        if let ntsc { s.ntsc = ntsc }
        // おまかせでは細かいフレームレート・全面 4:3 を使わない（F33・F36 はプロだけ）
        if !model.proActive {
            s.ntsc = false
            if s.resolution == .openGate { s.resolution = .uhd }
        }
        if let hdr { s.hdr = hdr }
        if let log {
            s.log = log
            if log { s.hdr = false }
        }
        if !cam.videoOptions.contains(s) { s.hdr = false }
        if !cam.videoOptions.contains(s) {
            let same = cam.videoOptions.filter { $0.resolution == s.resolution && $0.log == s.log && $0.hdr == s.hdr }
            let pool = same.isEmpty ? cam.videoOptions.filter { $0.log == s.log } : same
            if let near = pool.min(by: { abs($0.rate - s.rate) < abs($1.rate - s.rate) }) { s = near }
        }
        guard cam.videoOptions.contains(s) else { return }
        settings.video = s
    }
}

/// マイクを選ぶ（F17。記録形式のシートの中で進む画面 S-03-mic）
struct MicList: View {
    @Bindable var model: CameraModel
    @State private var choices: [MicChoice] = []

    var body: some View {
        List {
            Section {
                ForEach(choices) { c in
                    Button {
                        model.chooseMic(c)
                    } label: {
                        HStack {
                            Text(c.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            if model.currentMic == c {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.currentMic == c ? .isSelected : [])
                    .disabled(model.cam.recording)
                }
            } footer: {
                Text("つないでいるマイクだけが出ます。録画中は切り替えられません。マイクが外れたら内蔵マイクに戻します。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .navigationTitle("マイク")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            reload()
        }
    }

    private func reload() {
        MicRouter.prepare(mix: model.settings.mixAudio)
        choices = MicRouter.choices()
    }
}

/// ProRes 用の領域（F60。AVProVideoStorage、iOS 27）：設定アプリで取っておいた大きさと残りを出し、設定アプリの画面を開ける。
/// 領域があると、ProRes を本体に録るときにそこへ書く（CaptureEngine.applyProVideoStorage）
/// https://developer.apple.com/documentation/avfoundation/avprovideostorage
struct ProVideoStorageSection: View {
    @State private var initial = 0
    @State private var remaining = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Section {
            LabeledContent("残り", value: capacityText)
            Button("設定アプリで大きさを決める") {
                AVProVideoStorage.shared?.openSettings()
            }
        } header: {
            Text("ProRes 用の領域")
        } footer: {
            Text("設定アプリで ProRes 用に空きを取っておくと、この iPhone への ProRes の録画をそこに書きます。録り終えて写真アプリに入れたあとで、取っておいた大きさに戻します。")
                .foregroundStyle(Theme.secondaryText)
        }
        .onAppear(perform: read)
        // 設定アプリで大きさを変えて戻ってきたときに読み直す
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { read() }
        }
    }

    private var capacityText: String {
        if initial < 0 || remaining < 0 { return "読めませんでした" }
        if initial == 0 { return "取っていません" }
        return "\(Self.gb(remaining)) / \(Self.gb(initial))"
    }

    private func read() {
        guard let storage = AVProVideoStorage.shared else { return }
        initial = storage.initialCapacity
        remaining = storage.remainingCapacity
    }

    private static func gb(_ bytes: Int) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }
}
