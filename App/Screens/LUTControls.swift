import SwiftUI

/// プレビュー左下の LUT のボタン（F15）。当てている間は白地に黒で名前を出す（色だけで伝えない）
struct LUTButton: View {
    /// 当てている LUT の名前（なしなら nil）
    let name: String?
    let open: Bool
    let maxWidth: CGFloat
    /// Log を LUT の色で見るだけ（F28）：左に目の印
    var monitorOnly = false
    /// いまの撮り方では使えない理由（A2。薄くして残し、押すと理由を知らせる）。使えるときは nil
    var off: String? = nil
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            // 名前まで入る幅なら名前を出し、入らなければ「LUT」と印だけにする（「LUT」の文字は折り返さない）
            ViewThatFits(in: .horizontal) {
                chip(showName: true)
                chip(showName: false)
            }
            .frame(maxWidth: maxWidth, alignment: .leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("LUT")
        .accessibilityValue(off.map { "使用できません。" + $0 } ?? (name ?? "なし") + (monitorOnly ? "、表示だけ" : "") + (open ? "、開いています" : ""))
        .accessibilityHint(off != nil ? "ダブルタップで理由を出します" : open ? "もう一度ダブルタップで閉じます" : "LUT を選ぶ帯を開きます")
        .accessibilityShowsLargeContentViewer {
            Text(name.map { "LUT \($0)" } ?? "LUT なし")
        }
    }

    private func chip(showName: Bool) -> some View {
        HStack(spacing: 4) {
            if monitorOnly && name != nil {
                Image(systemName: "eye")
            }
            Text("LUT").fontWeight(.bold)
            if let name {
                if showName {
                    Text(name)
                } else {
                    // 当てていることを色だけで伝えない
                    Image(systemName: "checkmark")
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .font(.footnote.weight(.semibold))
        .foregroundStyle(name != nil ? Color.black : Theme.ink)
        // 「LUT」の 3 文字だけのときは文字を回す。名前や印が付くと横向きではカプセルからはみ出すので回さない
        .rotatesWithDevice(name == nil)
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .camGlass(Capsule(), fill: name != nil ? Theme.ink : nil, interactive: true)
        .overlay(Capsule().strokeBorder(Theme.ink.opacity(open && name == nil ? 0.9 : 0), lineWidth: 1))
        .opacity(off == nil ? 1 : 0.45)
    }
}

/// LUT を選ぶ帯と強さ（F15、S-01-lut）。写りの帯と同じ作り（B2）：見本の並び、説明と強さの 1 行。
/// 並びは なし → 読み込んだもの → 内蔵（色／あせた色／白黒。見出しつき）→「読み込む」。Log のときだけ、上に当て方の切り替えを出す
struct LUTStrip: View {
    let store: LUTStore
    let selected: String?
    let strength: Double
    let choose: (String?) -> Void
    let setStrength: (Double) -> Void
    /// 読み込み（ロック中は使わないので nil）
    let importFile: (() -> Void)?
    /// 記録形式が Log のとき、LUT の当て方（表示だけ／記録にも当てる。F28）
    var logMode: Binding<LUTLogMode>? = nil
    /// 録り方の説明（LUT のあいだは HEVC で録る・フレームレートを変えて録る・フィルムが休む。T3・T4・A1）
    var note: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 並びごとの LUT（空の並びは出さない）
    private var groups: [(group: LUTGroup, items: [LUTInfo])] {
        let all = store.imported + store.builtins
        return LUTGroup.allCases.compactMap { g in
            let items = all.filter { $0.group == g }
            return items.isEmpty ? nil : (g, items)
        }
    }

    /// 説明の行：選んでいる LUT の説明。Log のときは、当て方で記録がどうなるかを先に書く
    private var line: String {
        let detail = selected.flatMap { store.info($0)?.detail } ?? "LUT を当てません"
        guard let logMode, selected != nil else { return detail }
        return (logMode.wrappedValue == .monitor ? "記録は Log のまま。色は編集で決めます" : "SDR（HEVC）で録ります") + "。" + detail
    }

    var body: some View {
        VStack(spacing: 8) {
            if let logMode {
                HStack(spacing: 8) {
                    Text("当て方")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.dim)
                        .accessibilityHidden(true)
                    StripSwitch<LUTLogMode>(label: "LUT の当て方",
                                            items: LUTLogMode.allCases.map { .init(value: $0, title: $0.name) },
                                            selection: logMode)
                    Spacer(minLength: 0)
                }
                .frame(height: LookStrip.rowHeight)
                .padding(.horizontal, 12)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 10) {
                        swatch(id: nil, name: "なし", detail: "LUT を当てません", ramp: nil)
                            .id(Self.noneID)
                        ForEach(groups, id: \.group) { entry in
                            // 並びの間の細い線（色だけでなく見出しの文字でも分ける）
                            Rectangle().fill(Theme.faint)
                                .frame(width: 1, height: 64)
                                .padding(.bottom, 6)
                                .accessibilityHidden(true)
                            ForEach(entry.items) { info in
                                if info.id == entry.items.first?.id {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(entry.group.title)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Theme.dim)
                                            .fixedSize()
                                            .frame(height: 14)
                                            .padding(.leading, (LookStrip.sampleWidth - 52) / 2)
                                            .accessibilityAddTraits(.isHeader)
                                        swatch(id: info.id, name: info.name, detail: info.detail, ramp: info.ramp)
                                    }
                                    .id(info.id)
                                } else {
                                    swatch(id: info.id, name: info.name, detail: info.detail, ramp: info.ramp)
                                        .id(info.id)
                                }
                            }
                        }
                        if let importFile {
                            Button(action: importFile) {
                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(Theme.dim, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                        .frame(width: 52, height: 52)
                                        .overlay(Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.ink))
                                    Text("読み込む")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.dim)
                                        .lineLimit(1)
                                }
                                .frame(width: LookStrip.sampleWidth)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("LUT を読み込む")
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .onAppear {
                    // 開いたとき：選んでいる LUT が見える位置まで送っておく（A6）
                    proxy.scrollTo(selected ?? Self.noneID, anchor: .center)
                }
            }
            // 説明と強さの 1 行（写りの帯と同じ）。強さは、LUT を選んでいるときだけ
            HStack(spacing: 8) {
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityShowsLargeContentViewer { Text(line) }
                if selected != nil {
                    Slider(value: Binding(get: { strength }, set: { setStrength(($0 * 20).rounded() / 20) }), in: 0...1)
                        .tint(Theme.ink)
                        .frame(width: 104)
                        .accessibilityLabel("強さ")
                        .accessibilityValue("\(Int((strength * 100).rounded()))%")
                    Text("\(Int((strength * 100).rounded()))%")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .frame(width: 40, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: LookStrip.rowHeight)
            .padding(.horizontal, 16)
            // 録り方が変わる・フィルムが休む、などの知らせ（あるときだけ。切らずに読めるように別の行にする）
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Theme.ink.opacity(0.85))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 10)
        .camGlass(RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 12)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    private static let noneID = "lut:none"

    /// 見本：暗い所から明るい所までの階調にその LUT を当てた帯（B2。1 色の四角では違いが分からないため）
    private func swatch(id: String?, name: String, detail: String, ramp: [[Double]]?) -> some View {
        let on = selected == id
        let colors = (ramp ?? []).map { Color(red: $0[0], green: $0[1], blue: $0[2]) }
        return Button {
            choose(id)
        } label: {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(colors.isEmpty ? AnyShapeStyle(Theme.surf)
                          : AnyShapeStyle(LinearGradient(colors: colors, startPoint: .bottomLeading, endPoint: .topTrailing)))
                    .frame(width: 52, height: 52)
                    .overlay {
                        if id == nil {
                            Image(systemName: "circle.slash").font(.system(size: 18)).foregroundStyle(Theme.dim)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: on ? 2 : 0))
                Text(name)
                    .font(.caption2.weight(on ? .bold : .regular))
                    .foregroundStyle(on ? Theme.ink : Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
            }
            .frame(width: LookStrip.sampleWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name + "。" + detail)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Text(name + "\n" + detail)
        }
    }
}

/// S-09 LUT の管理（設定の中）。一覧・削除・読み込み。選ぶのはカメラの帯だけ（design-spec §2）
struct LUTManageScreen: View {
    let store: LUTStore
    /// LUT を消す。カメラで選んでいた LUT なら「なし」に戻し、カメラの記録の経路も戻す（CameraModel.deleteLUT）
    let deleteLUT: @MainActor (String) throws -> Void
    @State private var importing = false
    @State private var error: String?
    /// 削除できなかった（読み込みとは別の知らせにする）
    @State private var deleteFailed = false
    @State private var pendingDelete: LUTInfo?

    var body: some View {
        List {
            Section("内蔵") {
                ForEach(store.builtins) { row($0) }
            }
            Section("読み込んだ LUT") {
                if store.imported.isEmpty {
                    Text("まだありません")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    ForEach(store.imported) { info in
                        row(info)
                            .swipeActions {
                                Button("削除", role: .destructive) { pendingDelete = info }
                            }
                    }
                    .onDelete { idx in pendingDelete = idx.first.map { store.imported[$0] } }
                }
            }
            Section {
                Button("ファイルから読み込む…") { importing = true }
            } footer: {
                Text(".cube 形式の 3D LUT を読み込めます（一辺 \(LUTCube.maxSize) まで）。LUT はこの端末の中だけに保存します。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .navigationTitle("LUT")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.imported.isEmpty { EditButton() }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.init(filenameExtension: "cube") ?? .data]) { result in
            switch result {
            case .success(let url):
                do {
                    _ = try store.importCube(from: url)
                } catch {
                    self.error = LUTError.message(for: error)
                }
            case .failure(let error):
                // ファイルを渡してもらえなかった（選ぶのをやめたときは何も出さない）
                let text = LUTError.message(for: error)
                if !text.isEmpty { self.error = text }
            }
        }
        .alert("LUT を読み込めませんでした", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .alert("LUT を削除できませんでした", isPresented: $deleteFailed) {
            Button("OK") { deleteFailed = false }
        } message: {
            Text("もう一度試してください。")
        }
        .confirmationDialog("「\(pendingDelete?.name ?? "")」を削除しますか？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("削除", role: .destructive) {
                guard let info = pendingDelete else { return }
                do {
                    try deleteLUT(info.id)
                } catch {
                    AppLog.error("LUT を削除する", error)
                    deleteFailed = true
                }
                pendingDelete = nil
            }
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("取り消せません。")
        }
    }

    private func row(_ info: LUTInfo) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: info.swatch[0], green: info.swatch[1], blue: info.swatch[2]))
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name)
                Text(info.detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
